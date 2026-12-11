import AppKit
import SwiftUI
import Testing
import UncialCore
import WebKit
@testable import Uncial

/// A document window as a fresh install shows it, against a server on this Mac that counts what it is
/// asked for: opening a file with a remote image asks for nothing, one click on the window's bar asks
/// once, for that document alone, and a trusted folder needs no click. Each window is the app's own
/// document view, with settings of the test's own.
@MainActor
@Suite(.serialized) final class RemoteContentWindowTests {
    private let directory = TemporaryDirectory()
    private let suites = PreferenceSuites()
    deinit { suites.removeAll() }

    private static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!

    /// A server that has a picture under each of `paths`.
    private func server(_ paths: [String]) async throws -> LoopbackHTTPServer {
        let server = try LoopbackHTTPServer(routes: Dictionary(uniqueKeysWithValues: paths.map { ($0, .body(contentType: "image/png", Self.png)) }))
        await server.start()
        return server
    }

    /// The settings of an install that has stored nothing.
    private func freshSettings() -> AppSettings {
        AppSettings(defaults: suites.make(), applyAppearance: false)
    }

    /// A window on `file` as the app shows a document, with `settings`; its view and its model.
    private func open(_ file: URL, settings: AppSettings) async throws -> (window: NSWindow, view: NSView, model: DocumentViewModel) {
        let text = try String(contentsOf: file, encoding: .utf8)
        let hosting = NSHostingView(rootView: DocumentView(document: MarkdownDocument(text: text), fileURL: file, settings: settings))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 520), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        window.contentView = hosting
        window.layoutIfNeeded()
        window.orderFrontRegardless()
        var model: DocumentViewModel?
        await eventually(within: 5) {
            model = DocumentWindowGuard.installed(on: window)?.model
            return model != nil
        }
        return (window, hosting, try #require(model, "the window has no document"))
    }

    private func descendants(of view: NSView) -> [NSView] {
        view.subviews.flatMap { [$0] + descendants(of: $0) }
    }

