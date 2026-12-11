import AppKit

/// SwiftUI's document scene greets a launch without a document with its Open panel: a launch in the
/// background too, which is how the system starts the app to run one of its Shortcuts actions
/// (`ShortcutsActions.swift`; an app's actions run inside the app). Nobody asked for that panel, so an
/// action that needs no window closes it, as Cancel would: only while the app has never been in front
/// since it launched and shows no document, which is a launch nobody is looking at. Probed 2026-12-11 in
/// the unit tests' host, itself launched in the background: `NSApp.isActive` is false there and the
/// launch panel is up.
enum LaunchOpenPanel {
    /// Whether the app has been frontmost since it launched: then its windows are the user's business.
    private(set) static var appWasActive = false
    private static var observer: NSObjectProtocol?

    /// Notes, from launch on, the app coming to the front.
    static func watch() {
        guard observer == nil else { return }
        appWasActive = NSApp.isActive
        observer = NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { appWasActive = true }
        }
    }

    /// The checks still to come after `keepClosedAfterBackgroundLaunch()`; tests wait for them.
    private(set) static var pending: Task<Void, Never>?

    /// For an action that needs no window: closes the Open panel of a launch nobody saw, now and over
    /// the next two seconds, since the panel of a launch still under way may not be up yet. It stops
    /// once the app comes to the front.
    static func keepClosedAfterBackgroundLaunch() {
        dismissAfterBackgroundLaunch()
        guard !appWasActive, pending == nil else { return }
        pending = Task { @MainActor in
            for _ in 0..<8 where !appWasActive {
                try? await Task.sleep(for: .milliseconds(250))
                dismissAfterBackgroundLaunch()
            }
            pending = nil
        }
    }

    /// Cancels the Open panels of a launch nobody saw (`wasActive` false, no document window showing);
    /// true when one went. Sheets are a window's own and stay.
    @discardableResult
    static func dismissAfterBackgroundLaunch(wasActive: Bool = appWasActive, showsDocument: Bool? = nil) -> Bool {
        let showsDocument = showsDocument ?? NSApp.windows.contains { $0.isVisible && $0.windowController?.document != nil }
        guard !wasActive, !showsDocument else { return false }
        let panels = NSApp.windows.compactMap { $0 as? NSOpenPanel }.filter { $0.isVisible && $0.sheetParent == nil }
        panels.forEach { $0.cancel(nil) }
        return !panels.isEmpty
    }
}
