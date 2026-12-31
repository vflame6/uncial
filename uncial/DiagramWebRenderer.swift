import AppKit
import UncialCore
import WebKit

/// One diagram, or one table, as Live Preview wants it: a bitmap in the editor's current look.
nonisolated struct DiagramRequest: Hashable {
    enum Kind: Hashable {
        /// A mermaid fence.
        case diagram
        /// A block of Markdown drawn as the page draws it: a table, or the front matter, which the page
        /// folds into one line.
        case table
    }

    var kind = Kind.diagram
    /// The fence text, as `MermaidRenderer.key(for:)` normalizes it; a table's or the front matter's Markdown.
    let source: String
    let theme: Theme
    let dark: Bool
    /// The editor's text scale; the bitmap's point size grows with it.
    let scale: CGFloat
    /// The room the editor has for the picture in points; diagrams that size to their container
    /// (mermaid.js gives them `width="100%"`) fill this before scaling.
    let width: CGFloat
    /// The bitmap's pixels per point: the scale of the sharpest screen there is (`ThemedTextView`), so
    /// that a screen of one pixel per point is not handed, and does not keep, four times the pixels it shows.
    var pixels: CGFloat = 2
}

/// One formula as Live Preview wants it: KaTeX's MathML drawn by WebKit at the editor's size.
nonisolated struct MathRequest: Hashable {
    let tex: String
    let display: Bool
    let theme: Theme
    let dark: Bool
    /// The editor's body size in points, the formula's font size.
    let fontSize: CGFloat
}

/// The official mermaid.js in a hidden web view, one per process and created on first use. It draws
/// the diagram types beautiful-mermaid lacks to SVG in the theme's light and dark colors for the
/// rendered page, and draws any diagram, and any formula (KaTeX's MathML, which needs a layout
/// engine to become pixels), to a bitmap for Live Preview. The page is a blank document carrying the
/// theme's stylesheet, with no access to files or the network, and mermaid runs with
/// `securityLevel: "strict"`; the document page itself still gets no script. Everything drawn for
/// the page also lands in `store` for the Quick Look extension, where WebKit cannot launch its
/// helper processes (probed 2026-09-16: "web process failed to launch").
@MainActor
final class DiagramWebRenderer: NSObject, WKNavigationDelegate {
    static let shared = DiagramWebRenderer()
    /// The official mermaid.js build, a resource of the app: WebKit cannot run in the extensions, so it
    /// stays out of UncialCore's bundle, which they embed (PERF-11).
    static var libraryURL: URL? {
        Bundle.main.url(forResource: "mermaid.min", withExtension: "js")
    }

    private var webView: WKWebView?
    private var window: NSWindow?
    private var pageLoaded: CheckedContinuation<Void, Never>?
    /// The stage's page is loaded; mermaid.js is evaluated in it.
    private var pageReady = false
    private var libraryLoaded = false
    private var stageTheme: Theme?
    /// What mermaid.js made of a source per theme, rejections included (nil), so a failing fence is not
    /// drawn again on every page render (PERF-7); the oldest go beyond `svgCacheLimit` entries.
    private var svgCache: [String: PreRenderedDiagram?] = [:]
    private var svgCacheOrder: [String] = []
    static let svgCacheLimit = 256
    /// How many sources went to mermaid.js on the stage, for tests.
    private(set) var stageRenders = 0
    /// Bitmaps drawn for Live Preview, oldest first out once they hold more than `imageCacheLimit`
    /// bytes of pixels (WebKit's snapshots keep their pixels resident in its helper process).
    private var imageCache: [DiagramRequest: NSImage] = [:]
    private var imageCacheOrder: [DiagramRequest] = []
    private var imageCacheBytes = 0
    static let imageCacheLimit = 128 * 1024 * 1024
    private var mathCache: [MathRequest: MathPicture] = [:]
    private var nextID = 0
    private var last: Task<Void, Never> = Task {}
    /// How long one diagram may take before it counts as failed.
    var timeout: Duration = .seconds(20)
    /// Where the page's diagrams are kept for Quick Look; the app sets it at launch.
    var store: DiagramStore?

    private struct TimedOut: Error {}

    // MARK: SVG for the page

    /// Light and dark SVG for every source mermaid.js accepts, keyed by source; the rest are left out.
    /// A cancelled caller (a page render superseded by typing) gets what is done and starts nothing more.
    func render(_ sources: [String], theme: Theme) async -> [String: PreRenderedDiagram] {
        var result: [String: PreRenderedDiagram] = [:]
        for source in sources {
            guard !Task.isCancelled else { break }
            if let diagram = await variants(for: source, theme: theme) {
                result[source] = diagram
            }
        }
        return result
    }

