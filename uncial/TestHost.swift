import AppKit
import ObjectiveC

/// The app as the host of its unit tests: `xcodebuild test` launches it with the test bundle in its
/// environment, and the tests open real windows in it. There it is headless, as far as an app can be:
///
/// - it has no menu bar and, after the moment a launch takes, no Dock icon (an accessory application),
///   and it never stays the active application, so a test run takes no key stroke from whatever the
///   user has in front;
/// - its windows are on screen for AppKit alone: fully transparent and deaf to the mouse. `isVisible`,
///   sheets, first responders, events a test sends, `cacheDisplay` and `takeSnapshot` work as in a
///   window one can see.
///
/// `TEST_RUNNER_UNCIAL_TESTS_VISIBLE=1` in `xcodebuild`'s environment (the prefix hands a variable to the
/// test host) shows the windows again, to watch a test.
enum TestHost {
    /// Whether this process hosts the unit tests.
    static let isRunning = AppDelegate.isTestHost(ProcessInfo.processInfo.environment)
    /// Whether the hosted tests stay out of sight.
    static let isHeadless = isRunning && ProcessInfo.processInfo.environment["UNCIAL_TESTS_VISIBLE"] != "1"

    /// The first thing the process does, before SwiftUI starts the app and the first window is made:
    /// every window to come is hidden, and the application is an accessory from its first moment, which
    /// takes the launching app's icon out of the Dock again as soon as can be.
    static func prepare() {
        guard isHeadless else { return }
        hideWindows()
        NSApplication.shared.setActivationPolicy(.accessory)
    }

    /// From `applicationWillFinishLaunching`. An accessory application shows windows, sheets and panels
    /// like any other, hides and minimizes, and has neither Dock icon nor menu bar. Until `prepare()`
    /// has run the Dock shows the icon of a launching app: LaunchServices takes an application's kind
    /// from the Info.plist on disk before the process runs (setting `LSUIElement` in the bundle's
    /// dictionary from inside changed nothing, probed 2026-12-11), and `xcodebuild` launches the host
    /// in the background as it is. Should anything make it the active application all the same, it
    /// hands that back to the application that was.
    static func settle() {
        guard isHeadless else { return }
        NSApp.setActivationPolicy(.accessory)
        let workspace = NSWorkspace.shared
        let own = ProcessInfo.processInfo.processIdentifier
        lastActive = workspace.frontmostApplication.flatMap { $0.processIdentifier == own ? nil : $0 }
        observers.append(workspace.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { notification in
            let application = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let application else { return }
                if application.processIdentifier == own {
                    lastActive?.activate()
                } else {
                    lastActive = application
                }
            }
        })
        // A window something made visible again (an animation that ends at full opacity) goes back.
        observers.append(NotificationCenter.default.addObserver(forName: NSWindow.didUpdateNotification, object: nil, queue: nil) { notification in
            guard Thread.isMainThread, let window = notification.object as? NSWindow else { return }
            MainActor.assumeIsolated { hide(window) }
        })
    }

    /// The application to give the keyboard back to, should the host ever take it.
    private static var lastActive: NSRunningApplication?
    private static var observers: [NSObjectProtocol] = []

    /// Out of sight and out of the mouse's way.
    private static func hide(_ window: NSWindow) {
        if window.alphaValue != 0 { window.alphaValue = 0 }
        if !window.ignoresMouseEvents { window.ignoresMouseEvents = true }
    }

    /// Every window is hidden from the moment it exists: one hidden only once it is on screen would
    /// show for a frame. Both of `NSWindow`'s designated initializers are replaced by ones that call the
    /// original and hide the window it returns. (An initializer takes the object it is sent to and
    /// returns one the caller owns; called through a plain function pointer, Swift keeps its own count
    /// of both, and the two come out even.)
    private static func hideWindows() {
        typealias Initializer = @convention(c) (NSWindow, Selector, NSRect, UInt, UInt, ObjCBool) -> NSWindow?
        typealias ScreenInitializer = @convention(c) (NSWindow, Selector, NSRect, UInt, UInt, ObjCBool, NSScreen?) -> NSWindow?
        let selector = #selector(NSWindow.init(contentRect:styleMask:backing:defer:))
        if let method = class_getInstanceMethod(NSWindow.self, selector) {
            let original = unsafeBitCast(method_getImplementation(method), to: Initializer.self)
            let replacement: @convention(block) (NSWindow, NSRect, UInt, UInt, ObjCBool) -> NSWindow? = { window, rect, style, backing, deferred in
                let made = original(window, selector, rect, style, backing, deferred)
                if let made, Thread.isMainThread { MainActor.assumeIsolated { hide(made) } }
                return made
            }
            method_setImplementation(method, imp_implementationWithBlock(replacement))
        }
        let screenSelector = #selector(NSWindow.init(contentRect:styleMask:backing:defer:screen:))
        if let method = class_getInstanceMethod(NSWindow.self, screenSelector) {
            let original = unsafeBitCast(method_getImplementation(method), to: ScreenInitializer.self)
            let replacement: @convention(block) (NSWindow, NSRect, UInt, UInt, ObjCBool, NSScreen?) -> NSWindow? = { window, rect, style, backing, deferred, screen in
                let made = original(window, screenSelector, rect, style, backing, deferred, screen)
                if let made, Thread.isMainThread { MainActor.assumeIsolated { hide(made) } }
                return made
            }
            method_setImplementation(method, imp_implementationWithBlock(replacement))
        }
    }
}
