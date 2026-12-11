import AppKit
import Testing
import UncialCore
import WebKit
@testable import Uncial

@MainActor
@Suite struct WebViewTests {
    /// A web view driven by the preview's coordinator, as `WebView` sets them up.
    private func preview() -> (WKWebView, Uncial.WebView.Coordinator) {
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let coordinator = WebView.Coordinator()
        coordinator.webView = webView
        webView.navigationDelegate = coordinator
        return (webView, coordinator)
    }

    /// What `script` answers once it answers something other than "", or "" after `seconds`.
    private func answer(of script: String, in webView: WKWebView, within seconds: Double = 6) async throws -> String {
        for _ in 0..<Int(seconds * 10) {
            try await Task.sleep(for: .milliseconds(100))
            let answer = (try? await webView.evaluateJavaScript(script) as? String) ?? ""
            if !answer.isEmpty { return answer }
        }
        return ""
    }

    private let paragraph = "document.getElementById('p') ? document.getElementById('p').innerText : ''"

    /// WebKit can lose the page's process (a crash, memory pressure, Activity Monitor): the page comes
    /// back with the latest body instead of staying blank until the theme or the mode changes.
    @Test func pageComesBackAfterItsProcessDies() async throws {
        let (webView, coordinator) = preview()
        coordinator.show(body: "<p id=\"p\">one</p>", title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        #expect(try await answer(of: paragraph, in: webView) == "one")
        let process = try #require(webView.value(forKey: "_webProcessIdentifier") as? Int32)
        #expect(kill(process, SIGKILL) == 0)
        try await Task.sleep(for: .milliseconds(500))
        coordinator.show(body: "<p id=\"p\">two</p>", title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        #expect(try await answer(of: paragraph, in: webView) == "two")
    }

    /// A raw `</article>` in the document closes the page's article early; a body swap parses like the
    /// first load did instead of adding a second copy of everything after it.
    @Test func swapsParseLikeTheFirstLoad() async throws {
        let (webView, coordinator) = preview()
        coordinator.show(body: "<p id=\"p\">one</p>\n</article>\n<p>tail</p>", title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        #expect(try await answer(of: paragraph, in: webView) == "one")
        coordinator.show(body: "<p id=\"p\">two</p>\n</article>\n<p>tail</p>", title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        #expect(try await answer(of: "document.getElementById('p').innerText == 'two' ? 'two' : ''", in: webView, within: 4) == "two")
        let tails = try await webView.evaluateJavaScript("document.body.innerText.split('tail').length - 1") as? Int
        #expect(tails == 1)
    }

    /// The user's stylesheet styles the window's page, after the theme's rules, and a change of it loads
    /// the page again with the body it has.
    @Test func pageTakesTheCustomStylesheet() async throws {
        let (webView, coordinator) = preview()
        let color = "document.getElementById('p') ? getComputedStyle(document.getElementById('p')).color + ' ' + document.getElementById('p').innerText : ''"
        coordinator.show(body: "<p id=\"p\">one</p>", title: "t", theme: .github, baseURL: nil, remoteContent: true, customCSS: "#p { color: rgb(1, 2, 3); }")
        #expect(try await answer(of: color, in: webView) == "rgb(1, 2, 3) one")
        coordinator.show(body: "<p id=\"p\">two</p>", title: "t", theme: .github, baseURL: nil, remoteContent: true, customCSS: "#p { color: rgb(4, 5, 6); }")
        #expect(try await answer(of: "(\(color)) == 'rgb(4, 5, 6) two' ? 'restyled' : ''", in: webView) == "restyled")
    }

    /// With remote content off the rule list keeps the user's stylesheet off the web like the document:
    /// a picture it names is not fetched. On, it is.
    @Test func customStylesheetLoadsFromTheWebOnlyWhenAllowed() async throws {
        let listener = try LoopbackListener()
        await listener.start()
        defer { listener.stop() }
        let css = "body { background-image: url('http://127.0.0.1:\(listener.port)/paper.png'); }"
        let (offline, blocking) = preview()
        blocking.show(body: "<p id=\"p\">offline</p>", title: "t", theme: .macOS, baseURL: nil, remoteContent: false, customCSS: css)
        #expect(try await answer(of: paragraph, in: offline) == "offline")
        try await Task.sleep(for: .milliseconds(700))
        #expect(listener.connections == 0)
        let (online, loading) = preview()
        loading.show(body: "<p id=\"p\">online</p>", title: "t", theme: .macOS, baseURL: nil, remoteContent: true, customCSS: css)
        #expect(try await answer(of: paragraph, in: online) == "online")
        for _ in 0..<40 where listener.connections == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(listener.connections > 0)
    }

    @Test func blockerCompilesOnce() async {
        let first = await RemoteContentBlocker.shared.ruleList()
        let second = await RemoteContentBlocker.shared.ruleList()
        #expect(first != nil && first === second)
    }

    /// A document cannot send the view elsewhere: a meta refresh is cancelled and nothing opens.
    @Test func documentNavigationIsCancelled() async throws {
        let (webView, coordinator) = preview()
        coordinator.show(body: "<meta http-equiv=\"refresh\" content=\"0;url=https://example.com/\"><p id=\"p\">stay</p>",
                         title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        // The page is there (its process may take seconds to start when every suite runs), and a
        // second later, long after the refresh it asks for at once, it still is.
        #expect(try await answer(of: paragraph, in: webView, within: 15) == "stay")
        try await Task.sleep(for: .seconds(1))
        #expect(webView.url?.absoluteString == "about:blank")
        #expect((try? await webView.evaluateJavaScript(paragraph) as? String) == "stay")
    }

    /// With the blocker installed the app's own page still loads, and inline (`data:`) images render.
    @Test func pageLoadsWithTheBlockerInstalled() async throws {
        let (webView, coordinator) = preview()
        let pixel = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="
        coordinator.show(body: "<p id=\"p\">hello</p><img id=\"i\" src=\"\(pixel)\">", title: "t", theme: .macOS,
                         baseURL: FileManager.default.temporaryDirectory, remoteContent: false)
        let probe = "var p = document.getElementById('p'), i = document.getElementById('i'); p && i && i.complete ? p.innerText + '|' + i.naturalWidth : ''"
        #expect(try await answer(of: probe, in: webView) == "hello|1")
        #expect(webView.url?.scheme == "file")
    }
}
