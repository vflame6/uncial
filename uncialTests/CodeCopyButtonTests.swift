import AppKit
import Testing
import UncialCore
import WebKit
@testable import Uncial

/// The copy button the app's own script puts on the code blocks of a window's page
/// (`PreviewScripts.copyButtons`), in the preview as the app builds it: page JavaScript off.
@MainActor
@Suite struct CodeCopyButtonTests {
    /// A preview in a window that is never shown, and the code its copy buttons handed over.
    private final class Preview {
        let coordinator = Uncial.WebView.Coordinator()
        let webView: WKWebView
        let window: NSWindow
        private(set) var copied: [String] = []

        init() {
            webView = Uncial.WebView.makeWebView(coordinator: coordinator, frame: NSRect(x: 0, y: 0, width: 500, height: 400))
            window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = webView
            coordinator.writePasteboard = { [unowned self] in copied.append($0) }
        }

        /// Shows `markdown` as a window does: rendered off the main actor (the diagram engine keeps its
        /// timers on the thread that made it, and on the main one they stall it), with source positions.
        func show(_ markdown: String) async {
            let body = await Task.detached { MarkdownRenderer().renderBody(markdown, sourcePositions: true) }.value
            coordinator.show(body: body, title: "t", theme: .macOS, baseURL: nil, remoteContent: true)
        }

        /// What `script` answers once it answers something other than "", or "" after `seconds`.
        func answer(of script: String, within seconds: Double = 8) async throws -> String {
            for _ in 0..<Int(seconds * 20) {
                let answer = (try? await webView.evaluateJavaScript(script) as? String) ?? ""
                if !answer.isEmpty { return answer }
                try await Task.sleep(for: .milliseconds(50))
            }
            return ""
        }

        /// Clicks the copy button of the `index`th code block and returns what it handed over.
        func copy(block index: Int) async throws -> String? {
            let before = copied.count
            _ = try await webView.evaluateJavaScript("document.querySelectorAll('div.code-block button.copy-code')[\(index)].click(); 'clicked'")
            await eventually { self.copied.count > before }
            return copied.count > before ? copied.last : nil
        }
    }

    /// How many of `selector` the page has, once it has `ready`; "" until then.
    private func count(_ selector: String, when ready: String) -> String {
        "document.querySelector(\(JavaScriptLiteral.string(ready))) ? String(document.querySelectorAll(\(JavaScriptLiteral.string(selector))).length) : ''"
    }

    private let document = """
    ---
    no mapping, so a pre
    ---
    # Code

    ```swift
    let a = 1
      let b = "<&>"
    ```

    ```mermaid
    graph TD; A-->B;
    ```

        indented

    <figure class="mermaid"><pre><code>in a drawing</code></pre></figure>

    <pre>no code</pre>

    <button class="copy-code" id="fake">fake</button>
    """

    /// Every code block gets one button, with a name for assistive tools and no text of its own; the
    /// front matter, a diagram and a `pre` without code get none, and the block keeps its source lines.
    @Test func codeBlocksGetAButton() async throws {
        let preview = Preview()
        defer { preview.window.close() }
        await preview.show(document)
        #expect(try await preview.answer(of: count("div.code-block > pre", when: "button.copy-code[aria-label]")) == "2")
        let facts = try await preview.answer(of: """
        JSON.stringify([
          document.querySelectorAll('div.code-block button.copy-code').length,
          document.querySelectorAll('.front-matter button, figure.mermaid button').length,
          document.querySelectorAll('.front-matter pre').length,
          document.querySelectorAll('figure.mermaid svg').length,
          document.querySelector('div.code-block button.copy-code').getAttribute('aria-label'),
          document.querySelector('div.code-block button.copy-code').innerText,
          document.querySelector('div.code-block > pre').hasAttribute('data-sourcepos'),
          document.body.innerText.indexOf('Copy')
        ])
        """)
        #expect(facts == #"[2,0,1,1,"Copy","",true,-1]"#)
    }

    /// A click hands over the code as written, without the fence's own last line break; a button the
    /// document brings does nothing.
    @Test func aClickCopiesTheCode() async throws {
        let preview = Preview()
        defer { preview.window.close() }
        await preview.show(document)
        #expect(try await preview.answer(of: count("div.code-block > pre", when: "button.copy-code[aria-label]")) == "2")
        #expect(try await preview.copy(block: 0) == "let a = 1\n  let b = \"<&>\"")
        #expect(try await preview.answer(of: "document.querySelector('div.code-block button.copy-code.copied') ? 'check' : ''") == "check")
        #expect(try await preview.copy(block: 1) == "indented")
        _ = try await preview.webView.evaluateJavaScript("document.getElementById('fake').click(); 'clicked'")
        try await Task.sleep(for: .milliseconds(200))
        #expect(preview.copied.count == 2)
    }

    /// The body is replaced on every render: the new blocks get their buttons, one each, and copy the
    /// new code.
    @Test func buttonsFollowABodySwap() async throws {
        let preview = Preview()
        defer { preview.window.close() }
        await preview.show("```\nfirst\n```")
        #expect(try await preview.answer(of: count("button.copy-code", when: "div.code-block")) == "1")
        await preview.show("```\nsecond\n```\n\ntext\n\n```\nthird\n```")
        #expect(try await preview.answer(of: count("div.code-block button.copy-code", when: "div.code-block + p + div.code-block")) == "2")
        #expect(try await preview.copy(block: 0) == "second")
        #expect(try await preview.copy(block: 1) == "third")
    }

    /// With the line-number gutter on, the labels stay out of what is copied, and nothing around a code
    /// line is positioned: the labels are placed against the article, and a positioned box around the
    /// block would take them.
    @Test func gutterStaysOutOfTheCopyAndInItsPlace() async throws {
        let preview = Preview()
        defer { preview.window.close() }
        preview.coordinator.setLineNumbers(true)
        await preview.show("text\n\n```\none\ntwo\n```")
        #expect(try await preview.answer(of: count("div.code-block > pre .line[data-line]", when: "html.line-numbers button.copy-code")) == "2")
        #expect(try await preview.copy(block: 0) == "one\ntwo")
        let positions = try await preview.answer(of: """
        (function () {
          var found = [];
          for (var node = document.querySelector('pre .line').parentElement; node && !node.classList.contains('markdown-body'); node = node.parentElement) {
            found.push(node.tagName + ':' + getComputedStyle(node).position);
          }
          return found.join(' ');
        })()
        """)
        #expect(positions == "CODE:static PRE:static DIV:static")
    }
}
