import AppKit
import notify
import Testing
import UncialCore
import WebKit
@testable import Uncial

/// What the `uncial` command does to document windows: files of any type open as Markdown, a request
/// sets a window's mode and line, and `--wait` ends when the window closes. Requests live in the test's
/// own folder and are announced under the test's own notification name.
///
/// Opens real windows in the test host, like `DocumentWindowGuardTests`, and is nested in that suite to
/// run in turn with its tests: suites run side by side, and two that open document windows get into
/// each other's way (one's windows land in the place the other's test keeps, or join its window as tabs).
extension DocumentWindowGuardTests {
@MainActor
@Suite struct CommandLineWindowTests {
    private let directory = TemporaryDirectory()
    private var requests: URL { directory.url("requests", isDirectory: true) }
    private let notification = "com.maksimradaev.uncial.tests.\(UUID().uuidString)"

    /// Runs `body` with the app reading requests from the test's folder and listening for the test's
    /// notification, as the app does for the command's.
    private func withRequests(_ body: () async throws -> Void) async rethrows {
        let kept = DocumentWindowGuard.requests
        let store = CommandLineRequests(directory: requests)
        store.listen(for: notification) { DocumentWindowGuard.deliverRequests() }
        DocumentWindowGuard.requests = store
        defer { DocumentWindowGuard.requests = kept }
        try await body()
    }

    /// Writes a request and says so, as the command does once it has handed the file to `open`.
    private func request(_ text: String) throws {
        try directory.file("requests/\(UUID().uuidString).request", text)
        notify_post(notification)
    }