    /// Hands Quick Look's store the diagrams of `sources` drawn so far: the app calls it with what the
    /// saved file holds, since Quick Look previews the file on disk (BUG-20: every version typed went
    /// into the 400-file store and pushed out other documents' diagrams).
    func keepForQuickLook(_ sources: [String], theme: Theme) {
        guard let store else { return }
        var diagrams: [String: PreRenderedDiagram] = [:]
        for source in sources {
            if let diagram = svgCache[theme.rawValue + "\u{0}" + source] ?? nil { diagrams[source] = diagram }
        }
        if !diagrams.isEmpty { store.save(diagrams, theme: theme) }
    }

    private func variants(for source: String, theme: Theme) async -> PreRenderedDiagram? {
        let key = theme.rawValue + "\u{0}" + source
        if let cached = svgCache[key] { return cached }
        guard !Task.isCancelled else { return nil }
        // nil: nothing to remember (superseded, the stage unavailable or timed out); .some(nil): mermaid.js
        // rejected the source.
        let outcome = await serialized { () -> PreRenderedDiagram?? in
            // Another request may have drawn it while this one waited.
            if let cached = self.svgCache[key] { return cached }
            guard !Task.isCancelled, let webView = await self.prepare(theme: theme, library: true) else { return nil }
            self.stageRenders += 1
            self.nextID += 1
            let id = self.nextID
            let palette = theme.diagramPalette
            do {
                guard let light = try await self.svg(source, colors: palette.light, dark: false, id: "mermaid-light-\(id)", in: webView),
                      let dark = try await self.svg(source, colors: palette.dark, dark: true, id: "mermaid-dark-\(id)", in: webView) else {
                    return .some(nil)
                }
                return .some(PreRenderedDiagram(light: light, dark: dark))
            } catch {
                return nil
            }
        }
        guard let outcome else { return nil }
        remember(outcome, for: key)
        return outcome
    }

    private func remember(_ diagram: PreRenderedDiagram?, for key: String) {
        if svgCache.updateValue(diagram, forKey: key) == nil {
            svgCacheOrder.append(key)
        }
        while svgCacheOrder.count > Self.svgCacheLimit {
            svgCache.removeValue(forKey: svgCacheOrder.removeFirst())
        }
    }

    /// The SVG, or nil when mermaid.js rejects the source; throws `TimedOut` when the stage ran out of
    /// time, which says nothing about the source.
    private func svg(_ source: String, colors: DiagramPalette.Colors, dark: Bool, id: String, in webView: WKWebView) async throws -> String? {
        let body = """
        mermaid.initialize({ startOnLoad: false, securityLevel: "strict", theme: "base", darkMode: dark, themeVariables: variables,
                             fontFamily: "system-ui, -apple-system, sans-serif", flowchart: { htmlLabels: false }, logLevel: 5 });
        const result = await mermaid.render(id, text);
        return result.svg;
        """
        let arguments: [String: Any] = ["id": id, "text": source, "dark": dark, "variables": Self.themeVariables(colors)]
        let value: Any?
        do {
            value = try await withTimeout { try await webView.callAsyncJavaScript(body, arguments: arguments, in: nil, contentWorld: .page) }
        } catch let error as TimedOut {
            throw error
        } catch {
            return nil
        }
        guard let svg = value as? String, svg.hasPrefix("<svg") else { return nil }
        return svg
    }

    /// mermaid's `base` theme derives the rest from these.
    static func themeVariables(_ colors: DiagramPalette.Colors) -> [String: String] {
        let background = hex(colors.background)
        let foreground = hex(colors.foreground)
        let accent = hex(colors.accent)
        let muted = hex(colors.muted)
        let primary = hex(mix(colors.accent, into: colors.background, 0.16))
        let secondary = hex(mix(colors.accent, into: colors.background, 0.08))
        let tertiary = hex(mix(colors.foreground, into: colors.background, 0.06))
        return [
            "background": background, "textColor": foreground, "titleColor": foreground, "lineColor": muted,
            "primaryColor": primary, "primaryTextColor": foreground, "primaryBorderColor": accent,
            "secondaryColor": secondary, "secondaryTextColor": foreground, "secondaryBorderColor": muted,
            "tertiaryColor": tertiary, "tertiaryTextColor": foreground, "tertiaryBorderColor": muted,
            "mainBkg": primary, "nodeBorder": accent, "clusterBkg": tertiary, "clusterBorder": muted,
            "edgeLabelBackground": background, "noteBkgColor": tertiary, "noteTextColor": foreground, "noteBorderColor": muted,
            "pieTitleTextColor": foreground, "pieSectionTextColor": foreground, "pieLegendTextColor": foreground,
            "pieStrokeColor": background, "pieOuterStrokeColor": muted,
            "sectionBkgColor": tertiary, "altSectionBkgColor": background, "sectionBkgColor2": secondary,
            "taskBkgColor": primary, "taskBorderColor": accent, "taskTextColor": foreground, "taskTextLightColor": foreground,
            "taskTextDarkColor": foreground, "taskTextOutsideColor": foreground, "taskTextClickableColor": accent,
            "activeTaskBkgColor": secondary, "activeTaskBorderColor": accent, "doneTaskBkgColor": tertiary, "doneTaskBorderColor": muted,
            "gridColor": muted, "todayLineColor": accent, "labelColor": foreground, "altBackground": tertiary,
            "fontSize": "15px",
        ]
    }

