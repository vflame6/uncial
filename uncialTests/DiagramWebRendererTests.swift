import AppKit
import Testing
import UncialCore
@testable import Uncial

/// The first answer a waiting test gets: the value, or nil from the deadline.
@MainActor private final class FirstAnswer<T> {
    private var continuation: CheckedContinuation<T?, Never>?

    init(_ continuation: CheckedContinuation<T?, Never>) {
        self.continuation = continuation
    }

    func give(_ value: T?) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}

/// Real WebKit: the app's hidden mermaid.js stage, whose drawings reach Quick Look through `DiagramStore`.
@MainActor
@Suite(.serialized) struct DiagramWebRendererTests {
    private let directory = TemporaryDirectory()

    /// `body`'s value, or nil after `seconds`: a test fails instead of hanging on a stage that does.
    private func within<T>(_ seconds: Double, _ body: @escaping @MainActor () async -> T) async -> T? {
        await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
            let answer = FirstAnswer(continuation)
            Task { @MainActor in answer.give(await body()) }
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(seconds))
                answer.give(nil)
            }
        }
    }

    /// A call on the stage that never ends (a promise that never settles and is kept, so it is not
    /// collected; a loop that never stops) is given up after `timeout`, and the stage draws the next
    /// formula: the timeout used to wait for the very call it was meant to abandon, so one hung render
    /// stopped every later diagram and formula.
    @Test func aHungCallTimesOutAndTheStageRecovers() async throws {
        let renderer = DiagramWebRenderer()
        let warm = MathRequest(tex: "x^2", display: false, theme: .macOS, dark: false, fontSize: 13)
        #expect(await within(15) { await renderer.picture(for: warm) != nil } == true)
        for (index, script) in ["await new Promise(resolve => { window.stageHold = resolve })", "while (true) {}"].enumerated() {
            let start = ContinuousClock.now
            renderer.timeout = .milliseconds(800)
            #expect(await within(5) { await renderer.finishesOnStage(script) } == false, "\(script)")
            #expect(ContinuousClock.now - start < .seconds(3), "\(script)")
            // The stage is built anew for the next formula, a process and a page: on a machine busy
            // with every other suite that takes more than the time a hung call was given here.
            renderer.timeout = .seconds(20)
            let next = MathRequest(tex: "y^\(index + 2)", display: false, theme: .macOS, dark: false, fontSize: 13)
            #expect(await within(30) { await renderer.picture(for: next) != nil } == true, "after \(script)")
        }
    }

    /// mermaid.js ships with the app, the only place WebKit can run it, and not in UncialCore's resource
    /// bundle, which both extensions embed (PERF-11: 5.6 MB in each).
    @Test func mermaidShipsOnlyWithTheApp() throws {
        #expect(DiagramWebRenderer.libraryURL != nil)
        let coreBundle = try #require(Bundle.main.url(forResource: "UncialCore_UncialCore", withExtension: "bundle").flatMap(Bundle.init(url:)))
        #expect(coreBundle.url(forResource: "mermaid.min", withExtension: "js") == nil)
        #expect(coreBundle.url(forResource: "katex.min", withExtension: "js") != nil)
    }

    /// The stage needs no network: a diagram naming a web image (mermaid's image shape; front
    /// matter sends any flowchart to mermaid.js) must not reach the server, whatever the setting.
    @Test func stageLoadsNothingFromTheWeb() async throws {
        let listener = try LoopbackListener()
        await listener.start()
        defer { listener.stop() }
        let url = "http://127.0.0.1:\(listener.port)/beacon.png"
        let source = "---\ntitle: Beacon\n---\nflowchart TD\n    A@{ img: \"\(url)\", label: \"x\", pos: \"t\", w: 60, h: 60, constraint: \"off\" }\n    A --> B"
        let renderer = DiagramWebRenderer()
        _ = await renderer.render([source], theme: .github)
        _ = await renderer.image(for: DiagramRequest(source: source, theme: .github, dark: false, scale: 1, width: 600))
        try await Task.sleep(for: .milliseconds(500))
        #expect(listener.connections == 0)
        // Control: the listener does count connections (URLSession retries a dropped one).
        _ = try? await URLSession.shared.data(from: URL(string: url)!)
        try await Task.sleep(for: .milliseconds(200))
        #expect(listener.connections >= 1)
    }

    @Test func rendersTheTypesBeautifulMermaidLacks() async throws {
        let renderer = DiagramWebRenderer()
        let store = DiagramStore(directory: directory.url("diagrams", isDirectory: true))
        renderer.store = store
        let pieSource = "pie title Pets\n  \"Dogs\" : 386\n  \"Cats\" : 85"
        let ganttSource = "gantt\n  title A\n  dateFormat YYYY-MM-DD\n  section S\n  Task :a1, 2014-01-01, 30d"
        let diagrams = await renderer.render([pieSource, ganttSource, "nonsense diagram type"], theme: .github)
        #expect(diagrams.count == 2)
        let pie = try #require(diagrams[pieSource])
        #expect(pie.light.hasPrefix("<svg") && pie.light.contains("Dogs") && pie.light.contains("mermaid-light-"))
        #expect(pie.dark.contains("mermaid-dark-") && pie.light != pie.dark)
        #expect(!pie.light.contains("<script"))
        #expect(diagrams[ganttSource]?.light.contains("Task") == true)
        // The second time comes from the cache, same content. Quick Look's store gets what a saved file
        // holds, when told, not every version rendered while typing.
        #expect(await renderer.render([pieSource], theme: .github)[pieSource] == pie)
        #expect(store.diagrams(for: [pieSource, ganttSource], theme: .github).isEmpty)
        renderer.keepForQuickLook([pieSource, "nonsense diagram type"], theme: .github)
        #expect(store.diagrams(for: [pieSource, ganttSource], theme: .github).count == 1)
    }

    /// A source mermaid.js rejects is remembered like one it draws: every page render used to pay for it
    /// again (1.9 s for a 450-node fence). A render that is superseded before its turn on the stage does
    /// not run: typing left the page seconds behind while old versions rendered one by one.
    @Test func remembersFailuresAndSkipsSupersededRenders() async throws {
        let renderer = DiagramWebRenderer()
        let failing = "nonsense diagram type \(UUID())"
        _ = await renderer.render([failing], theme: .github)
        let afterFirst = renderer.stageRenders
        _ = await renderer.render([failing], theme: .github)
        #expect(renderer.stageRenders == afterFirst)

        let sources = (1...4).map { "gantt\n  dateFormat YYYY-MM-DD\n  section S\n  Task \($0) :a1, 2026-01-0\($0), 3d" }
        let before = renderer.stageRenders
        let superseded = Task { await renderer.render(sources, theme: .macOS) }
        superseded.cancel()
        _ = await superseded.value
        #expect(renderer.stageRenders - before <= 1, "\(renderer.stageRenders - before) renders ran for a cancelled page")
    }

    @Test func rasterizesDiagramsForLivePreview() async throws {
        let renderer = DiagramWebRenderer()
        let request = DiagramRequest(source: "graph LR\n  A --> B", theme: .macOS, dark: false, scale: 1, width: 600)
        let picture = try #require(await renderer.image(for: request))
        #expect(picture.size.width > 100 && picture.size.height > 40, "size \(picture.size)")
        let scaled = try #require(await renderer.image(for: DiagramRequest(source: "graph LR\n  A --> B", theme: .macOS, dark: true, scale: 2, width: 600)))
        #expect(scaled.size.width > picture.size.width * 1.8)
        let pie = try #require(await renderer.image(for: DiagramRequest(source: "pie\n  \"a\" : 1\n  \"b\" : 2", theme: .solarized, dark: false, scale: 1, width: 600)))
        #expect(pie.size.width > 100 && pie.size.height > 100)
        let gantt = try #require(await renderer.image(for: DiagramRequest(source: "gantt\n  dateFormat YYYY-MM-DD\n  section S\n  Task :a1, 2026-01-01, 3d", theme: .github, dark: false, scale: 1, width: 600)))
        #expect(gantt.size.width > 400, "a container-sized diagram fills the width, got \(gantt.size)")
        #expect(await renderer.image(for: DiagramRequest(source: "nonsense diagram type", theme: .macOS, dark: false, scale: 1, width: 600)) == nil)
        #expect(DiagramWebRenderer.hex(0x0A84FF) == "#0A84FF" && DiagramWebRenderer.mix(0xFFFFFF, into: 0x000000, 0.5) == 0x808080)
    }

    /// beautiful-mermaid lays out a large flowchart for hundreds of milliseconds: off the main thread,
    /// so the editor keeps responding while a new diagram is drawn (it stalled 179 ms at 50 nodes, 444 ms
    /// at 100).
    @Test func laysOutDiagramsOffTheMainThread() async throws {
        let renderer = DiagramWebRenderer()
        _ = await renderer.image(for: DiagramRequest(source: "graph LR\n  A --> B", theme: .macOS, dark: false, scale: 1, width: 600))
        let run = UUID().uuidString.prefix(8)
        let edges = (0..<70).map { "  N\($0)[\"\(run) \($0)\"] --> N\($0 + 1)\n  N\($0) --> M\($0 % 9)" }.joined(separator: "\n")
        let request = DiagramRequest(source: "graph TD\n" + edges, theme: .macOS, dark: false, scale: 1, width: 600)
        var finished = false
        let drawing = Task { @MainActor in
            let image = await renderer.image(for: request)
            finished = true
            return image
        }
        let start = ContinuousClock.now
        var last = start
        var longest: Duration = .zero
        while !finished, ContinuousClock.now - start < .seconds(30) {
            try await Task.sleep(for: .milliseconds(5))
            let now = ContinuousClock.now
            longest = max(longest, now - last)
            last = now
        }
        #expect(await drawing.value != nil)
        // Other suites' main-actor tests run in between in a full run (up to about 0.3 s); the layout
        // itself stalled 0.8 s at 50 nodes and grows faster than the node count.
        #expect(longest < .milliseconds(600), "the main actor stalled \(longest)")
    }

    /// A table still too wide for its room with its cells wrapped is drawn whole, laid out as the page
    /// lays it out in that room, with the room of the page's scroll bar at its foot: Live Preview scrolls
    /// the picture sideways. (The picture was the part the page's scroll box shows, and the columns
    /// beyond it could not be reached.) A table that fits is as wide as it is, as before.
    @Test func drawsATableTooWideForItsRoomWhole() async throws {
        let renderer = DiagramWebRenderer()
        let columns = 1...14
        let wide = "| " + columns.map { "Column\($0)Heading" }.joined(separator: " | ") + " |\n|" + String(repeating: "---|", count: columns.count)
            + "\n| " + columns.map { "unbreakable_value_\($0)" }.joined(separator: " | ") + " |"
        let cut = try #require(await renderer.image(for: DiagramRequest(kind: .table, source: wide, theme: .github, dark: false, scale: 1, width: 300)))
        // In a room it fits, the same table: nothing in its cells wraps, so it is as wide either way.
        let whole = try #require(await renderer.image(for: DiagramRequest(kind: .table, source: wide, theme: .github, dark: false, scale: 1, width: 4000)))
        #expect(whole.size.width > 1000 && whole.size.width < 4000, "size \(whole.size)")
        #expect(abs(cut.size.width - whole.size.width) <= 1, "\(cut.size) against \(whole.size)")
        #expect(abs(cut.size.height - whole.size.height - PageTypography.tableScrollbar) < 0.01, "\(cut.size) against \(whole.size)")
        let small = try #require(await renderer.image(for: DiagramRequest(kind: .table, source: "| a | b |\n|---|---|\n| 1 | 2 |", theme: .github, dark: false, scale: 1, width: 300)))
        #expect(small.size.width <= 300 && small.size.height < whole.size.height + 1, "size \(small.size)")
    }

    /// A picture nobody wants when its turn on the stage comes is not drawn: an editor that asked for
    /// its tables at one width and then at another had both sets drawn, the first for nothing. One
    /// that was drawn is kept, and is there at once for the editor that asks again.
    @Test func skipsAPictureNobodyWantsAndKeepsWhatItDrew() async throws {
        let renderer = DiagramWebRenderer()
        let request = DiagramRequest(kind: .table, source: "| a | b |\n|---|---|\n| 1 | 2 |", theme: .github, dark: false, scale: 1, width: 300)
        #expect(await within(15) { await renderer.image(for: request) { false } == nil } == true)
        #expect(renderer.cachedImage(for: request) == nil)
        let drawn = try #require(await within(15) { await renderer.image(for: request) } ?? nil)
        #expect(renderer.cachedImage(for: request) === drawn)
    }

    /// A picture comes in the color scheme it was asked in, whatever the one before it was: the view's
    /// appearance reaches the page a moment after it is set, which the stage waits for (it waited 30 ms
    /// for every picture instead, which was most of the time a table took).
    @Test func drawsEachPictureInTheSchemeAskedFor() async throws {
        let renderer = DiagramWebRenderer()
        /// The mean brightness of the picture's ink: a formula is text alone, on nothing.
        func ink(_ picture: MathPicture) throws -> CGFloat {
            let bitmap = try #require(picture.image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            var sum: CGFloat = 0
            var count: CGFloat = 0
            for y in 0..<bitmap.pixelsHigh {
                for x in 0..<bitmap.pixelsWide {
                    guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), color.alphaComponent > 0.5 else { continue }
                    sum += color.brightnessComponent
                    count += 1
                }
            }
            return try #require(count > 0 ? sum / count : nil)
        }
        for (index, dark) in [false, true, false, true, true, false].enumerated() {
            let request = MathRequest(tex: "x^{\(index)} + y", display: false, theme: .github, dark: dark, fontSize: 20)
            let picture = try #require(await within(15) { await renderer.picture(for: request) } ?? nil)
            let brightness = try ink(picture)
            #expect(dark ? brightness > 0.6 : brightness < 0.4, "asked \(dark ? "dark" : "light"), the ink's brightness is \(brightness)")
        }
    }

    /// A table of thousands of points is no single bitmap: at two pixels a point a report's table of
    /// 1,400 by 20,000 points was one of 110 million pixels, 440 MB, and then one of 32 million that
    /// was not sharp. It is a coarse picture of the whole with bands across it, and a band that is
    /// asked for comes at the pixels a point the picture was asked in.
    @Test func aHugeTableIsACoarsePictureWithSharpBands() async throws {
        let renderer = DiagramWebRenderer()
        let rows = (1...1500).map { "| row \($0) | value |" }.joined(separator: "\n")
        let request = DiagramRequest(kind: .table, source: "| Name | Value |\n|---|---|\n" + rows, theme: .github, dark: false, scale: 1, width: 1200)
        let picture = try #require(await within(30) { await renderer.image(for: request) } ?? nil)
        #expect(picture.size.height > 40_000, "size \(picture.size)")
        let coarse = try #require(picture.representations.first)
        #expect(CGFloat(coarse.pixelsWide * coarse.pixelsHigh) <= renderer.coarsePixels * 1.05, "\(coarse.pixelsWide) by \(coarse.pixelsHigh) pixels")
        let bands = try #require(PictureBands.of(picture))
        #expect(bands.size == picture.size && bands.count > 1 && CGFloat(bands.count) * bands.height >= picture.size.height)
        let last = bands.count - 1
        bands.show(last...last)
        await eventually(within: 20) { bands.image(at: last) != nil }
        let band = try #require(bands.image(at: last)?.representations.first)
        #expect(abs(CGFloat(band.pixelsWide) - picture.size.width * 2) <= 2, "\(band.pixelsWide) pixels across \(picture.size.width) points")
        #expect(CGFloat(band.pixelsWide * band.pixelsHigh) <= renderer.bandPixels * 1.05)
        // Asked for and no longer wanted when its turn comes, a band is not drawn.
        bands.show(0...0)
        bands.show(last...last)
        await eventually(within: 20) { bands.image(at: 0) != nil || bands.pending.isEmpty }
        #expect(bands.image(at: 2) == nil)
    }

    /// Each band is the part of the table it stands for, cut where the band before it ends: side by
    /// side they are the picture one bitmap of the whole table is.
    @Test func theBandsOfATableAreItsPicture() async throws {
        let source = "| Name | Value |\n|---|---|\n" + (1...60).map { "| row \($0) | value \($0 * 7919 % 1000) and `code` |" }.joined(separator: "\n")
        let request = DiagramRequest(kind: .table, source: source, theme: .github, dark: false, scale: 1, width: 600, pixels: 1)
        let whole = try #require(await within(30) { await DiagramWebRenderer().image(for: request) } ?? nil)
        #expect(PictureBands.of(whole) == nil)
        let renderer = DiagramWebRenderer()
        renderer.wholePixels = 50_000
        renderer.bandPixels = 100_000
        let coarse = try #require(await within(30) { await renderer.image(for: request) } ?? nil)
        let bands = try #require(PictureBands.of(coarse))
        #expect(bands.size == whole.size && bands.count >= 3, "\(bands.count) bands of \(bands.height) points in \(bands.size)")
        func bitmap(_ image: NSImage) throws -> NSBitmapImageRep {
            let data = try #require(image.tiffRepresentation)
            return try #require(NSBitmapImageRep(data: data))
        }
        let picture = try bitmap(whole)
        // The bands one at a time, the last first: each is asked for when only it shows.
        for index in (0..<bands.count).reversed() {
            bands.show(index...index)
            await eventually(within: 20) { bands.image(at: index) != nil }
            let image = try #require(bands.image(at: index), "band \(index) was not drawn")
            let band = try bitmap(image)
            let top = Int(bands.rect(of: index).minY)
            #expect(band.pixelsWide == picture.pixelsWide && abs(CGFloat(band.pixelsHigh) - bands.rect(of: index).height) <= 1, "band \(index) is \(band.pixelsWide) by \(band.pixelsHigh)")
            var differing = 0
            var compared = 0
            for y in stride(from: 0, to: min(band.pixelsHigh, picture.pixelsHigh - top), by: 3) {
                for x in stride(from: 0, to: band.pixelsWide, by: 3) {
                    guard let one = band.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), let other = picture.colorAt(x: x, y: top + y)?.usingColorSpace(.deviceRGB) else { continue }
                    compared += 1
                    if abs(one.alphaComponent - other.alphaComponent) > 0.25 || abs(one.brightnessComponent * one.alphaComponent - other.brightnessComponent * other.alphaComponent) > 0.25 { differing += 1 }
                }
            }
            #expect(compared > 1000 && Double(differing) < Double(compared) * 0.01, "band \(index): \(differing) of \(compared) pixels are not the picture's")
        }
    }

    /// The room Live Preview keeps for a table whose picture is on its way (`TableRoom`) is as high
    /// as the picture that lands in it, in every theme and at more than one of the editor's scales,
    /// for a table whose cells fit their lines: the text below such a table does not move when the
    /// picture comes. (Whole scales: between them a border's width goes by the screen's pixels.)
    @Test(arguments: Theme.allCases)
    func theRoomKeptForATableIsItsPicturesHeight(theme: Theme) async throws {
        let renderer = DiagramWebRenderer()
        for (rows, scale) in [(1, 1.0), (4, 1.0), (9, 2.0)] as [(Int, CGFloat)] {
            let source = "| Name | Value |\n|---|---|\n" + (1...rows).map { "| row \($0) | `code` and **bold** |" }.joined(separator: "\n")
            let request = DiagramRequest(kind: .table, source: source, theme: theme, dark: false, scale: scale, width: 600)
            let picture = try #require(await within(15) { await renderer.image(for: request) } ?? nil)
            let room = try #require(TableRoom.height(of: source, width: 600, typography: theme.typography, scale: scale))
            #expect(abs(room - picture.size.height) <= 1.5, "\(rows) rows at \(scale): the room is \(room) high, the picture \(picture.size.height)")
        }
    }

    @Test func rasterizesMathForLivePreview() async throws {
        let renderer = DiagramWebRenderer()
        let request = MathRequest(tex: "\\frac{a}{b}", display: false, theme: .macOS, dark: false, fontSize: 13)
        let fraction = try #require(await renderer.picture(for: request))
        #expect(fraction.size.width > 5 && fraction.size.height > 20 && fraction.baseline > 5 && fraction.baseline < fraction.size.height, "size \(fraction.size) baseline \(fraction.baseline)")
        #expect(fraction.image.size == fraction.size)
        let bigger = try #require(await renderer.picture(for: MathRequest(tex: "\\frac{a}{b}", display: false, theme: .macOS, dark: true, fontSize: 26)))
        #expect(bigger.size.height > fraction.size.height * 1.6, "\(bigger.size) vs \(fraction.size)")
        let display = try #require(await renderer.picture(for: MathRequest(tex: "\\sum_{n=1}^{\\infty} \\frac{1}{n^2}", display: true, theme: .github, dark: false, fontSize: 13)))
        #expect(display.size.width > 30 && display.size.height > 30 && display.baseline > 0, "\(display.size)")
        // Bad TeX comes back as KaTeX's red source, not nil.
        let bad = try #require(await renderer.picture(for: MathRequest(tex: "\\frac{1}", display: false, theme: .solarized, dark: false, fontSize: 13)))
        #expect(bad.size.width > 10)
        #expect(await renderer.picture(for: request) === fraction)
        // Transparent, so the editor's selection shows through.
        let tiff = try #require(fraction.image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        let corner = try #require(bitmap.colorAt(x: 0, y: 0))
        #expect(corner.alphaComponent < 0.01, "corner alpha \(corner.alphaComponent)")
    }
}
