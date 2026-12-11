import AppKit
import SwiftUI
import Testing
import UncialCore
import WebKit
@testable import Uncial

/// The outline sidebar: which heading it marks, and where a click on a heading leaves the panes of
/// each mode (the editor in both looks, the rendered page).
@MainActor
@Suite final class OutlineViewTests {
    typealias Heading = MarkdownOutline.Heading

    private let suites = PreferenceSuites()
    private let directory = TemporaryDirectory()
    deinit { suites.removeAll() }

    /// A long note: front matter, forty sections under headings of every kind (`#`, underlined, in a
    /// quote, with inline styles), and after them a tail longer than a screen: a pane cannot bring a
    /// line of its last screenful to its top, so "The end" is not among the headings tested.
    private static let sample: String = {
        var lines = ["---", "title: Outline", "tags: [a, b]", "---", "", "# The note", "", "An introduction.", ""]
        for section in 1...40 {
            switch section % 4 {
            case 0: lines += ["Section \(section)", "---", ""]
            case 1: lines += ["## Section \(section)", ""]
            case 2: lines += ["### Section \(section) with `code` and **bold**", ""]
            default: lines += ["> #### Section \(section)", ""]
            }
            lines += ["Paragraph \(section) goes on long enough to wrap over two or three lines at the width of the column, so that the "
                + "lines on screen and the lines of the text differ, as they do in a real note.", "",
                      "- an item", "- another", "", "```swift", "let x = \(section)", "```", ""]
        }
        lines += (1...80).flatMap { ["Tail paragraph \($0).", ""] }
        lines += ["## The end"]
        return lines.joined(separator: "\n")
    }()

    private static let headings = MarkdownOutline.headings(in: sample)
    private static let tested = headings.filter { $0.text != "The end" }

    /// The heading whose row is marked: the last one that starts above the pane's top line or less than a
    /// line below it (the blank line before a heading at the top does not hold the mark back). Of two
    /// headings on consecutive lines the one at the top line is marked, which is the one just clicked.
    @Test(arguments: [(1.0, nil), (2.0, nil), (2.5, 0), (3.0, 0), (9.0, 0), (9.2, 1), (10.0, 1), (10.5, 2), (11.0, 2), (39.9, 3), (500.0, 3)] as [(Double, Int?)])
    func marksTheHeadingTheReaderIsIn(topLine: Double, expected: Int?) {
        let headings = [Heading(level: 1, text: "A", line: 3), Heading(level: 2, text: "B", line: 10),
                        Heading(level: 2, text: "C", line: 11), Heading(level: 1, text: "D", line: 40)]
        #expect(OutlineSelection.current(in: headings, topLine: topLine) == expected)
        #expect(OutlineSelection.current(in: [], topLine: topLine) == nil)
    }

    // MARK: Where a pane lands

    /// Raw Editor, Split View's source and Live Preview: the editor sent to a heading's line, as
    /// `MarkdownTextView` applies a revealed target, shows the heading at its top, within a line (in
    /// Live Preview a heading's hidden `#` belongs to the line before it, which then stays in view).
    @Test(arguments: [EditorPresentation.source, .inline])
    func theEditorLandsOnEveryHeading(presentation: EditorPresentation) async throws {
        let window = EditorWindow(Self.sample, presentation: presentation)
        defer { window.close() }
        let sync = ScrollSyncController()
        #expect(Self.tested.count == 41)
        for heading in Self.tested {
            sync.reveal(line: Double(heading.line))
            let target = try #require(sync.editorTarget)
            window.textView.scroll(toLine: target.line - 1)
            let top = window.textView.visibleTopLine() + 1
            #expect(abs(top - Double(heading.line)) <= 1, "“\(heading.text)” on line \(heading.line): the editor's top line is \(top)")
            // The heading's own text, by its line's last character: the first may be a hidden marker.
            let line = window.textView.lineIndex.range(ofLine: heading.line - 1)
            let shown = window.visibleTop(ofCharacterAt: NSMaxRange(line) - 1)
            #expect(shown >= 0 && shown < 60, "“\(heading.text)” is \(shown) points below the pane's top")
            await Task.yield()
        }
    }