    static func hex(_ rgb: UInt32) -> String {
        String(format: "#%06X", rgb & 0xFFFFFF)
    }

    /// `amount` of `color` blended into `base`, per channel.
    static func mix(_ color: UInt32, into base: UInt32, _ amount: Double) -> UInt32 {
        var result: UInt32 = 0
        for shift in [16, 8, 0] as [UInt32] {
            let top = Double((color >> shift) & 0xFF)
            let bottom = Double((base >> shift) & 0xFF)
            let channel = UInt32((bottom + (top - bottom) * amount).rounded()) & 0xFF
            result |= channel << shift
        }
        return result
    }

    // MARK: Bitmaps for Live Preview

    /// The picture drawn for `request` before, if it is still kept: an editor built anew (another mode,
    /// another window on the same text) has its pictures in its first pass, with nothing to wait for.
    func cachedImage(for request: DiagramRequest) -> NSImage? {
        imageCache[request]
    }

    /// The diagram drawn at its natural size times `request.scale`, with `request.pixels` pixels a
    /// point; nil when no engine accepts it, and when `isWanted` says no once the request's turn on the
    /// stage has come: the editor asked for another width since, and nothing is drawn for the old one
    /// (a window that opens asks at the width it starts with, then at its own).
    func image(for request: DiagramRequest, isWanted: @escaping @MainActor () -> Bool = { true }) async -> NSImage? {
        if let cached = imageCache[request] { return cached }
        if request.kind == .table {
            let image = await tableImage(for: request, isWanted: isWanted)
            if let image { cache(image, for: request) }
            return image
        }
        let svg: String
        // beautiful-mermaid's layout takes hundreds of milliseconds for a large diagram (PERF-8): off the
        // main actor; MermaidRenderer is thread-safe.
        let source = request.source
        if let native = await Task.detached(priority: .userInitiated, operation: { MermaidRenderer.nativeSVG(for: source) }).value {
            svg = native
        } else if let diagram = await variants(for: request.source, theme: request.theme) {
            svg = request.dark ? diagram.dark : diagram.light
        } else {
            return nil
        }
        let image = await serialized { () -> NSImage? in
            guard isWanted(), let webView = await self.prepare(theme: request.theme) else { return nil }
            self.ensureWindow(around: webView)
            self.unstage(in: webView)
            webView.appearance = NSAppearance(named: request.dark ? .darkAqua : .aqua)
            let measure = """
            window.scrollTo(0, 0);
            const stage = document.getElementById("stage");
            stage.style.zoom = "";
            stage.style.textAlign = "";
            stage.style.width = width + "px";
            stage.style.fontSize = "";
            stage.style.padding = "";
            stage.innerHTML = svg;
            \(Self.awaitScheme)
            const box = stage.querySelector("svg").getBoundingClientRect();
            return [box.left + window.scrollX, box.top + window.scrollY, box.width, box.height];
            """
            let width = max(120, min(request.width, 4000)).rounded()
            guard let box = try? await self.withTimeout({ try await webView.callAsyncJavaScript(measure, arguments: ["svg": svg, "width": width, "dark": request.dark], in: nil, contentWorld: .page) }) as? [Double],
                  box.count == 4, box[2] > 0, box[3] > 0 else { return nil }
            let rect = CGRect(x: box[0], y: box[1], width: box[2].rounded(.up), height: box[3].rounded(.up))
            return await self.snapshot(of: rect, pixelsPerPoint: request.pixels * request.scale, pointSize: NSSize(width: rect.width * request.scale, height: rect.height * request.scale), in: webView)
        }
        if let image { cache(image, for: request) }
        return image
    }

