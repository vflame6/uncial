import AppKit
import PDFKit
import Testing
import UncialCore
@testable import Uncial

@MainActor
@Suite(.serialized) struct DocumentExporterTests {
    private let directory = TemporaryDirectory()
    private var folder: URL { directory.url }

    private func snapshot(_ text: String) -> ExportSnapshot {
        ExportSnapshot(text: text, fileURL: folder.appendingPathComponent("note.md"), theme: .macOS, remoteContent: false, attachments: .direct)
    }

    /// The window's text goes out as it is, unsaved edits included, named after the document.
    @Test func snapshotTakesTheEditorsText() {
        let model = DocumentViewModel(fileURL: folder.appendingPathComponent("note.md"), initialText: "saved", starts: false)
        model.updateText("typed")
        let snapshot = ExportSnapshot(model: model)
        #expect(snapshot.text == "typed" && snapshot.fileName == "note.md" && snapshot.title == "note")
    }

    /// The HTML page stands on its own: styles, the local picture inlined, no WebKit-only colors, a
    /// policy that keeps script off; a second export replaces the first.
    @Test func writesAStandaloneHTMLPage() async throws {
        try Data(base64Encoded: "R0lGODlhAQABAAAAACw=")!.write(to: folder.appendingPathComponent("dot.gif"))
        let url = folder.appendingPathComponent("note.html")
        try await DocumentExporter.write(snapshot("# Title\n\nFirst *text*.\n\n![dot](dot.gif)"), as: .html, to: url)
        try await DocumentExporter.write(snapshot("# Title\n\nSome *text*.\n\n![dot](dot.gif)"), as: .html, to: url)
        let html = try String(contentsOf: url, encoding: .utf8)
        #expect(html.contains("<title>note</title>"))
        #expect(html.contains("Some <em>text</em>.") && !html.contains("First"))
        #expect(html.contains("src=\"data:image/gif;base64,"))
        #expect(html.contains("http-equiv=\"Content-Security-Policy\""))
        #expect(!html.contains("-apple-system-") && html.contains("--system-label: rgba("))
    }

    /// The user's stylesheet goes out with the page, as the window shows it: in the HTML file's styles,
    /// and applied to what the PDF prints.
    @Test func exportsCarryTheCustomStylesheet() async throws {
        var styled = snapshot("# Title\n\nBody words.")
        styled.customCSS = "h1 { display: none; }"
        let page = folder.appendingPathComponent("styled.html")
        try await DocumentExporter.write(styled, as: .html, to: page)
        let html = try String(contentsOf: page, encoding: .utf8)
        #expect(try #require(html.range(of: "h1 { display: none; }")).lowerBound < (try #require(html.range(of: "</style>"))).lowerBound)
        let paper = folder.appendingPathComponent("styled.pdf")
        try await DocumentExporter.write(styled, as: .pdf, to: paper)
        let text = try #require(PDFDocument(url: paper)?.string)
        #expect(text.contains("Body words.") && !text.contains("Title"))
        let model = DocumentViewModel(fileURL: folder.appendingPathComponent("note.md"), initialText: "saved", starts: false)
        #expect(ExportSnapshot(model: model, customCSS: "p { color: red; }").customCSS == "p { color: red; }")
    }

    /// A diagram only mermaid.js draws goes out as a picture, light and dark, not as its source.
    @Test func exportsDiagramsOnlyMermaidJSDraws() async throws {
        let url = folder.appendingPathComponent("pie.html")
        try await DocumentExporter.write(snapshot("```mermaid\npie title Pets\n    \"Dogs\" : 3\n    \"Cats\" : 2\n```"), as: .html, to: url)
        let html = try String(contentsOf: url, encoding: .utf8)
        #expect(html.contains("<figure class=\"mermaid\"><div class=\"light\">"))
        #expect(!html.contains("pie title Pets</code>"))
    }

    /// A large flowchart is laid out off the main actor, as the window's render does it (PERF-8): on the
    /// main thread the layout froze the window for a second and more, and beautiful-mermaid's context,
    /// made there, left its collector's timers on the main run loop to wait out every later layout.
    @Test func exportLaysOutDiagramsOffTheMainActor() async throws {
        let run = UUID().uuidString.prefix(8)
        let edges = (0..<70).map { "  N\($0)[\"\(run) \($0)\"] --> N\($0 + 1)\n  N\($0) --> M\($0 % 9)" }.joined(separator: "\n")
        let url = folder.appendingPathComponent("flowchart.html")
        var finished = false
        let exporting = Task { @MainActor in
            try await DocumentExporter.write(snapshot("```mermaid\ngraph TD\n\(edges)\n```"), as: .html, to: url)
            finished = true
        }
        let start = ContinuousClock.now
        var last = start
        var longest: Duration = .zero
        while !finished, ContinuousClock.now - start < .seconds(60) {
            try await Task.sleep(for: .milliseconds(5))
            let now = ContinuousClock.now
            longest = max(longest, now - last)
            last = now
        }
        try await exporting.value
        #expect(try String(contentsOf: url, encoding: .utf8).contains("<figure class=\"mermaid\"><svg"))
        // Other suites' main-actor tests run in between in a full run (up to about 0.3 s).
        #expect(longest < .milliseconds(600), "the main actor stalled \(longest)")
    }

