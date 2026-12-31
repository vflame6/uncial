import SwiftUI
import UncialCore
import WebKit

/// Shows the rendered document. Page JavaScript is off (Markdown is untrusted input); only
/// app-authored scripts run: scroll position save/restore, the article body swap, the scroll
/// observer, copy-button and link-hover user scripts and scroll-to-line (see `PreviewScripts`). Navigation is the app's own or a
/// click, and with remote content off a content rule list keeps every load off the web.
struct WebView: NSViewRepresentable {
    let body: String
    let title: String
    let theme: Theme
    /// Page zoom, 1 at the system text size.
    let textScale: Double
    /// Shows the source-line gutter (`data-line` labels from the renderer).
    let lineNumbers: Bool
    /// Lets a table too wide for the article's column take the window's width (`AppSettings.wideTables`).
    var wideTables = false
    let baseURL: URL?
    /// Whether the page may load from the web; off, `RemoteContentBlocker`'s rule list is installed first.
    let remoteContent: Bool
    /// The user's own stylesheet, after the theme's (`AppSettings.customCSS`); a change loads the page again.
    var customCSS = ""
    /// Where a link to a local file that is not where the document says is looked for.
    let attachments: AttachmentSearch
    /// Receives the web view so the find bar and menu commands can address it.
    let handle: PreviewHandle
    /// 1-based fractional document line to scroll to; a new token performs the scroll.
    var scrollTarget: ScrollTarget?
    /// Called with the 1-based fractional line at the top of the viewport when the page scrolls.
    var onScroll: ((Double) -> Void)?
    /// Called with where the link under the pointer leads (`LinkTarget.display`), nil when it is over none.
    var onHoverLink: ((String?) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator() }

    /// The preview's web view, driven by `coordinator`: page JavaScript off, the app's three user scripts
    /// (the scroll observer, the copy buttons and the link under the pointer) and the handlers they post to.
    static func makeWebView(coordinator: Coordinator, frame: NSRect = .zero) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        for script in [PreviewScripts.observer, PreviewScripts.copyButtons, PreviewScripts.linkHover] {
            configuration.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        for name in [PreviewScripts.messageHandlerName, PreviewScripts.copyHandlerName, PreviewScripts.hoverHandlerName] {
            configuration.userContentController.add(ScriptMessageProxy(target: coordinator), name: name)
        }
        let webView = WKWebView(frame: frame, configuration: configuration)
        webView.navigationDelegate = coordinator
        webView.uiDelegate = coordinator
        webView.allowsMagnification = true
        webView.underPageBackgroundColor = .windowBackgroundColor
        #if DEBUG
        webView.isInspectable = true
        #endif
        coordinator.webView = webView
        return webView
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = Self.makeWebView(coordinator: context.coordinator)
        handle.webView = webView
        context.coordinator.onScroll = onScroll
        context.coordinator.onHoverLink = onHoverLink
        context.coordinator.setLineNumbers(lineNumbers)
        context.coordinator.setWideTables(wideTables)
        context.coordinator.setTextScale(textScale)
        context.coordinator.attachments = attachments
        context.coordinator.show(body: body, title: title, theme: theme, baseURL: baseURL, remoteContent: remoteContent, customCSS: customCSS)
        context.coordinator.apply(scrollTarget)
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        context.coordinator.onScroll = onScroll
        context.coordinator.onHoverLink = onHoverLink
        context.coordinator.setLineNumbers(lineNumbers)
        context.coordinator.setWideTables(wideTables)
        context.coordinator.setTextScale(textScale)
        context.coordinator.attachments = attachments
        context.coordinator.show(body: body, title: title, theme: theme, baseURL: baseURL, remoteContent: remoteContent, customCSS: customCSS)
        context.coordinator.apply(scrollTarget)
    }

    /// Weak forwarder: the user content controller retains its handlers, the coordinator must not be retained.
    final class ScriptMessageProxy: NSObject, WKScriptMessageHandler {
        weak var target: Coordinator?