    /// A table as the page has it: its Markdown rendered by the page's own pipeline and laid out by
    /// WebKit with the theme's sheet in a block `request.width` wide, where a table wider than that
    /// wraps its cells as it does on the page. The stage is zoomed like the page (`pageZoom`), and the
    /// picture covers the table's box. Front matter is drawn the same way: the picture is the page's
    /// folded block (`details.front-matter`), as wide as the stage.
    ///
    /// A table that is still too wide with its cells wrapped scrolls in that box on the page. A picture
    /// of the box would be the part that shows, and the rest out of reach: such a table is drawn whole
    /// instead, laid out as in the box, with the room of the box's scroll bar at its foot
    /// (`PageTypography.tableScrollbar`), so the picture comes wider than `request.width` and Live
    /// Preview scrolls it sideways (`MathPicture.Sideways`). No wider than `widestTable`, though.
    private func tableImage(for request: DiagramRequest, isWanted: @escaping @MainActor () -> Bool) async -> NSImage? {
        let source = request.source
        // Rendered beside the stage's queue, and taken in the picture's turn: the pictures of a text
        // come in the order they were asked for, the top of the text first (waited for here, a short
        // table's picture overtook the long ones before it).
        let rendering = Task.detached(priority: .userInitiated) { MarkdownRenderer().renderBody(source) }
        return await serialized { () -> NSImage? in
            guard isWanted() else {
                rendering.cancel()
                return nil
            }
            let html = await rendering.value
            guard let webView = await self.prepare(theme: request.theme) else { return nil }
            self.ensureWindow(around: webView)
            self.unstage(in: webView)
            guard let rect = await self.stage(table: html, for: request, in: webView) else { return nil }
            // A picture of too many pixels is a coarse one of the whole, with bands drawn as they show.
            if rect.width * rect.height * request.pixels * request.pixels > self.wholePixels {
                return await self.banded(request, html: html, rect: rect, in: webView)
            }
            return await self.snapshot(of: rect, pixelsPerPoint: request.pixels, pointSize: rect.size, in: webView)
        }
    }

    /// Puts the table `html` is on the stage as `request` asks and returns its box in the page; nil,
    /// and the stage cleared, when there is none.
    private func stage(table html: String, for request: DiagramRequest, in webView: WKWebView) async -> CGRect? {
        webView.appearance = NSAppearance(named: request.dark ? .darkAqua : .aqua)
        let measure = """
        window.scrollTo(0, 0);
        const stage = document.getElementById("stage");
        stage.style.zoom = zoom;
        stage.style.width = (width / zoom) + "px";
        stage.style.fontSize = "";
        stage.style.padding = "";
        stage.style.textAlign = "left";
        stage.innerHTML = html;
        \(Self.awaitScheme)
        const table = stage.querySelector("details.front-matter") || stage.querySelector("table");
        if (!table) { return null; }
        let foot = 0;
        if (table.tagName === "TABLE" && table.scrollWidth > table.clientWidth) {
            // What the box scrolls is the table at the least width its cells wrap to.
            table.style.width = "min-content";
            table.style.maxWidth = (limit / zoom) + "px";
            table.style.overflow = "hidden";
            foot = bar;
        }
        const box = table.getBoundingClientRect();
        return [box.left + window.scrollX, box.top + window.scrollY, box.width, box.height + foot];
        """
        let width = max(40, min(request.width, 4000)).rounded(.down)
        let arguments: [String: Any] = ["html": html, "width": Double(width), "zoom": Double(request.scale), "limit": Double(Self.widestTable),
                                        "bar": PageTypography.tableScrollbar * Double(request.scale), "dark": request.dark]
        guard let box = try? await self.withTimeout({ try await webView.callAsyncJavaScript(measure, arguments: arguments, in: nil, contentWorld: .page) }) as? [Double],
              box.count == 4, box[2] > 0, box[3] > 0 else {
            _ = try? await self.withTimeout { try await webView.callAsyncJavaScript(Self.clearStage, arguments: [:], in: nil, contentWorld: .page) }
            return nil
        }
        return CGRect(x: box[0], y: box[1], width: box[2], height: box[3])
    }

    // MARK: A table too large for one bitmap

    /// A table's picture with more pixels than this is not one bitmap (48 MB): a report's table of
    /// 1,400 by 20,000 points is 110 million pixels at two a point, 440 MB, and drawn with fewer it
    /// is not sharp. It is a coarse picture of the whole, `coarsePixels` at most, and bands of
    /// `bandPixels` at most across it (`PictureBands`), drawn when they show and kept within
    /// `bandLimit` bytes for all tables together.
    var wholePixels: CGFloat = 12_000_000
    var coarsePixels: CGFloat = 2_000_000
    var bandPixels: CGFloat = 2_000_000
    var bandLimit = 64 * 1024 * 1024
    /// A band is no shorter and no taller than this, in points.
    private static let bandHeights: ClosedRange<CGFloat> = 128...2048

    /// The table whose bands are being drawn stays on the stage between them, and its box.
    private weak var staged: PictureBands?
    private var stagedBox = CGRect.zero
    /// The bands that are kept, the ones drawn longest ago first.
    private var keptBands: [(bands: () -> PictureBands?, index: Int, bytes: Int)] = []

