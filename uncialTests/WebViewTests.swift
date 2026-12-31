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

    /// Whether wide tables take the window's width reaches a window's page as a class of its root:
    /// there from the load, kept by a body swap, and changed in place when the switch is.
    @Test func thePageLearnsOfWideTablesInPlace() async throws {
        let (webView, coordinator) = preview()
        let state = "document.getElementById('p') ? document.documentElement.classList.contains('wide-tables') + ' ' + document.getElementById('p').innerText : ''"
        coordinator.setWideTables(true)
        coordinator.show(body: "<p id=\"p\">one</p>", title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        #expect(try await answer(of: state, in: webView) == "true one")
        coordinator.show(body: "<p id=\"p\">two</p>", title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        #expect(try await answer(of: "(\(state)) == 'true two' ? 'kept' : ''", in: webView) == "kept")
        coordinator.setWideTables(false)
        #expect(try await answer(of: "(\(state)) == 'false two' ? 'off' : ''", in: webView) == "off")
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

    private static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!

    /// A page with a remote image, shown as a fresh install shows it, asks no server for the image;
    /// the reader's click (Load for This Document: the page rendered for the web, the view let onto it)
    /// asks once.
    @Test func aRemoteImageIsAskedForOnlyOnceTheReaderAllowsIt() async throws {
        let server = try LoopbackHTTPServer(routes: ["/pic.png": .body(contentType: "image/png", Self.png)])
        await server.start()
        defer { server.stop() }
        let markdown = "<p id=\"p\">text</p>\n\n![pic](\(server.url("/pic.png").absoluteString))\n"
        let renderer = MarkdownRenderer()
        let (webView, coordinator) = preview()
        let held = renderer.render(markdown, remoteContent: false)
        #expect(held.blockedRemoteReferences == 1)
        coordinator.show(body: held.html, title: "t", theme: .macOS, baseURL: nil, remoteContent: false)
        #expect(try await answer(of: paragraph, in: webView) == "text")
        try await Task.sleep(for: .milliseconds(700))
        #expect(server.requestCount == 0)
        // The click.
        let loaded = renderer.render(markdown, remoteContent: true)
        #expect(loaded.blockedRemoteReferences == 0)
        coordinator.show(body: loaded.html, title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        for _ in 0..<80 where server.requests("/pic.png") == 0 {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(500))
        #expect(server.requests("/pic.png") == 1 && server.requestCount == 1)
    }

    /// The rule list alone keeps a page off the web, whatever its HTML says: the same image, not
    /// disarmed by the renderer, is still not asked for while remote content is off.
    @Test func theRuleListHoldsWithoutTheRenderersPass() async throws {
        let server = try LoopbackHTTPServer(routes: ["/pic.png": .body(contentType: "image/png", Self.png)])
        await server.start()
        defer { server.stop() }
        let (webView, coordinator) = preview()
        coordinator.show(body: "<p id=\"p\">text</p><img src=\"\(server.url("/pic.png").absoluteString)\">", title: "t", theme: .macOS, baseURL: nil, remoteContent: false)
        #expect(try await answer(of: paragraph, in: webView) == "text")
        try await Task.sleep(for: .milliseconds(700))
        #expect(server.requestCount == 0)
    }

    /// The page says which link the pointer is over, and the window shows where it leads: the
    /// destination itself, whatever the link's text says; a file by its path, a place in the page by
    /// its name, nothing once the pointer is off the link.
    @Test func thePageReportsTheLinkUnderThePointer() async throws {
        let coordinator = WebView.Coordinator()
        let webView = WebView.makeWebView(coordinator: coordinator, frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        var reported: [String?] = []
        coordinator.onHoverLink = { reported.append($0) }
        let body = "<p id=\"p\">read</p><p><a id=\"web\" href=\"https://evil.example/login?next=1\">your bank</a> "
            + "<a id=\"file\" href=\"other%20note.md\">a note</a> <a id=\"here\" href=\"#part\"><b id=\"bold\">a part</b></a> <span id=\"plain\">plain</span> "
            + "<a id=\"alike\" href=\"https://аpple.com/login\">apple.com</a></p>"
        coordinator.show(body: body, title: "t", theme: .macOS, baseURL: URL(fileURLWithPath: "/tmp/uncial-notes", isDirectory: true), remoteContent: false)
        #expect(try await answer(of: paragraph, in: webView) == "read")
        func move(_ event: String, on id: String) async {
            _ = try? await webView.evaluateJavaScript("document.getElementById('\(id)').dispatchEvent(new MouseEvent('\(event)', { bubbles: true })); 0")
        }
        await move("mouseover", on: "web")
        await eventually { reported.last == "https://evil.example/login?next=1" }
        #expect(reported.last == "https://evil.example/login?next=1")
        await move("mouseover", on: "file")
        await eventually { reported.last == "/tmp/uncial-notes/other note.md" }
        #expect(reported.last == "/tmp/uncial-notes/other note.md")
        // An element inside the link is the link's.
        await move("mouseover", on: "bold")
        await eventually { reported.last == "#part" }
        #expect(reported.last == "#part")
        // A host spelled with a look-alike letter (a Cyrillic а) is named in its ASCII form.
        await move("mouseover", on: "alike")
        await eventually { reported.last == "https://xn--pple-43d.com/login" }
        #expect(reported.last == "https://xn--pple-43d.com/login")
        await move("mouseover", on: "plain")
        await eventually { reported.last == .some(nil) }
        #expect(reported.last == .some(nil))
        // The pointer leaves the page from a link.
        await move("mouseover", on: "web")
        await eventually { reported.last == "https://evil.example/login?next=1" }
        await move("mouseout", on: "web")
        await eventually { reported.last == .some(nil) }
        #expect(reported.last == .some(nil) && reported.count == 7)
    }

    /// Nothing a document brings runs in the window: not a script element (which the renderer's tag
    /// filter would have shown as text, were it asked), not an event handler on a picture that fails or
    /// on an element as it loads, not a `javascript:` link that is followed. The page is the app's own
    /// web view, where page JavaScript is off; the app's own scripts still answer.
    @Test func aDocumentsScriptNeverRuns() async throws {
        let coordinator = WebView.Coordinator()
        let webView = WebView.makeWebView(coordinator: coordinator, frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let ran = "document.getElementById('p').innerText = 'ran'"
        let body = """
        <p id="p">untouched</p>
        <script>\(ran)</script>
        <img src="data:image/png;base64,broken" onerror="\(ran)">
        <svg width="10" height="10" onload="\(ran)"><rect width="10" height="10"/></svg>
        <details open ontoggle="\(ran)"><summary>s</summary>d</details>
        <a id="link" href="javascript:void(\(ran))">link</a>
        """
        coordinator.show(body: body, title: "t", theme: .macOS, baseURL: nil, remoteContent: false)
        #expect(try await answer(of: paragraph, in: webView) == "untouched")
        _ = try? await webView.evaluateJavaScript("document.getElementById('link').click(); 0")
        try await Task.sleep(for: .milliseconds(700))
        #expect((try? await webView.evaluateJavaScript(paragraph) as? String) == "untouched")
        #expect(webView.configuration.defaultWebpagePreferences.allowsContentJavaScript == false)
        // The same body in a web view as WebKit makes one, where a page's scripts do run: the paragraph
        // is rewritten, so the page above was not left alone for want of anything that could run.
        let permissive = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        permissive.loadHTMLString(HTMLDocument.wrap(body: body, title: "t"), baseURL: nil)
        #expect(try await answer(of: "document.getElementById('p') && document.getElementById('p').innerText == 'ran' ? 'ran' : ''", in: permissive) == "ran")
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