    /// Waits until the window's page shows the document's heading.
    private func pageIsShown(in view: NSView) async throws {
        var page: WKWebView?
        await eventually(within: 10) {
            page = descendants(of: view).compactMap { $0 as? WKWebView }.first
            return page != nil
        }
        let webView = try #require(page, "the window has no page")
        for _ in 0..<150 {
            if (try? await webView.evaluateJavaScript("document.querySelector('h1') ? 'shown' : ''") as? String) == "shown" { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record("the page never showed its heading")
    }

    /// A click where the bar's button stands, as the window gets it from the mouse: the bar is the first
    /// thing under the title bar, its button at its right end.
    private func clickLoadButton(in view: NSView, of window: NSWindow) {
        let point = NSPoint(x: view.bounds.width - 60, y: view.safeAreaInsets.top + 16)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            if let event = NSEvent.mouseEvent(with: type, location: view.convert(point, to: nil), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseDown ? 1 : 0) {
                NSApp.sendEvent(event)
            }
        }
    }

    /// The lower left corner of the window's content, where the link under the pointer is named, as drawn.
    private func corner(of view: NSView) -> Data {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return Data() }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / view.bounds.width
        var bytes = Data()
        let rows = Int(26 * scale)
        for y in stride(from: bitmap.pixelsHigh - rows, to: bitmap.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: Int(320 * scale), by: 2) {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                bytes.append(contentsOf: [color.redComponent, color.greenComponent, color.blueComponent].map { UInt8(($0 * 255).rounded()) })
            }
        }
        return bytes
    }

    /// A fresh install opens two files that show a picture from the web: neither asks the server for
    /// anything, and each window says that it held something back. One click on Load for This Document
    /// in the first window asks for its picture once; the second window's stays unasked for, and the
    /// setting stays off.
    @Test func aFreshInstallAsksNoServerUntilTheReaderClicksForThatDocument() async throws {
        let server = try await server(["/one.png", "/two.png"])
        defer { server.stop() }
        let settings = freshSettings()
        let first = try await open(try directory.file("a/first.md", "# First\n\n![one](\(server.url("/one.png").absoluteString))\n"), settings: settings)
        defer { first.window.close() }
        let second = try await open(try directory.file("b/second.md", "# Second\n\n![two](\(server.url("/two.png").absoluteString))\n"), settings: settings)
        defer { second.window.close() }
        try await pageIsShown(in: first.view)
        try await pageIsShown(in: second.view)
        await eventually(within: 10) { first.model.blockedRemoteReferences == 1 && second.model.blockedRemoteReferences == 1 }
        #expect(first.model.blockedRemoteReferences == 1 && second.model.blockedRemoteReferences == 1)
        // Loads may start after a page says it has loaded.
        try await Task.sleep(for: .milliseconds(900))
        #expect(server.requestCount == 0, "a fresh install asked the server for \(server.requestCount) file(s) on opening")

        clickLoadButton(in: first.view, of: first.window)
        await eventually(within: 5) { first.model.loadsRemoteContentForThisDocument }
        #expect(first.model.loadsRemoteContentForThisDocument, "the click did not reach Load for This Document")
        await eventually(within: 15) { server.requests("/one.png") > 0 }
        try await Task.sleep(for: .milliseconds(900))
        #expect(server.requests("/one.png") == 1)
        #expect(server.requests("/two.png") == 0 && server.requestCount == 1)
        #expect(first.model.blockedRemoteReferences == 0 && second.model.blockedRemoteReferences == 1)
        #expect(!second.model.loadsRemoteContentForThisDocument && !second.model.remoteContent)
        #expect(!settings.loadRemoteContent && settings.trustedFolders.isEmpty)
    }

    /// A document in a trusted folder loads its picture without a click and has nothing to say; one
    /// beside the folder is held back as ever.
    @Test func aTrustedFolderLoadsWithoutAsking() async throws {
        let server = try await server(["/trusted.png", "/other.png"])
        defer { server.stop() }
        let settings = freshSettings()
        let inside = try directory.file("notes/trusted.md", "# Trusted\n\n![t](\(server.url("/trusted.png").absoluteString))\n")
        let outside = try directory.file("downloads/other.md", "# Other\n\n![o](\(server.url("/other.png").absoluteString))\n")
        settings.trustedFolders = settings.trustedFolders.adding([directory.url("notes", isDirectory: true)])
        let trusted = try await open(inside, settings: settings)
        defer { trusted.window.close() }
        let other = try await open(outside, settings: settings)
        defer { other.window.close() }
        try await pageIsShown(in: trusted.view)
        try await pageIsShown(in: other.view)
        await eventually(within: 15) { server.requests("/trusted.png") > 0 && other.model.blockedRemoteReferences == 1 }
        try await Task.sleep(for: .milliseconds(900))
        #expect(server.requests("/trusted.png") == 1 && server.requests("/other.png") == 0)
        #expect(trusted.model.remoteContent && trusted.model.blockedRemoteReferences == 0 && !trusted.model.loadsRemoteContentForThisDocument)
        #expect(!other.model.remoteContent && other.model.blockedRemoteReferences == 1)
        // Trust taken back holds from then on: the page is rendered off the web again.
        settings.trustedFolders = TrustedFolders()
        await eventually(within: 10) { trusted.model.blockedRemoteReferences == 1 }
        #expect(!trusted.model.remoteContent && trusted.model.blockedRemoteReferences == 1)
    }

    /// The pointer over a link in the page names the link's destination in the window: in the status
    /// bar when it shows, in the lower left corner over the panes when it does not, and nowhere once the
    /// pointer has left the link.
    @Test(arguments: [false, true])
    func theWindowNamesTheLinkUnderThePointer(statusBar: Bool) async throws {
        let settings = freshSettings()
        settings.showStatusBar = statusBar
        settings.defaultEditorMode = .readOnly
        let note = try directory.file("links-\(statusBar)/note.md", "# Links\n\n[your bank](https://evil.example/login)\n")
        let shown = try await open(note, settings: settings)
        defer { shown.window.close() }
        try await pageIsShown(in: shown.view)
        let page = try #require(descendants(of: shown.view).compactMap { $0 as? WKWebView }.first)
        try await Task.sleep(for: .milliseconds(300))
        let before = corner(of: shown.view)
        #expect(!before.isEmpty)
        _ = try? await page.evaluateJavaScript("document.querySelector('a').dispatchEvent(new MouseEvent('mouseover', { bubbles: true })); 0")
        await eventually(within: 5) { corner(of: shown.view) != before }
        #expect(corner(of: shown.view) != before, "nothing in the window's corner names the link")
        _ = try? await page.evaluateJavaScript("document.querySelector('a').dispatchEvent(new MouseEvent('mouseout', { bubbles: true })); 0")
        await eventually(within: 5) { corner(of: shown.view) == before }
        #expect(corner(of: shown.view) == before, "the link is still named after the pointer left it")
    }
}