        init(target: Coordinator) {
            self.target = target
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.receive(message.body, from: message.name)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        private struct Page: Equatable {
            let title: String
            let theme: Theme
            let baseURL: URL?
            let remoteContent: Bool
            let customCSS: String
        }

        weak var webView: WKWebView?
        var onScroll: ((Double) -> Void)?
        var onHoverLink: ((String?) -> Void)?
        /// The link the page last reported under the pointer, as shown; a new page or body has none.
        private var hoveredLink: String?
        /// Where a clicked link to a missing local file is looked for, from the page's base URL.
        var attachments: AttachmentSearch = .direct
        private var page: Page?
        private var currentBody: String?
        private var isLoading = false
        private var pendingBody: String?
        private var pendingScrollY: Double?
        /// The source line at the top of the viewport, as the page last reported it.
        private var visibleLine: Double?
        /// Where to scroll once a page that replaces a dead one has loaded.
        private var pendingLine: Double?
        private var appliedToken = 0
        private var lastScrollTarget: ScrollTarget?
        private var lineNumbers = false
        private var wideTables = false
        private var textScale = 1.0
        /// The rule list installed on the web view while remote content is off.
        private var blocker: WKContentRuleList?
        /// Puts the code a copy button hands over on the pasteboard; tests take it instead.
        var writePasteboard: (String) -> Void = { code in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
        }

        /// Page zoom for the text size; a load resets it, so `didFinish` applies it again.
        func setTextScale(_ scale: Double) {
            textScale = scale
            if !isLoading, let webView, webView.pageZoom != scale {
                webView.pageZoom = scale
            }
        }

        /// Turns the source-line gutter on or off in place; body swaps keep the class.
        func setLineNumbers(_ flag: Bool) {
            guard flag != lineNumbers else { return }
            lineNumbers = flag
            if !isLoading, let webView {
                applyLineNumbers(in: webView)
            }
        }

        private func applyLineNumbers(in webView: WKWebView) {
            webView.evaluateJavaScript("document.documentElement.classList.toggle('line-numbers', \(lineNumbers));", completionHandler: nil)
        }

        /// Lets tables too wide for the column take the window's width, or takes that back, in place
        /// (the sheet's `html.wide-tables` rules); body swaps keep the class.
        func setWideTables(_ flag: Bool) {
            guard flag != wideTables else { return }
            wideTables = flag
            if !isLoading, let webView {
                applyWideTables(in: webView)
            }
        }

        private func applyWideTables(in webView: WKWebView) {
            webView.evaluateJavaScript("document.documentElement.classList.toggle('wide-tables', \(wideTables));", completionHandler: nil)
        }

        /// Performs a new scroll request now, or once the page has loaded; nil forgets the last one.
        func apply(_ target: ScrollTarget?) {
            guard let target else {
                lastScrollTarget = nil
                return
            }
            guard target.token != appliedToken else { return }
            appliedToken = target.token
            lastScrollTarget = target
            if !isLoading, let webView {
                webView.evaluateJavaScript(PreviewScripts.scrollToLine(target.line), completionHandler: nil)
            }
        }

        /// What the app's scripts post: the line at the top of the page as it scrolls, the code of a
        /// block whose copy button was clicked, or the destination of the link under the pointer.
        func receive(_ body: Any, from handler: String = PreviewScripts.messageHandlerName) {
            if handler == PreviewScripts.copyHandlerName {
                if let code = body as? String { writePasteboard(code) }
                return
            }
            if handler == PreviewScripts.hoverHandlerName {
                hover(LinkTarget.display(body as? String, page: webView?.url))
                return
            }
            guard let dictionary = body as? [String: Any], let line = dictionary["line"] as? Double else { return }
            visibleLine = line
            onScroll?(line)
        }

        /// Hands on a change of the link under the pointer.
        private func hover(_ target: String?) {
            guard target != hoveredLink else { return }
            hoveredLink = target
            onHoverLink?(target)
        }

        private func reapplyScrollTarget(in webView: WKWebView) {
            guard let lastScrollTarget else { return }
            webView.evaluateJavaScript(PreviewScripts.scrollToLine(lastScrollTarget.line), completionHandler: nil)
        }

        func show(body: String, title: String, theme: Theme, baseURL: URL?, remoteContent: Bool, customCSS: String = "") {
            guard let webView else { return }
            let newPage = Page(title: title, theme: theme, baseURL: baseURL, remoteContent: remoteContent, customCSS: customCSS)
            if page != newPage {
                let isFirstLoad = page == nil
                page = newPage
                currentBody = body
                pendingBody = nil
                isLoading = true
                if isFirstLoad {
                    loadPage(in: webView)
                } else {
                    webView.evaluateJavaScript("window.scrollY") { [weak self] value, _ in
                        guard let self else { return }
                        self.pendingScrollY = value as? Double
                        self.loadPage(in: webView)
                    }
                }
                return
            }
            guard body != currentBody else { return }
            currentBody = body
            if isLoading {
                pendingBody = body
            } else {
                replaceBody(body, in: webView)
            }
        }

        /// Loads the page once the web view's rule list matches `page.remoteContent`: the blocker is
        /// added before a page that must stay off the web and removed before one that may load from it.
        private func loadPage(in webView: WKWebView) {
            guard let page else { return }
            let html = HTMLDocument.wrap(body: currentBody ?? "", title: page.title, theme: page.theme, lineNumbers: lineNumbers, wideTables: wideTables,
                                         customCSS: page.customCSS)
            Task { @MainActor [weak self] in
                guard let self else { return }
                let controller = webView.configuration.userContentController
                if page.remoteContent {
                    if let blocker {
                        controller.remove(blocker)
                        self.blocker = nil
                    }
                } else if blocker == nil, let list = await RemoteContentBlocker.shared.ruleList() {
                    controller.add(list)
                    blocker = list
                }
                // A newer page may have been requested while the list was compiling.
                guard self.page == page else { return }
                webView.loadHTMLString(html, baseURL: page.baseURL)
            }
        }

        /// Swaps the page's whole body, the article included, so the document's own HTML parses as it did
        /// in the first load: a raw `</article>` there closes the article early, and replacing the article's
        /// content alone left a second copy of everything after it (BUG-30).
        private func replaceBody(_ body: String, in webView: WKWebView) {
            let article = "<article class=\"markdown-body\">\n\(body)\n</article>"
            // The new code blocks get their copy buttons in the same turn, before anything is laid out.
            let script = "document.body.innerHTML = \(JavaScriptLiteral.string(article)); \(PreviewScripts.refreshCopyButtons) \(PreviewScripts.forgetHover)"
            webView.evaluateJavaScript(script) { [weak self] _, _ in
                self?.reapplyScrollTarget(in: webView)
            }
        }

        func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
            // The page under the pointer is another one: the link it was over is gone, and the new
            // page's script starts from none.
            hover(nil)
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            isLoading = false
            applyLineNumbers(in: webView)
            applyWideTables(in: webView)
            webView.evaluateJavaScript(PreviewScripts.refreshCopyButtons, completionHandler: nil)
            if webView.pageZoom != textScale {
                webView.pageZoom = textScale
            }
            if let scrollY = pendingScrollY {
                pendingScrollY = nil
                webView.evaluateJavaScript("window.scrollTo(0, \(scrollY));", completionHandler: nil)
            } else if let line = pendingLine {
                pendingLine = nil
                webView.evaluateJavaScript(PreviewScripts.scrollToLine(line), completionHandler: nil)
            }
            if let pendingBody {
                self.pendingBody = nil
                replaceBody(pendingBody, in: webView)
            } else {
                reapplyScrollTarget(in: webView)
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            isLoading = false
        }

        /// WebKit lost the page's process (a crash, memory pressure, Activity Monitor): the document is
        /// gone, and body swaps would run against nothing. The page is loaded again with the latest body
        /// and scrolled back to the line it showed; its scroll offset went with the process (STAB-7,
        /// 2026-09-26: the preview stayed blank until the theme or the mode changed).
        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            guard page != nil else { return }
            pendingBody = nil
            pendingScrollY = nil
            pendingLine = visibleLine
            isLoading = true
            loadPage(in: webView)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            isLoading = false
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.allow)
                return
            }
            if navigationAction.navigationType == .linkActivated {
                if url.fragment != nil, Self.withoutFragment(url) == webView.url.map(Self.withoutFragment) {
                    decisionHandler(.allow)
                } else {
                    decisionHandler(.cancel)
                    LinkOpener.open(url, from: page?.baseURL, attachments: attachments, in: webView.window)
                }
                return
            }
            // Only the app's own loads pass (loadHTMLString: about:blank, or the document's directory
            // as the base): a document cannot send the view elsewhere, a meta refresh for one, and
            // nothing opens on its behalf.
            decisionHandler(["about", "file"].contains(url.scheme?.lowercased() ?? "") ? .allow : .cancel)
        }

        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            if let url = navigationAction.request.url {
                LinkOpener.open(url, from: page?.baseURL, attachments: attachments, in: webView.window)
            }
            return nil
        }

        nonisolated private static func withoutFragment(_ url: URL) -> String {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: true)
            components?.fragment = nil
            return components?.string ?? url.absoluteString
        }
    }
}