    /// The coarse picture of the table on the stage, with its bands to come.
    private func banded(_ request: DiagramRequest, html: String, rect: CGRect, in webView: WKWebView) async -> NSImage? {
        let density = min(request.pixels, (coarsePixels / max(rect.width * rect.height, 1)).squareRoot())
        guard let coarse = await snapshot(of: rect, pixelsPerPoint: density, pointSize: rect.size, in: webView, clears: false) else { return nil }
        let height = (bandPixels / max(rect.width * request.pixels * request.pixels, 1)).rounded(.down)
        let bands = PictureBands(request: request, html: html, size: rect.size, height: min(max(height, Self.bandHeights.lowerBound), Self.bandHeights.upperBound),
                                 pixels: request.pixels)
        bands.draw = { [weak self] in self?.drawBands(of: $0) }
        bands.attach(to: coarse)
        staged = bands
        stagedBox = rect
        return coarse
    }

    /// Has every band of `bands` that is wanted and not here drawn, each in its turn on the stage.
    private func drawBands(of bands: PictureBands) {
        for index in bands.wanted.sorted() where bands.image(at: index) == nil && !bands.pending.contains(index) {
            bands.pending.insert(index)
            Task { @MainActor [weak self, weak bands] in
                guard let self, let bands else { return }
                let image = await self.band(index, of: bands)
                bands.pending.remove(index)
                guard let image else { return }
                bands.keep(image, at: index)
                self.keep(index, of: bands, bytes: Self.bytes(of: image))
                NotificationCenter.default.post(name: PictureBands.landed, object: bands)
            }
        }
    }

    /// Band `index` of the table at full sharpness; nil when it is no longer wanted once its turn
    /// has come (the view was scrolled on), or cannot be drawn.
    func band(_ index: Int, of bands: PictureBands) async -> NSImage? {
        await serialized { () -> NSImage? in
            guard bands.wanted.contains(index), bands.image(at: index) == nil, let webView = await self.prepare(theme: bands.request.theme) else { return nil }
            self.ensureWindow(around: webView)
            if self.staged !== bands {
                self.unstage(in: webView)
                guard let box = await self.stage(table: bands.html, for: bands.request, in: webView) else { return nil }
                self.staged = bands
                self.stagedBox = box
            }
            let band = bands.rect(of: index)
            let rect = CGRect(x: self.stagedBox.minX, y: self.stagedBox.minY + band.minY, width: self.stagedBox.width, height: band.height)
            guard rect.height > 0 else { return nil }
            return await self.snapshot(of: rect, pixelsPerPoint: bands.pixels, pointSize: rect.size, in: webView, scrolls: true, clears: false)
        }
    }

    /// Notes a band that was drawn, and gives up the ones drawn longest ago that are not wanted now
    /// once all of them together are more than `bandLimit`.
    private func keep(_ index: Int, of bands: PictureBands, bytes: Int) {
        keptBands.removeAll { entry in
            guard let other = entry.bands() else { return true }
            return other === bands && entry.index == index
        }
        keptBands.append(({ [weak bands] in bands }, index, bytes))
        var total = keptBands.reduce(0) { $0 + $1.bytes }
        var position = 0
        while total > bandLimit, position < keptBands.count - 1 {
            let entry = keptBands[position]
            guard let other = entry.bands(), !other.wanted.contains(entry.index) else {
                position += 1
                continue
            }
            other.drop(entry.index)
            total -= entry.bytes
            keptBands.remove(at: position)
        }
    }

    /// Before anything else goes on the stage: the table kept there for its bands is forgotten, and
    /// the stage has its own size again.
    private func unstage(in webView: WKWebView) {
        staged = nil
        if self.webView === webView, webView.frame.size != Self.stageSize {
            window?.setContentSize(Self.stageSize)
            webView.frame = NSRect(origin: .zero, size: Self.stageSize)
        }
    }

    /// Waits, in a stage script, until the page has the color scheme asked for (`dark`): the view's
    /// appearance, set just before, reaches the page a moment later. Nearly always it is there already;
    /// every picture used to wait 30 ms here instead, a second and a half for a text of fifty tables.
    private static let awaitScheme = """
    for (let turn = 0; turn < 200 && window.matchMedia("(prefers-color-scheme: dark)").matches !== dark; turn++) {
        await new Promise(resolve => setTimeout(resolve, 5));
    }
    """

    /// The widest picture of a table, in points: a wider table is cut there. The bitmap has twice as
    /// many pixels each way and stays in memory while the table shows.
    static let widestTable: CGFloat = 6000

    /// Empties the stage and takes back what a table's picture set on it.
    private static let clearStage = "const stage = document.getElementById('stage'); stage.innerHTML = ''; stage.style.zoom = ''; stage.style.textAlign = ''; window.scrollTo(0, 0);"

    private func cache(_ image: NSImage, for request: DiagramRequest) {
        guard imageCache.updateValue(image, forKey: request) == nil else { return }
        imageCacheOrder.append(request)
        imageCacheBytes += Self.bytes(of: image)
        while imageCacheBytes > Self.imageCacheLimit, imageCacheOrder.count > 1 {
            let oldest = imageCacheOrder.removeFirst()
            if let evicted = imageCache.removeValue(forKey: oldest) {
                imageCacheBytes -= Self.bytes(of: evicted)
            }
        }
    }

