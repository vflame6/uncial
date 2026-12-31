import AppKit
import UncialCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let openPanels = OpenPanelPlacement()
    private let fileMenu = FileMenuRepair()
    /// Files the system handed over before the app finished launching (see `application(_:open:)`).
    private var filesToOpen: [URL] = []
    private var hasFinishedLaunching = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        TestHost.settle()
        openPanels.start()
        LaunchOpenPanel.watch()
        AppSettings.shared.applyAppearance()
        // The unit tests run inside this app, under its bundle id: publishing from there would hand the
        // user's Quick Look extension the test build's settings and test diagrams.
        guard !Self.isTestHost(ProcessInfo.processInfo.environment) else { return }
        // Diagrams mermaid.js draws here are shared with Quick Look, which cannot run WebKit.
        DiagramWebRenderer.shared.store = DiagramStore.shared
        AppSettings.shared.publishShared()
        // Scratch files of untitled documents that a crash left behind, a day and more ago.
        Task.detached(priority: .utility) { UntitledDocuments.shared.removeAbandoned() }
        // Windows that open in Live Preview have their tables, diagrams and formulas drawn on the
        // stage: it starts with the app, not with the first of them.
        if AppSettings.shared.defaultEditorMode == .livePreview {
            DiagramWebRenderer.shared.warmUp(theme: AppSettings.shared.theme)
        }
    }

    /// `xcodebuild test` launches the app to host the unit tests, with the test bundle in its environment.
    nonisolated static func isTestHost(_ environment: [String: String]) -> Bool {
        environment["XCTestBundlePath"] != nil || environment["XCTestSessionIdentifier"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // The menu bar is complete here, AppKit's Open Recent included.
        fileMenu.start()
        hasFinishedLaunching = true
        let files = filesToOpen
        filesToOpen = []
        DocumentOpener.open(files)
        // The `uncial` command says when it has written requests (`--wait`, `--mode`, `--line`).
        DocumentWindowGuard.requests?.listen { DocumentWindowGuard.deliverRequests() }
        if !AppSettings.shared.hasCompletedFirstRun {
            WelcomeWindowController.shared.present()
        }
    }

    /// The files the system hands the app that are no documents of its types: `open -a Uncial` or the
    /// `uncial` command with a file of another kind, such as the `COMMIT_EDITMSG` git gives its editor.
    /// (A Markdown file goes to the document controller and never comes here; probed 2026-12-11.) Left
    /// to SwiftUI, each ended in "Uncial cannot open files in the “data” format"; `DocumentOpener` opens
    /// them as Markdown text. The file a launch comes with arrives before the launch has finished: it
    /// waits until then, when SwiftUI's document controller is certainly the shared one (asked for
    /// earlier, the shared controller is AppKit's own, and SwiftUI's then fails at launch).
    func application(_ application: NSApplication, open urls: [URL]) {
        guard hasFinishedLaunching else {
            filesToOpen += urls
            return
        }
        DocumentOpener.open(urls)
    }

    /// Manually saved documents with unsaved edits get the Save / Cancel / Don't Save sheet, one window
    /// at a time; NSDocument knows nothing about those edits (see `DocumentWindowGuard`). Automatic
    /// saves run first, so one that fails (or meets a change on disk) is asked about too.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        DocumentWindowGuard.flushAutomaticSaves()
        let pending = DocumentWindowGuard.needingReview
        guard !pending.isEmpty else { return .terminateNow }
        Task { @MainActor in
            sender.reply(toApplicationShouldTerminate: await DocumentWindowGuard.review(pending))
        }
        return .terminateLater
    }
}