    @Test func writesAPDF() async throws {
        let url = folder.appendingPathComponent("note.pdf")
        try await DocumentExporter.write(snapshot("# Title\n\nUnsaved words."), as: .pdf, to: url)
        let document = try #require(PDFDocument(url: url))
        #expect(document.string?.contains("Unsaved words.") == true)
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "note")
    }

    /// A picture of one color, `side` pixels square, as PNG data.
    private func picture(_ color: NSColor, side: Int = 64) throws -> Data {
        let rep = bitmap(width: side, height: side, background: color) { _ in }
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    /// How many of the pixels sampled from the PDF's first page are magenta.
    private func magentaPixels(in url: URL) throws -> Int {
        let page = try #require(PDFDocument(url: url)?.page(at: 0))
        let image = page.thumbnail(of: NSSize(width: 306, height: 396), for: .mediaBox)
        let rep = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
        var count = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                if color.redComponent > 0.8, color.blueComponent > 0.8, color.greenComponent < 0.3 { count += 1 }
            }
        }
        return count
    }

    /// A note in `notes` that shows a picture of its own and, by an absolute path, one from another
    /// folder: the page a document from somewhere else would be, naming a picture of the reader's.
    private func noteWithAnOutsidePicture() throws -> (snapshot: ExportSnapshot, secret: URL) {
        try directory.file("notes/dot.gif", Data(base64Encoded: "R0lGODlhAQABAAAAACw=")!)
        let secret = try directory.file("pictures/secret.png", try picture(.magenta))
        let text = "# Note\n\n![own](dot.gif)\n\n<img src=\"\(secret.path)\" width=\"200\" height=\"200\">\n"
        return (ExportSnapshot(text: text, fileURL: directory.url("notes/note.md"), theme: .macOS, remoteContent: false, attachments: AttachmentSearch()), secret)
    }

    /// An absolute path to a picture outside the document's folder is not embedded without the
    /// reader's word: the HTML file carries the document's own picture and not that one, which is
    /// named for the panel to ask about; with the word given it is there.
    @Test func anHTMLExportCarriesAnOutsidePictureOnlyWithTheReadersWord() async throws {
        var (snapshot, secret) = try noteWithAnOutsidePicture()
        #expect(await DocumentExporter.outsideImages(of: snapshot).map(\.lastPathComponent) == ["secret.png"])
        let page = folder.appendingPathComponent("note.html")
        let omitted = try await DocumentExporter.write(snapshot, as: .html, to: page)
        #expect(omitted.map(\.lastPathComponent) == ["secret.png"])
        let held = try String(contentsOf: page, encoding: .utf8)
        #expect(held.contains("src=\"data:image/gif;base64,") && !held.contains("data:image/png;base64,"))
        #expect(held.contains("data-outside-src=\"\(secret.path)\"") && !held.contains(" src=\"\(secret.path)\""))
        snapshot.embedsOutsideImages = true
        #expect(try await DocumentExporter.write(snapshot, as: .html, to: page).isEmpty)
        let carried = try String(contentsOf: page, encoding: .utf8)
        #expect(carried.contains("src=\"data:image/png;base64,") && !carried.contains("data-outside-src"))
        // A document whose pictures are its own is not asked about.
        #expect(await DocumentExporter.outsideImages(of: self.snapshot("![dot](dot.gif)")).isEmpty)
    }

    /// The PDF is printed from the same page: the outside picture is on its paper only with the
    /// reader's word.
    @Test func aPDFExportCarriesAnOutsidePictureOnlyWithTheReadersWord() async throws {
        var (snapshot, _) = try noteWithAnOutsidePicture()
        let held = folder.appendingPathComponent("held.pdf")
        #expect(try await DocumentExporter.write(snapshot, as: .pdf, to: held).count == 1)
        #expect(try magentaPixels(in: held) == 0)
        snapshot.embedsOutsideImages = true
        let carried = folder.appendingPathComponent("carried.pdf")
        #expect(try await DocumentExporter.write(snapshot, as: .pdf, to: carried).isEmpty)
        #expect(try magentaPixels(in: carried) > 500)
    }

    /// What the reader answers when asked about outside pictures.
    @MainActor private final class Reader {
        var answer = OutsideImages.Answer.leaveOut
    }

    /// Print saves a PDF as well as it prints, so it asks first: the answer decides whether the
    /// outside pictures are on the pages, and Cancel prints nothing. A document with none is not asked.
    @Test func printAsksAboutOutsidePictures() async throws {
        let (snapshot, _) = try noteWithAnOutsidePicture()
        let exporter = DocumentExporter()
        var printed: [ExportSnapshot] = []
        var asked: [[String]] = []
        let reader = Reader()
        exporter.printDocument = { snapshot, _ in printed.append(snapshot) }
        exporter.askAboutOutsideImages = { images, name, _ in
            asked.append(images.map(\.lastPathComponent) + [name])
            return reader.answer
        }
        func print(_ snapshot: ExportSnapshot) async {
            exporter.print(snapshot, window: nil)
            await eventually(within: 10) { !exporter.isRunning }
        }
        await print(snapshot)
        #expect(asked == [["secret.png", "note.md"]])
        #expect(printed.count == 1 && printed.last?.embedsOutsideImages == false)
        reader.answer = .include
        await print(snapshot)
        #expect(printed.count == 2 && printed.last?.embedsOutsideImages == true)
        reader.answer = .cancel
        await print(snapshot)
        #expect(printed.count == 2 && asked.count == 3 && !exporter.isRunning)
        await print(self.snapshot("# Own\n\n![dot](dot.gif)"))
        #expect(printed.count == 3 && asked.count == 3)
    }

    /// A failed write reaches the user, and the menu item comes back.
    @Test func reportsAFailure() async {
        let exporter = DocumentExporter()
        var reported: Error?
        exporter.reportError = { error, _ in reported = error }
        await exporter.export(snapshot("# Title"), as: .html, to: folder.appendingPathComponent("missing/note.html"), window: nil)
        #expect(reported != nil)
        #expect(exporter.isRunning == false)
    }
}