    private static func bytes(of image: NSImage) -> Int {
        image.representations.map { $0.pixelsWide * $0.pixelsHigh * 4 }.max() ?? 0
    }

    /// The formula at `request.fontSize` in the page's text color, with 2× pixels and its baseline;
    /// nil when the stage is unavailable. Bad TeX draws as KaTeX's red source, like on the page.
    func picture(for request: MathRequest) async -> MathPicture? {
        if let cached = mathCache[request] { return cached }
        let html = MathRenderer.mathML(request.tex, display: request.display)
        let picture = await serialized { () -> MathPicture? in
            guard let webView = await self.prepare(theme: request.theme) else { return nil }
            self.ensureWindow(around: webView)
            self.unstage(in: webView)
            webView.appearance = NSAppearance(named: request.dark ? .darkAqua : .aqua)
            // The marker, an empty inline block, sits on the baseline of the formula's line.
            let measure = """
            window.scrollTo(0, 0);
            const stage = document.getElementById("stage");
            stage.style.zoom = "";
            stage.style.textAlign = "";
            stage.style.width = "max-content";
            stage.style.fontSize = size + "px";
            stage.style.padding = "4px";
            stage.innerHTML = html + '<span id="stage-baseline" style="display: inline-block; width: 0; height: 0"></span>';
            \(Self.awaitScheme)
            const box = (stage.querySelector("math") || stage.firstElementChild).getBoundingClientRect();
            const marker = document.getElementById("stage-baseline").getBoundingClientRect();
            return [box.left + window.scrollX, box.top + window.scrollY, box.width, box.height, marker.top + window.scrollY];
            """
            guard let box = try? await self.withTimeout({ try await webView.callAsyncJavaScript(measure, arguments: ["html": html, "size": Double(request.fontSize), "dark": request.dark], in: nil, contentWorld: .page) }) as? [Double],
                  box.count == 5, box[2] > 0, box[3] > 0 else { return nil }
            // One pixel around the box for ink that overhangs it.
            let rect = CGRect(x: floor(box[0]) - 1, y: floor(box[1]) - 1, width: ceil(box[0] + box[2]) - floor(box[0]) + 2, height: ceil(box[1] + box[3]) - floor(box[1]) + 2)
            let baseline = min(max((box[4] - rect.minY).rounded(), 0), rect.height)
            guard let snapshot = await self.snapshot(of: rect, pixelsPerPoint: 2, pointSize: rect.size, in: webView) else { return nil }
            // The line holds the formula's own box; the picture is cut a little larger.
            // (A block of display math has the marker on the line after it: it stands on the baseline.)
            let above = min(max(box[4] - box[1], 0), box[3])
            let formula = MathPicture.Box(above: above, below: box[3] - above, width: box[2], left: box[0] - rect.minX)
            return MathPicture(image: snapshot, size: rect.size, baseline: baseline, box: formula)
        }
        if let picture { mathCache[request] = picture }
        return picture
    }

    /// The page area `rect` at `pixelsPerPoint`, sized `pointSize`; the viewport grows to cover it
    /// first (the snapshot covers the viewport only) and goes back to its size after, and the stage is
    /// cleared. A picture that would have more than `mostPixels` is drawn with that many, less sharp.
    ///
    /// With `scrolls` the page is scrolled to the rect instead, and the viewport only as large as the
    /// rect: a band of a table of 20,000 points. Without `clears` what is on the stage stays there.
    private func snapshot(of rect: CGRect, pixelsPerPoint: CGFloat, pointSize: NSSize, in webView: WKWebView, scrolls: Bool = false, clears: Bool = true) async -> NSImage? {
        var seen = rect
        let needed = scrolls ? NSSize(width: rect.maxX, height: rect.height + 2 * Self.bandMargin) : NSSize(width: rect.maxX, height: rect.maxY)
        let grows = needed.width > webView.frame.width || needed.height > webView.frame.height
        if grows {
            let size = NSSize(width: max(webView.frame.width, needed.width + 40), height: max(webView.frame.height, needed.height + 40))
            window?.setContentSize(size)
            webView.frame = NSRect(origin: .zero, size: size)
            // The page has its new size a moment later.
            _ = try? await withTimeout {
                try await webView.callAsyncJavaScript(Self.awaitViewport, arguments: ["width": Double(needed.width), "height": Double(needed.height)], in: nil, contentWorld: .page)
            }
        }
        if scrolls {
            // As far as the page goes: its end is no further down than the rect's.
            guard let scrolled = try? await withTimeout({
                try await webView.callAsyncJavaScript(Self.scrollPage, arguments: ["top": Double(max(0, rect.minY - Self.bandMargin))], in: nil, contentWorld: .page)
            }) as? Double else { return nil }
            seen = rect.offsetBy(dx: 0, dy: -CGFloat(scrolled))
            guard seen.minY >= 0, seen.maxY <= webView.frame.height else { return nil }
        }
        let configuration = WKSnapshotConfiguration()
        configuration.rect = seen
        let density = min(pixelsPerPoint, (Self.mostPixels / max(rect.width * rect.height, 1)).squareRoot())
        configuration.snapshotWidth = NSNumber(value: Double(rect.width * density))
        let snapshot = try? await withTimeout({ try await webView.takeSnapshot(configuration: configuration) })
        if snapshot != nil, clears {
            _ = try? await withTimeout { try await webView.callAsyncJavaScript(Self.clearStage, arguments: [:], in: nil, contentWorld: .page) }
        }
        // After a timeout the stage is gone, with its window. A table kept for its bands keeps the
        // viewport of a band until something else is staged (`unstage`).
        if grows, !scrolls, self.webView === webView {
            window?.setContentSize(Self.stageSize)
            webView.frame = NSRect(origin: .zero, size: Self.stageSize)
        }
        snapshot?.size = pointSize
        return snapshot
    }

