import Foundation
import Testing
@testable import UncialCore

@Suite struct MarkdownRendererTests {
    private let renderer = MarkdownRenderer()
    private let directory = TemporaryDirectory()

    /// The TeX of every formula on the page, as KaTeX received it (its annotation).
    private func tex(_ markdown: String) -> [String] {
        let html = renderer.renderBody(markdown) as NSString
        let annotation = try! NSRegularExpression(pattern: #"<annotation encoding="application/x-tex">([\s\S]*?)</annotation>"#)
        return annotation.matches(in: html as String, range: NSRange(location: 0, length: html.length)).map {
            html.substring(with: $0.range(at: 1))
                .replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    @Test func rendersGitHubExtensions() {
        let markdown = """
        | a | b |
        |---|---|
        | 1 | 2 |

        - [x] done
        - [ ] todo

        ~~gone~~ see www.example.com
        """
        let html = renderer.renderBody(markdown)
        #expect(html.contains("<table>"))
        #expect(html.contains("<input type=\"checkbox\" checked=\"\" disabled=\"\" />"))
        #expect(html.contains("<del>gone</del>"))
        #expect(html.contains("<a href=\"http://www.example.com\">www.example.com</a>"))
    }

    @Test func rendersCalloutsWithLineLabels() {
        let html = renderer.renderBody("> [!tip] Hi\n> body\n\n> [!note]\n> only", sourcePositions: true)
        #expect(html.contains("<div class=\"callout\" data-callout=\"tip\" data-line=\"1\" data-sourcepos=\"1:1-2:6\">"))
        #expect(html.contains("<span class=\"callout-title-text\">Hi</span>"))
        #expect(html.contains("<p data-line=\"2\" data-sourcepos=\"2:1-2:6\">body</p>"))
        #expect(html.contains("<div class=\"callout\" data-callout=\"note\" data-line=\"4\" data-sourcepos=\"4:1-5:6\">"))
        #expect(html.contains("<span class=\"callout-title-text\">Note</span>"))
        #expect(html.contains("<p data-line=\"5\" data-sourcepos=\"5:1-5:6\">only</p>"))
        #expect(!html.contains("<blockquote"))
        #expect(renderer.renderBody("> plain").contains("<blockquote>"))
    }

    @Test func filtersDangerousRawHTMLButKeepsSafeHTML() {
        let html = renderer.renderBody("<script>alert(1)</script>\n\n<details><summary>More</summary>Body</details>")
        #expect(html.contains("&lt;script>"))
        #expect(!html.contains("<script>"))
        #expect(html.contains("<details><summary>More</summary>Body</details>"))
    }

    @Test func emptyInputProducesEmptyBody() {
        #expect(renderer.renderBody("") == "")
    }

    @Test func rendersFootnotesWithClosedBackref() {
        let html = renderer.renderBody("Note[^1]\n\n[^1]: Footnote text\n")
        #expect(html.contains("<section class=\"footnotes\""))
        #expect(html.contains("aria-label=\"Back to reference 1\">↩</a>"))
    }

    @Test func rendersFrontMatterAsBlock() {
        let html = renderer.renderBody("---\ntitle: Hi\n---\n# Body")
        #expect(html.hasPrefix("<details class=\"front-matter\"><summary>Front Matter</summary><table><tbody>\n<tr><th scope=\"row\">title</th><td>Hi</td></tr>\n</tbody></table></details>\n"))
        #expect(html.contains("<h1 id=\"body\">Body</h1>"))
    }

    @Test func documentWrapsBodyWithStyleAndTitle() {
        let html = renderer.renderDocument("# T", title: "A <B> & C.md")
        #expect(html.hasPrefix("<!DOCTYPE html>"))
        #expect(html.contains("<meta name=\"color-scheme\" content=\"light dark\">"))
        #expect(html.contains("<title>A &lt;B&gt; &amp; C.md</title>"))
        #expect(html.contains("<style>"))
        #expect(html.contains("prefers-color-scheme: dark"))
        #expect(html.contains("<article class=\"markdown-body\">\n<h1 id=\"t\">T</h1>"))
    }

    /// A page for Quick Look fixed to the app's Light or Dark setting says so in its color-scheme meta too.
    @Test func documentTakesAFixedAppearance() {
        let dark = renderer.renderDocument("# T", title: "t", appearance: .dark)
        #expect(dark.contains("<meta name=\"color-scheme\" content=\"dark\">") && !dark.contains("prefers-color-scheme"))
        let light = renderer.renderDocument("# T", title: "t", appearance: .light)
        #expect(light.contains("<meta name=\"color-scheme\" content=\"light\">") && !light.contains("prefers-color-scheme"))
        #expect(renderer.renderDocument("# T", title: "t", appearance: .system) == renderer.renderDocument("# T", title: "t"))
    }

    /// Local pictures become `data:` URIs in the body and the document, found next to the document or,
    /// with an attachment search, in an attachments folder; without a base URL they stay references.
    @Test func inlinesLocalImages() throws {
        let gif = Data([0x47, 0x49, 0x46])
        try directory.file("a.gif", gif)
        try directory.file("attachments/b.gif", gif)
        let document = directory.url("doc.md")
        let inlined = "<img src=\"data:image/gif;base64,R0lG\""
        #expect(renderer.renderBody("![a](a.gif)", baseURL: document).contains(inlined + " alt=\"a\" />"))
        #expect(renderer.renderDocument("![a](a.gif)", title: "t", baseURL: document).contains(inlined + " alt=\"a\" />"))
        #expect(renderer.renderBody("![a](a.gif)").contains("<img src=\"a.gif\""))
        #expect(renderer.renderBody("![b](b.gif)", baseURL: document).contains("<img src=\"b.gif\""))
        #expect(renderer.renderBody("![b](b.gif)", baseURL: document, attachments: AttachmentSearch()).contains(inlined))
        #expect(renderer.renderDocument("![b](b.gif)", title: "t", baseURL: document, attachments: AttachmentSearch()).contains(inlined))
    }

    /// Blocking web references costs nothing extra for local images: it runs before they become
    /// megabytes of base64, which it used to scan on every render (0.4 s for five photos).
    @Test func blockingTheWebSkipsInlinedImages() throws {
        var generator = SystemRandomNumberGenerator()
        try directory.file("big.png", Data((0..<(6 << 20)).map { _ in UInt8.random(in: 0...255, using: &generator) }))
        let document = directory.url("doc.md")
        let markdown = "![big](big.png)\n\n![web](https://example.com/a.png)\n"
        let clock = ContinuousClock()
        func fastest(remoteContent: Bool) -> Duration {
            (0..<3).map { _ in clock.measure { _ = renderer.renderBody(markdown, baseURL: document, remoteContent: remoteContent) } }.min()!
        }
        _ = fastest(remoteContent: true)
        let open = fastest(remoteContent: true)
        let blocked = fastest(remoteContent: false)
        #expect(blocked < open * 2 + .milliseconds(20), "blocked \(blocked), open \(open)")
        let html = renderer.renderBody(markdown, baseURL: document, remoteContent: false)
        #expect(html.contains("<img src=\"data:image/png;base64,"))
        #expect(html.contains("data-blocked-src=\"https://example.com/a.png\""))
    }

    /// A pasted file whose name holds ":" (a "/" in Finder) is linked with it encoded, and the page finds it.
    @Test func inlinesImagesWhoseNamesHoldAColon() throws {
        let image = try directory.file("a:b.gif", Data([0x47, 0x49, 0x46]))
        let markdown = AttachmentImporter.markdown(for: image, relativeTo: directory.url)
        #expect(markdown == "![a:b](a%3Ab.gif)")
        #expect(renderer.renderBody(markdown, baseURL: directory.url("doc.md")).contains("src=\"data:image/gif;base64,R0lG\""))
    }

    @Test func documentUsesRequestedTheme() {
        let html = renderer.renderDocument("# T", title: "t", theme: .github)
        #expect(html.contains("<html data-theme=\"github\">"))
        #expect(html.contains(Stylesheet.css(for: .github)))
        #expect(renderer.renderDocument("# T", title: "t").contains("<html data-theme=\"macos\">"))
    }

    @Test func lineNumbersClassIsOptIn() {
        #expect(HTMLDocument.wrap(body: "", title: "t").contains("<html data-theme=\"macos\">"))
        #expect(HTMLDocument.wrap(body: "", title: "t", lineNumbers: true).contains("<html data-theme=\"macos\" class=\"line-numbers\">"))
    }

    /// A table takes the window's width only in a page that asks for it, a window of the app: Quick
    /// Look's page and an export are not asked for that way.
    @Test func wideTablesClassIsOptIn() {
        #expect(HTMLDocument.wrap(body: "", title: "t", wideTables: true).contains("<html data-theme=\"macos\" class=\"wide-tables\">"))
        #expect(HTMLDocument.wrap(body: "", title: "t", lineNumbers: true, wideTables: true).contains("<html data-theme=\"macos\" class=\"line-numbers wide-tables\">"))
        let table = "| a |\n|---|\n| 1 |"
        #expect(!renderer.renderDocument(table, title: "t").contains("<html data-theme=\"macos\" class"))
        #expect(!renderer.renderExport(table, title: "t").contains("<html data-theme=\"macos\" class"))
    }

    @Test func sourcePositionsAreOptInAndShiftedPastFrontMatter() {
        #expect(!renderer.renderBody("# T").contains("data-sourcepos") && !renderer.renderBody("# T").contains("data-line"))
        #expect(renderer.renderBody("# T", sourcePositions: true).contains("<h1 id=\"t\" data-line=\"1\" data-sourcepos=\"1:1-1:3\">"))
        let html = renderer.renderBody("---\na: 1\n---\n# T\n\npara", sourcePositions: true)
        #expect(html.contains("data-sourcepos=\"4:1-4:3\""))
        #expect(html.contains("<p data-line=\"6\" data-sourcepos=\"6:1-6:4\">para</p>"))
        #expect(html.hasPrefix("<details class=\"front-matter\">"))
    }

    /// Math is taken from the source before cmark reads it: backslash escapes, `*` and `_` inside
    /// `$…$` and `$$…$$` reach KaTeX as written, as Live Preview already passes them.
    @Test func mathKeepsItsTeXThroughMarkdown() {
        #expect(tex("$$\n\\int_0^1 x^2 \\, dx = \\frac{1}{3}\n$$") == ["\\int_0^1 x^2 \\, dx = \\frac{1}{3}"])
        #expect(tex("$\\{x \\mid x > 0\\}$") == ["\\{x \\mid x > 0\\}"])
        #expect(tex("$\\|v\\|$") == ["\\|v\\|"])
        #expect(tex("$50\\% + x$") == ["50\\% + x"])
        #expect(tex("$$\n\\begin{aligned}\na &= b \\\\\nc &= d\n\\end{aligned}\n$$") == ["\\begin{aligned}\na &= b \\\\\nc &= d\n\\end{aligned}"])
        #expect(tex("$a*b*c$") == ["a*b*c"])
        #expect(tex("$x^*$ and $y^*$") == ["x^*", "y^*"])
        #expect(tex("$\\mathbf{x}_{i} + \\mathbf{y}_{j}$") == ["\\mathbf{x}_{i} + \\mathbf{y}_{j}"])
        #expect(tex("> quoted $a\\,b$") == ["a\\,b"])
        #expect(tex("> $$\n> a \\\\ b\n> $$") == ["a \\\\ b"])
        #expect(tex("- item\n\n  $$\n  a \\\\ b\n  $$") == ["a \\\\ b"])
        #expect(!renderer.renderBody("$x^*$ and $y^*$").contains("<em>"))
    }

    /// Escaped dollars, code spans, fenced and indented code keep their dollars as text.
    @Test func mathStaysLiteralWhereMarkdownSaysSo() {
        let html = renderer.renderBody("Costs \\$5 and \\$6.\n\n`$x$` and\n\n```\n$y$\n```\n\n    $z$")
        #expect(!html.contains("<math"))
        #expect(html.contains("Costs $5 and $6."))
        #expect(html.contains("<code>$x$</code>"))
        #expect(html.contains("$y$"))
        #expect(html.contains("$z$"))
    }

    /// Taking math out first changes neither source lines (scroll sync) nor heading anchors.
    @Test func mathKeepsLinesAndHeadingAnchors() {
        let html = renderer.renderBody("# The $x$ value\n\n$$\na \\\\\nb\n$$\n\nafter", sourcePositions: true)
        #expect(html.contains("id=\"the-x-value\""))
        #expect(html.contains("<p data-line=\"8\" data-sourcepos=\"8:1-8:5\">after</p>"))
    }

    /// GitHub's shortcodes become emoji in the text of the page, front matter aside; code keeps them as
    /// written, a formula its TeX (`:x:` is a shortcode, and a ratio), a heading its GitHub anchor.
    @Test func emojiShortcodesBecomeEmojiInText() {
        let html = renderer.renderBody("""
        ---
        mood: ":tada:"
        ---
        # Shipped :rocket:

        Done :tada: and `:tada:`, $a:x:b$, [:link:](https://example.com/:x:)

        ```
        :tada:
        ```

        | a :+1: |
        |---|
        | :-1: |
        """, sourcePositions: true)
        #expect(html.contains("<td>:tada:</td>"))
        #expect(html.contains("<h1 id=\"shipped-rocket\" data-line=\"4\" data-sourcepos=\"4:1-4:18\">Shipped 🚀</h1>"))
        #expect(html.contains("Done 🎉 and <code>:tada:</code>"))
        #expect(html.contains("<annotation encoding=\"application/x-tex\">a:x:b</annotation>") && !html.contains("a❌b"))
        #expect(html.contains("<a href=\"https://example.com/:x:\">🔗</a>"))
        let fence = html.range(of: "<pre").flatMap { start in html.range(of: "</pre>", range: start.upperBound..<html.endIndex).map { html[start.lowerBound..<$0.upperBound] } }
        #expect(fence?.contains(":tada:") == true && fence?.contains("🎉") == false)
        #expect(html.contains("a 👍</th>") && html.contains("👎</td>"))
    }

    /// The user's stylesheet goes into every page that is shown or leaves the app, after the theme's
    /// rules in the same `<style>`: Quick Look's page and the exported one.
    @Test func pagesCarryTheCustomStylesheet() throws {
        let custom = "h1 { color: rebeccapurple; }"
        for page in [renderer.renderDocument("# T", title: "t", customCSS: custom),
                     renderer.renderExport("# T", title: "t", customCSS: custom),
                     HTMLDocument.wrap(body: "", title: "t", customCSS: custom)] {
            let rule = try #require(page.range(of: custom))
            #expect(try #require(page.range(of: ".markdown-body {")).lowerBound < rule.lowerBound)
            #expect(rule.upperBound < (try #require(page.range(of: "</style>"))).lowerBound)
        }
        #expect(!renderer.renderDocument("# T", title: "t").contains("rebeccapurple"))
    }

    /// A page that leaves the app is opened by browsers, which run what the app never does: the policy
    /// keeps script off with remote content on or off, and a refresh in the document goes nowhere.
    @Test func exportPageKeepsTheDocumentsScriptOff() {
        let markdown = """
        # Note

        <meta http-equiv="refresh" content="0; url=https://x.test/">

        <img src="data:image/gif;base64,R0lGODlhAQABAAAAACw=" onerror="alert(1)">
        """
        let online = renderer.renderExport(markdown, title: "Q&A <draft>", remoteContent: true)
        #expect(online.contains(#"<meta http-equiv="Content-Security-Policy" content="\#(HTMLDocument.exportPolicy)">"#))
        #expect(online.contains(#"data-blocked-http-equiv="refresh""#) && !online.contains(#"<meta http-equiv="refresh""#))
        #expect(online.contains("<title>Q&amp;A &lt;draft&gt;</title>"))
        #expect(!online.contains("data-sourcepos") && !online.contains(#"class="line-numbers""#))
        let offline = renderer.renderExport(markdown, title: "t", remoteContent: false)
        #expect(offline.contains(#"<meta http-equiv="Content-Security-Policy" content="\#(HTMLDocument.offlinePolicy)">"#))
        #expect(!offline.contains(#"<meta http-equiv="refresh""#))
        let hidden = renderer.renderExport(#"<meta content="0;url=https://x.test/#>" http-equiv="refresh">"#, title: "t", remoteContent: true)
        #expect(!hidden.contains(#"" http-equiv="refresh""#) && hidden.contains(#"data-blocked-http-equiv="refresh""#))
    }

    /// An export embeds the document's own pictures and leaves out one from elsewhere on the disk, however
    /// small the document shows it, until its reader allows it; the list of those is there before the
    /// page is rendered. The window's page carries them all.
    @Test func exportsEmbedOnlyTheDocumentsOwnPictures() throws {
        let gif = Data(base64Encoded: "R0lGODlhAQABAAAAACw=")!
        try directory.file("notes/dot.gif", gif)
        let secret = try directory.file("pictures/secret.gif", gif)
        let document = directory.url("notes/note.md")
        let markdown = """
        ---
        title: Note
        ---

        ![own](dot.gif)

        ![named](\(secret.path))

        <img src="../pictures/secret.gif" width="1" height="1">
        """
        func embedded(_ html: String) -> Int { html.components(separatedBy: "data:image/gif;base64,").count - 1 }
        let page = renderer.exportPage(markdown, title: "t", baseURL: document)
        #expect(embedded(page.html) == 1)
        #expect(page.html.contains(#"data-outside-src="\#(secret.path)""#) && page.html.contains(#"data-outside-src="../pictures/secret.gif""#))
        #expect(page.omittedImages.map(\.lastPathComponent) == ["secret.gif"])
        #expect(renderer.renderExport(markdown, title: "t", baseURL: document) == page.html)
        #expect(renderer.outsideImages(in: markdown, baseURL: document) == page.omittedImages)
        #expect(renderer.outsideImages(in: "![own](dot.gif)", baseURL: document).isEmpty)
        #expect(renderer.outsideImages(in: markdown, baseURL: nil).isEmpty)
        let allowed = renderer.exportPage(markdown, title: "t", baseURL: document, embedsOutsideImages: true)
        #expect(embedded(allowed.html) == 3 && allowed.omittedImages.isEmpty)
        let window = renderer.render(markdown, baseURL: document)
        #expect(embedded(window.html) == 3 && window.omittedImages.isEmpty)
    }

    /// For other browsers the macOS theme's system colors become the variables `systemColors` gives;
    /// paper keeps WebKit's own, fixed light.
    @Test func exportPageCarriesSystemColors() {
        let names = Stylesheet.systemColorNames
        let colors = SystemColors(light: Dictionary(uniqueKeysWithValues: names.map { ($0, "#111111") }),
                                  dark: Dictionary(uniqueKeysWithValues: names.map { ($0, "#eeeeee") }))
        let page = renderer.renderExport("# Hi", title: "t", theme: .macOS, systemColors: colors)
        #expect(!page.contains("-apple-system-") && page.contains("--system-label: #111111;") && page.contains("--system-label: #eeeeee;"))
        let paper = renderer.renderExport("# Hi", title: "t", theme: .macOS, appearance: .light)
        #expect(paper.contains("color-scheme: light;") && paper.contains("-apple-system-label"))
    }
}
