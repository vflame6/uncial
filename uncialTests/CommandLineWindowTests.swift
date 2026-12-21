import AppKit
import Testing
import UncialCore
@testable import Uncial

/// What the `uncial` command does to document windows: files of any type open as Markdown, and `--wait`
/// ends when the window closes. Requests live in the test's own folder and are announced under the
/// test's own notification name.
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

    /// The window's editor, when its mode shows one.
    private func editor(in window: NSWindow) -> ThemedTextView? { find(ThemedTextView.self, in: window.contentView) }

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