    /// The room the viewport has above and below a band it is scrolled to.
    private static let bandMargin: CGFloat = 20

    /// Scrolls the page to `top`, or as far as it goes, and says where it stands. (No frame is
    /// waited for: a page that is never shown gets none, and the snapshot is taken of the page as it
    /// is then.)
    private static let scrollPage = """
    window.scrollTo(0, top);
    return window.scrollY;
    """

    /// The stage's size between pictures. A picture larger than this has the stage grow for its
    /// snapshot; left that large (a table of 20,000 points), the page kept that much of itself drawn.
    private static let stageSize = NSSize(width: 1200, height: 900)

    /// The most pixels of one picture: 128 MB of them. A table of 1,400 by 20,000 points has 110
    /// million at two pixels a point, and is drawn at one.
    static let mostPixels: CGFloat = 32_000_000

    /// Waits, in a stage script, until the page is `width` by `height` at least.
    private static let awaitViewport = """
    for (let turn = 0; turn < 200 && (window.innerWidth < width || window.innerHeight < height); turn++) {
        await new Promise(resolve => setTimeout(resolve, 5));
    }
    """

    /// Snapshots need the view in a window; it is never shown.
    private func ensureWindow(around webView: WKWebView) {
        guard window == nil else { return }
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        self.window = window
    }

    // MARK: The stage

    /// Has the stage built before the first picture is asked for: its process takes a moment to
    /// start, which the first table of a window otherwise waits for, as source.
    func warmUp(theme: Theme) {
        guard webView == nil, !isWarmingUp else { return }
        isWarmingUp = true
        Task { @MainActor in
            await self.serialized { _ = await self.prepare(theme: theme) }
            self.isWarmingUp = false
        }
    }

    private var isWarmingUp = false

    /// The web view with the page for `theme` loaded, and with `library` mermaid.js evaluated in it
    /// (nil when that is missing). Only the diagrams mermaid.js draws need the library: tables,
    /// formulas and beautiful-mermaid's drawings are on the stage without the quarter of a second it
    /// takes to read 5.6 MB of script.
    private func prepare(theme: Theme, library: Bool = false) async -> WKWebView? {
        let webView: WKWebView
        if let existing = self.webView {
            webView = existing
        } else {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            // mermaid.js comes in as a string and the page needs nothing from the web: whatever a
            // diagram names (an image shape's URL) is not fetched, whether remote content is on or off.
            if let rules = await RemoteContentBlocker.shared.ruleList() {
                configuration.userContentController.add(rules)
            }
            let view = WKWebView(frame: NSRect(origin: .zero, size: Self.stageSize), configuration: configuration)
            // Transparent snapshots, so a picture shows the editor's selection through (the page's own
            // background is transparent too).
            view.setValue(false, forKey: "drawsBackground")
            view.navigationDelegate = self
            self.webView = view
            webView = view
        }
        if !pageReady {
            let loaded = try? await withTimeout { () -> Bool in
                await withCheckedContinuation { continuation in
                    self.pageLoaded = continuation
                    webView.loadHTMLString(Self.page(theme: theme), baseURL: nil)
                }
                return true
            }
            pageLoaded = nil
            guard loaded == true else { return nil }
            stageTheme = theme
            pageReady = true
            libraryLoaded = false
            staged = nil
        }
        if library, !libraryLoaded {
            guard let url = Self.libraryURL, let source = try? String(contentsOf: url, encoding: .utf8) else { return nil }
            guard (try? await withTimeout({ () -> Bool in
                await self.evaluate(source, in: webView)
                return true
            })) == true else { return nil }
            libraryLoaded = true
        }
        if stageTheme != theme {
            // The theme's stylesheet swaps in place; the library stays loaded.
            // `try?` flattens the script's own nil result: say `true` for a call that finished.
            guard (try? await withTimeout({ () -> Bool in
                _ = try await webView.callAsyncJavaScript("document.getElementById('theme').textContent = css;", arguments: ["css": Stylesheet.css(for: theme)], in: nil, contentWorld: .page)
                return true
            })) == true else { return nil }
            stageTheme = theme
            staged = nil
        }
        return webView
    }