    private func pendingRequests() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: requests.path)) ?? []).filter { $0.hasSuffix(".request") }
    }

    /// Waits for the window of `file`, with its guard.
    private func window(of file: URL) async throws -> (NSWindow, DocumentWindowGuard) {
        var found: (NSWindow, DocumentWindowGuard)?
        await eventually {
            guard let window = NSDocumentController.shared.document(for: file)?.windowControllers.first?.window,
                  let guardian = DocumentWindowGuard.installed(on: window), guardian.model != nil else { return false }
            found = (window, guardian)
            return true
        }
        return try #require(found, "the document did not open")
    }

    /// Opens a Markdown file as Finder and `open` do: the system hands those to the document controller.
    private func open(_ file: URL) async throws -> (NSWindow, DocumentWindowGuard) {
        RecentDocuments.suppress()
        _ = try await NSDocumentController.shared.openDocument(withContentsOf: file, display: true)
        return try await window(of: file)
    }

    /// Hands the app's delegate a file of another type, as the system does with one it is told to open in Uncial.
    private func handOver(_ file: URL) async throws -> (NSWindow, DocumentWindowGuard) {
        RecentDocuments.suppress()
        NSApp.delegate?.application?(NSApp, open: [file])
        return try await window(of: file)
    }

    private func close(_ window: NSWindow) async {
        window.performClose(nil)
        await eventually { !window.isVisible }
    }

    private func find<View: NSView>(_ type: View.Type, in view: NSView?) -> View? {
        guard let view, !view.isHidden else { return nil }
        if let found = view as? View { return found }
        for subview in view.subviews {
            if let found = find(type, in: subview) { return found }
        }
        return nil
    }

    /// The window's editor and page, as far as its mode shows them.
    private func editor(in window: NSWindow) -> ThemedTextView? { find(ThemedTextView.self, in: window.contentView) }
    private func page(in window: NSWindow) -> WKWebView? { find(WKWebView.self, in: window.contentView) }

    private func button(titled title: String, in view: NSView?) -> NSButton? {
        guard let view else { return nil }
        if let button = view as? NSButton, button.title == title { return button }
        for subview in view.subviews {
            if let found = button(titled: title, in: subview) { return found }
        }
        return nil
    }

    /// The `uncial` command of this build, started with `arguments`. It hands its files to nothing
    /// (`/usr/bin/true` for `open`): the test opens them, or has them open already.
    private func command(_ arguments: [String]) throws -> Process {
        let command = Process()
        command.executableURL = Bundle.main.url(forResource: "uncial", withExtension: nil)
        command.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["UNCIAL_OPEN"] = "/usr/bin/true"
        environment["UNCIAL_TEMP"] = directory.url.path
        environment["UNCIAL_NOTIFICATION"] = notification
        command.environment = environment
        command.standardInput = FileHandle.nullDevice
        command.standardOutput = FileHandle.nullDevice
        command.standardError = FileHandle.nullDevice
        try command.run()
        return command
    }

    /// 2 × `count` lines: "Line N" on line 2N − 1.
    private static func lines(_ count: Int) -> String {
        (1...count).map { "Line \($0)\n\n" }.joined()
    }

    /// What git hands its editor has no extension, and SwiftUI's document controller refuses a type it
    /// does not know ("Uncial cannot open files in the “data” format"): a file the app's delegate is
    /// handed opens as Markdown text whatever its type.
    @Test(arguments: ["COMMIT_EDITMSG", "notes.txt"])
    func opensAFileOfAnotherTypeAsMarkdown(_ name: String) async throws {
        let file = try directory.file(name, "Subject\n\n# A comment\n")
        let (window, guardian) = try await handOver(file)
        #expect(window.title == name)
        #expect(guardian.model?.text == "Subject\n\n# A comment\n")
        #expect(guardian.model?.fileURL?.lastPathComponent == name)
        await close(window)
        await eventually { NSDocumentController.shared.document(for: file) == nil }
        #expect(NSDocumentController.shared.document(for: file) == nil)
    }

    /// A workspace that opens nothing and says what it was asked to open.
    private final class Workspace: LinkWorkspace {
        var opened: [URL] = []
        func open(_ url: URL) -> Bool {
            opened.append(url)
            return true
        }
        func activateFileViewerSelecting(_ fileURLs: [URL]) {}
        func urlForApplication(toOpen url: URL) -> URL? { nil }
    }

    /// The Markdown flavors Uncial takes by their names (`.qmd`, `.rmd`, `.mdx`) open in Uncial from a
    /// link, also where the system gives the extension's type to another app's declaration, or still
    /// goes by an older copy of Uncial that did not declare it: the controller would refuse the file,
    /// and the link went to whatever app the system had for it.
    @Test(arguments: ["chapter.qmd", "analysis.Rmd", "page.mdx"])
    func aLinkToAMarkdownFlavorOpensInUncial(_ name: String) async throws {
        let file = try directory.file(name, "# Flavor\n")
        let action = LinkOpener.action(for: file, from: nil, attachments: .direct)
        guard case .openDocument(let target) = action else {
            Issue.record("a link to \(name) is \(action)")
            return
        }
        RecentDocuments.suppress()
        let workspace = Workspace()
        LinkOpener.perform(action, in: nil, workspace: workspace) { _, _, _ in }
        let (window, guardian) = try await window(of: target)
        #expect(guardian.model?.text == "# Flavor\n" && workspace.opened.isEmpty)
        await close(window)
    }

    /// Markdown files stay the document controller's, and so does a file that is not there: the
    /// controller says what is wrong with it.
    @Test func leavesTheControllerItsFiles() throws {
        let controller = NSDocumentController.shared
        for name in ["note.md", "old.markdown"] {
            #expect(!DocumentOpener.needsMarkdownType(try directory.file(name), in: controller), "\(name)")
        }
        #expect(DocumentOpener.needsMarkdownType(try directory.file("COMMIT_EDITMSG"), in: controller))
        #expect(!DocumentOpener.needsMarkdownType(directory.url("missing"), in: controller))
    }

    /// `uncial --mode raw --line 399 notes.md`: the window that opens takes the request, shows the
    /// editor alone, the caret at the line's start and the line at the top.
    @Test func aRequestSetsTheModeAndLineOfTheWindowThatOpens() async throws {
        try await withRequests {
            let text = Self.lines(300)
            let file = try directory.file("notes.md", text)
            try request("version=1\nmode=raw\nline=399\nfile=\(file.path)\n")
            let (window, _) = try await open(file)
            await eventually { pendingRequests().isEmpty && editor(in: window)?.selectedRange().location ?? 0 > 0 }
            #expect(pendingRequests().isEmpty)
            let source = try #require(editor(in: window))
            #expect(source.presentation == .source && page(in: window) == nil)
            #expect(source.selectedRange() == NSRange(location: LineIndex(text: text).start(ofLine: 398), length: 0))
            await eventually { abs(source.visibleTopLine() - 398) <= 1 }
            #expect(abs(source.visibleTopLine() - 398) <= 1, "the editor shows line \(source.visibleTopLine() + 1)")
            await close(window)

            // The rendered page of a window that opens has nothing to scroll in until its first render lands.
            let other = try directory.file("other.md", text)
            try request("version=1\nmode=read\nline=199\nfile=\(other.path)\n")
            let (reading, _) = try await open(other)
            await eventually { page(in: reading) != nil && editor(in: reading) == nil }
            let rendered = try #require(page(in: reading))
            #expect(await scrollOffset(of: rendered, above: 1000) > 1000)
            await close(reading)
        }
    }

    /// How far down `page` is, once it is further than `least` (4 s at most).
    private func scrollOffset(of page: WKWebView, above least: Double) async -> Double {
        var offset = 0.0
        for _ in 0..<80 where offset <= least {
            try? await Task.sleep(for: .milliseconds(50))
            offset = (try? await page.evaluateJavaScript("window.scrollY")) as? Double ?? 0
        }
        return offset
    }

    /// A document that is open already brings no new window, and the system hands a Markdown file to
    /// the document controller without a word to the app: the command's notification is what gets the
    /// request to the window. Here the command itself runs, for the rendered page and then for Live Preview.
    @Test func theCommandReachesADocumentThatIsOpen() async throws {
        try await withRequests {
            let text = Self.lines(300)
            let file = try directory.file("notes.md", text)
            let (window, _) = try await open(file)
            let reading = try command(["--mode", "read", "--line", "199", file.path])
            await eventually(within: 10) { !reading.isRunning && page(in: window) != nil && editor(in: window) == nil }
            #expect(reading.terminationStatus == 0 && pendingRequests().isEmpty)
            let rendered = try #require(page(in: window))
            #expect(editor(in: window) == nil)
            #expect(await scrollOffset(of: rendered, above: 1000) > 1000)

            let editing = try command(["--mode=live", "--line=101", file.path])
            await eventually(within: 10) { !editing.isRunning && editor(in: window)?.presentation == .inline }
            let inline = try #require(editor(in: window))
            let start = LineIndex(text: text).start(ofLine: 100)
            await eventually { inline.selectedRange().location == start }
            #expect(inline.presentation == .inline && inline.selectedRange() == NSRange(location: start, length: 0))
            #expect(NSDocumentController.shared.documents.filter { $0.fileURL?.lastPathComponent == "notes.md" }.count == 1)
            await close(window)
        }
    }

    /// `uncial --wait` is for editing: a window whose mode has no editor gets the Raw Editor, unless
    /// the command names a mode; one that has an editor keeps its mode.
    @Test func aWaitingCommandGetsAnEditor() async throws {
        try await withRequests {
            let file = try directory.file("notes.md", "# Notes\n")
            try request("version=1\nmode=read\nfile=\(file.path)\n")
            let (window, _) = try await open(file)
            await eventually { page(in: window) != nil && editor(in: window) == nil }
            #expect(editor(in: window) == nil)
            // No FIFO behind these: the command is gone already, which changes nothing for the window.
            try request("version=1\nwait=\(requests.path)/gone.fifo\nfile=\(file.path)\n")
            await eventually { editor(in: window) != nil && page(in: window) == nil }
            #expect(editor(in: window)?.presentation == .source && page(in: window) == nil)
            try request("version=1\nmode=live\nwait=\(requests.path)/gone.fifo\nfile=\(file.path)\n")
            await eventually { editor(in: window)?.presentation == .inline }
            #expect(editor(in: window)?.presentation == .inline)
            try request("version=1\nwait=\(requests.path)/gone.fifo\nfile=\(file.path)\n")
            await eventually { pendingRequests().isEmpty }
            try await Task.sleep(for: .milliseconds(300))
            #expect(editor(in: window)?.presentation == .inline, "Live Preview has an editor: it stays")
            await close(window)
        }
    }

    /// `git commit` with `uncial --wait` as its editor: the command hands the message file over and
    /// returns only when its window has closed, here after Save on the sheet that asks about the edits,
    /// with the edits in the file.
    @Test func theCommandWaitsForItsWindowToClose() async throws {
        try await withRequests {
            let file = try directory.file("repository/COMMIT_EDITMSG", "\n# Please enter the commit message.\n")
            let waiting = try command(["--wait", file.path])
            defer { if waiting.isRunning { waiting.terminate() } }
            await eventually { !pendingRequests().isEmpty }
            let (window, guardian) = try await handOver(file)
            await eventually { pendingRequests().isEmpty && editor(in: window) != nil }
            #expect(pendingRequests().isEmpty && editor(in: window) != nil)
            let model = try #require(guardian.model)
            model.autosaves = false
            model.updateText("Fix the thing\n")
            try await Task.sleep(for: .milliseconds(500))
            #expect(waiting.isRunning, "the window is open: git waits")

            window.performClose(nil)
            await eventually { window.attachedSheet != nil }
            #expect(waiting.isRunning, "the sheet asks: git still waits")
            let save = try #require(button(titled: "Save", in: window.attachedSheet?.contentView))
            save.performClick(nil)
            await eventually(within: 10) { !waiting.isRunning }
            #expect(!waiting.isRunning && waiting.terminationStatus == 0)
            #expect(!window.isVisible)
            #expect(try String(contentsOf: file, encoding: .utf8) == "Fix the thing\n")
        }
    }
}
}