    /// The preview as the app builds it (`WebView`): page script off, the scroll observer and its
    /// message handler, 500 × 400 points in a window on screen (which the tests' host keeps out of
    /// sight): WebKit slows the timers of a page in a window that is not, more and more, and the
    /// observer reports through one.
    private func preview() -> (NSWindow, WKWebView, Uncial.WebView.Coordinator) {
        let coordinator = Uncial.WebView.Coordinator()
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.userContentController.addUserScript(WKUserScript(source: PreviewScripts.observer, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        configuration.userContentController.add(Uncial.WebView.ScriptMessageProxy(target: coordinator), name: PreviewScripts.messageHandlerName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 500, height: 400), configuration: configuration)
        webView.navigationDelegate = coordinator
        coordinator.webView = webView
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.orderFrontRegardless()
        return (window, webView, coordinator)
    }

    /// Where the heading that starts on `line` is, from the top of the page's visible part, in CSS
    /// pixels; nil while the page has no such heading.
    private func top(ofHeadingOnLine line: Int, in webView: WKWebView) async -> Double? {
        let script = """
        (function (line) {
          var headings = document.querySelectorAll('h1, h2, h3, h4, h5, h6');
          for (var i = 0; i < headings.length; i++) {
            if ((headings[i].getAttribute('data-sourcepos') || '').indexOf(line + ':') === 0) { return headings[i].getBoundingClientRect().top; }
          }
          return null;
        })(\(line))
        """
        return try? await webView.evaluateJavaScript(script) as? Double
    }

    /// Waits for the page to show the heading on `line` within a line of its top; false when it does not.
    private func pageLands(onHeadingOnLine line: Int, in webView: WKWebView) async -> Bool {
        for _ in 0..<150 {
            if let top = await top(ofHeadingOnLine: line, in: webView), abs(top) <= 22.5 { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Read Only and Split View's page: the page sent to a heading's line with sync off has the
    /// heading's block at its top, and the line it then reports, which the mark follows when the reader
    /// scrolls, is the heading's.
    @Test func thePageLandsOnEveryHeading() async throws {
        let (window, webView, coordinator) = preview()
        defer { window.close() }
        var reported: [Double] = []
        coordinator.onScroll = { reported.append($0) }
        let body = MarkdownRenderer().renderBody(Self.sample, sourcePositions: true)
        coordinator.show(body: body, title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        for _ in 0..<100 where await top(ofHeadingOnLine: 6, in: webView) == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        let sync = ScrollSyncController()
        #expect(sync.isEnabled == false)
        for heading in Self.tested {
            sync.reveal(line: Double(heading.line))
            coordinator.apply(sync.previewTarget)
            let top = try #require(await top(ofHeadingOnLine: heading.line, in: webView), "no heading on line \(heading.line) of the page")
            #expect(abs(top) <= 22.5, "“\(heading.text)” on line \(heading.line) is \(top) pixels from the page's top")
        }
        // The page reports where it is with sync off too: one heading of each kind.
        for heading in Self.tested.suffix(4) {
            reported = []
            sync.reveal(line: Double(heading.line))
            coordinator.apply(sync.previewTarget)
            // The page's report comes from WebKit's own process: slow when every suite runs at once.
            await eventually(within: 10) { reported.last.map { abs($0 - Double(heading.line)) <= 1 } == true }
            #expect(reported.last.map { abs($0 - Double(heading.line)) <= 1 } == true, "the page reports \(reported) for line \(heading.line)")
        }
    }

    // MARK: The column in a document window

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    /// Whether the row of the heading at `index` carries the mark: its background, right of its text,
    /// is another color than that of the rows above and below it, which are alike.
    private func isMarked(_ index: Int, in view: NSView) -> Bool {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return false }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        func color(ofRow row: Int) -> [Int]? {
            let y = view.safeAreaInsets.top + OutlineView.padding + OutlineView.rowHeight * (CGFloat(row) + 0.5)
            guard let color = bitmap.colorAt(x: Int((OutlineView.width - 20) * scale), y: Int(y * scale))?.usingColorSpace(.deviceRGB) else { return nil }
            return [color.redComponent, color.greenComponent, color.blueComponent].map { Int(($0 * 255).rounded()) }
        }
        guard let row = color(ofRow: index), let above = color(ofRow: index - 1), let below = color(ofRow: index + 1) else { return false }
        return above == below && row != above
    }

    /// A click on the row of the heading at `index`, as the window gets it from the mouse.
    private func click(row index: Int, in view: NSView, of window: NSWindow) {
        let point = NSPoint(x: OutlineView.width / 2, y: view.safeAreaInsets.top + OutlineView.padding + OutlineView.rowHeight * (CGFloat(index) + 0.5))
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                NSApp.sendEvent(event)
            }
        }
    }

    /// The column beside the panes of a document window, in each of the four modes: the mark follows the
    /// pane the reader scrolls, with sync off too, and a click on a row sends every pane showing to the
    /// row's heading, within a line, and marks it at once. The window is on screen for it: SwiftUI takes
    /// no click in one that is not.
    @Test(arguments: EditorMode.allCases)
    func theColumnFollowsAndDrivesThePanes(mode: EditorMode) async throws {
        let settings = AppSettings(defaults: suites.make(), applyAppearance: false)
        settings.defaultEditorMode = mode
        settings.showOutline = true
        let file = try directory.file("\(mode.rawValue)/note.md", Self.sample)
        let hosting = NSHostingView(rootView: DocumentView(document: MarkdownDocument(text: Self.sample), fileURL: file, settings: settings))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1100, height: 600), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.layoutIfNeeded()
        window.orderFrontRegardless()
        defer { window.close() }

        var editor: ThemedTextView?
        var page: WKWebView?
        await eventually {
            editor = descendants(of: hosting).compactMap { $0 as? ThemedTextView }.first
            page = descendants(of: hosting).compactMap { $0 as? WKWebView }.first
            return (editor != nil) == mode.showsEditor && (page != nil) == mode.showsPreview
        }
        #expect((editor != nil) == mode.showsEditor && (page != nil) == mode.showsPreview)
        if let page {
            for _ in 0..<100 where await top(ofHeadingOnLine: 6, in: page) == nil {
                try await Task.sleep(for: .milliseconds(50))
            }
        }

        // The reader scrolls a pane to "Section 12": its row gets the mark.
        let scrolled = Self.headings[12]
        if let editor, let scrollView = editor.enclosingScrollView, let layoutManager = editor.layoutManager {
            let line = editor.lineIndex.range(ofLine: scrolled.line - 1)
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: NSMaxRange(line) - 1), effectiveRange: nil)
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: fragment.minY + editor.textContainerOrigin.y))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        } else if let page {
            let top = try #require(await top(ofHeadingOnLine: scrolled.line, in: page))
            _ = try await page.evaluateJavaScript("window.scrollTo(0, window.scrollY + \(top)); 0")
        }
        await eventually { isMarked(12, in: hosting) }
        #expect(isMarked(12, in: hosting), "the row of “\(scrolled.text)” is not marked after a pane scrolled to it")

        // A click on the row of "Section 20".
        let clicked = Self.headings[20]
        click(row: 20, in: hosting, of: window)
        if let editor {
            await eventually { abs(editor.visibleTopLine() + 1 - Double(clicked.line)) <= 1 }
            #expect(abs(editor.visibleTopLine() + 1 - Double(clicked.line)) <= 1, "the editor's top line is \(editor.visibleTopLine() + 1), not \(clicked.line)")
        }
        if let page {
            #expect(await pageLands(onHeadingOnLine: clicked.line, in: page), "the page is not at “\(clicked.text)”")
        }
        await eventually { isMarked(20, in: hosting) }
        #expect(isMarked(20, in: hosting) && !isMarked(12, in: hosting), "the row of “\(clicked.text)” is not the one marked after the click")
    }
}