    /// The document page with only an empty figure, which keeps its natural size and no padding.
    static func page(theme: Theme) -> String {
        let overrides = """
        <style id="stage-style">
        html, body { background: transparent; }
        .markdown-body { max-width: none; padding: 0; margin: 0; }
        figure.mermaid { margin: 0; text-align: left; }
        figure.mermaid svg { display: block; }
        </style>
        </head>
        """
        return HTMLDocument.wrap(body: "<figure class=\"mermaid\" id=\"stage\"></figure>", title: "diagrams", theme: theme)
            .replacingOccurrences(of: "<style>", with: "<style id=\"theme\">")
            .replacingOccurrences(of: "</head>", with: overrides)
    }

    /// The callback form: the async `evaluateJavaScript` traps when a script yields `undefined`.
    private func evaluate(_ script: String, in webView: WKWebView) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            webView.evaluateJavaScript(script) { _, _ in continuation.resume() }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded?.resume()
        pageLoaded = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        pageLoaded?.resume()
        pageLoaded = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        pageLoaded?.resume()
        pageLoaded = nil
    }

    /// A process that cannot launch (the Quick Look sandbox) or dies ends the wait too.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        pageLoaded?.resume()
        pageLoaded = nil
        pageReady = false
        libraryLoaded = false
        staged = nil
    }

    /// Whether `script` runs to its end on the stage the way a render's calls do: one at a time, and
    /// given up after `timeout`. For tests.
    func finishesOnStage(_ script: String) async -> Bool {
        await serialized {
            guard let webView = await self.prepare(theme: .default) else { return false }
            return (try? await self.withTimeout { () -> Bool in
                _ = try await webView.callAsyncJavaScript(script, arguments: [:], in: nil, contentWorld: .page)
                return true
            }) == true
        }
    }

    /// One diagram at a time on the stage. A caller's cancellation reaches the body, which checks it
    /// once its turn comes.
    private func serialized<T>(_ body: @escaping @MainActor () async -> T) async -> T {
        let previous = last
        let task = Task { @MainActor () -> T in
            await previous.value
            return await body()
        }
        last = Task { _ = await task.value }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    /// `body`'s result, or `TimedOut` once `timeout` has passed, whichever comes first. WebKit's calls
    /// ignore cancellation, so the body is left to finish on its own, and a timeout takes the stage down
    /// with it (STAB-3, 2026-09-26: a task group waited for the very call it was meant to abandon, so one
    /// hung render stopped every later diagram and formula).
    private func withTimeout<T>(_ body: @escaping @MainActor () async throws -> T) async throws -> T {
        let limit = timeout
        let result = await withCheckedContinuation { (continuation: CheckedContinuation<Result<T, Error>, Never>) in
            let outcome = FirstOutcome(continuation)
            let timer = Task { @MainActor in
                do {
                    try await Task.sleep(for: limit)
                    outcome.settle(.failure(TimedOut()))
                } catch {}
            }
            Task { @MainActor in
                do {
                    outcome.settle(.success(try await body()))
                } catch {
                    outcome.settle(.failure(error))
                }
                timer.cancel()
            }
        }
        if case .failure(let error) = result, error is TimedOut {
            resetStage()
        }
        return try result.get()
    }

    /// After a timeout the page may still be busy with the call that ran out of time (a promise that
    /// never settles, a loop that never ends; JavaScript cannot be interrupted): the stage goes, its
    /// process killed, and the next request builds a new one. Without the process identifier (private,
    /// so checked first) the page is replaced, which ends a wait but not a loop.
    private func resetStage() {
        pageLoaded?.resume()
        pageLoaded = nil
        pageReady = false
        libraryLoaded = false
        stageTheme = nil
        staged = nil
        guard let webView else { return }
        webView.navigationDelegate = nil
        let identifier = NSSelectorFromString("_webProcessIdentifier")
        if webView.responds(to: identifier), let process = webView.value(forKey: "_webProcessIdentifier") as? Int32, process > 0 {
            kill(process, SIGKILL)
        } else {
            webView.loadHTMLString("", baseURL: nil)
        }
        window?.contentView = nil
        window = nil
        self.webView = nil
    }
}

/// The first outcome of a race between a stage call and its timer; the later one is dropped.
@MainActor private final class FirstOutcome<T> {
    private var continuation: CheckedContinuation<Result<T, Error>, Never>?

    init(_ continuation: CheckedContinuation<Result<T, Error>, Never>) {
        self.continuation = continuation
    }

    func settle(_ result: Result<T, Error>) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}
