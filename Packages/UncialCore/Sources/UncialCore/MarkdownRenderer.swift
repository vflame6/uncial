import Foundation

public struct MarkdownRenderer: Sendable {
    public init() {}

    /// A rendered fragment and what rendering it held back.
    public struct Body: Sendable, Equatable {
        public let html: String
        /// How many references to the web were disarmed (`RemoteContent.blocking`); 0 when remote
        /// content was allowed. Above zero, the window offers to load them for the document.
        public let blockedRemoteReferences: Int
        /// The picture files from outside the document's folders that were not embedded
        /// (`ImageInliner`); none unless the render was told to leave them out.
        public let omittedImages: [URL]
    }

    /// GitHub-flavored Markdown → HTML fragment. Front matter is shown as a block ahead of the body.
    /// With a `baseURL` (the document file or its directory), relative images become `data:` URIs.
    /// With `sourcePositions`, block elements carry `data-sourcepos` line ranges of the full document
    /// and `data-line` labels for the gutter (`SourcePositions.annotate`). `diagrams` holds the mermaid
    /// fences drawn ahead of time by mermaid.js (see `MermaidRenderer.unsupportedFences`), keyed by source.
    /// Fenced code in a language `CodeHighlighter` knows comes back with highlight.js spans. Unless
    /// `remoteContent` is allowed, references to the web on media and resource elements are disarmed
    /// (`RemoteContent.block`); links stay. An image that is not where the document says is looked
    /// for by `attachments`. Blockquotes that start with `[!type]` become callouts (`Callouts`), and
    /// GitHub's emoji shortcodes (`:tada:`) in the text become emoji (`EmojiShortcodes`).
    public func renderBody(_ markdown: String, baseURL: URL? = nil, sourcePositions: Bool = false, diagrams: [String: PreRenderedDiagram] = [:], remoteContent: Bool = false, attachments: AttachmentSearch = .direct) -> String {
        render(markdown, baseURL: baseURL, sourcePositions: sourcePositions, diagrams: diagrams, remoteContent: remoteContent, attachments: attachments).html
    }

    /// `renderBody`, with what it held back: the number of references to the web it disarmed, and,
    /// with `embedsOutsideImages` off (a page that leaves the app), the pictures from outside the
    /// document's folders it did not embed.
    public func render(_ markdown: String, baseURL: URL? = nil, sourcePositions: Bool = false, diagrams: [String: PreRenderedDiagram] = [:],
                       remoteContent: Bool = false, attachments: AttachmentSearch = .direct, embedsOutsideImages: Bool = true) -> Body {
        let (frontMatter, body) = FrontMatter.split(markdown)
        // Formulas skip cmark: its escapes and emphasis would rewrite their TeX.
        let math = MathSource(body)
        var html = HTMLFixups.repairFootnoteBackrefs(in: GFMRenderer.render(math.masked, sourcePositions: sourcePositions))
        html = math.restore(in: html)
        html = Callouts.render(html)
        html = HeadingAnchors.addIDs(to: html)
        html = MathRenderer.render(html)
        // After the anchors, which GitHub makes from the names (`:tada:` is `tada` in an id), and after
        // the formulas: `$a:x:b$` is TeX until KaTeX has read it, and MathML is left alone.
        html = EmojiShortcodes.render(html)
        html = MermaidRenderer.render(html, diagrams: diagrams)
        html = CodeHighlighter.render(html)
        if sourcePositions {
            if frontMatter != nil {
                html = SourcePositions.shift(html, by: FrontMatter.bodyLineOffset(of: markdown))
            }
            html = SourcePositions.annotate(html)
        }
        if let frontMatter {
            html = FrontMatter.renderBlock(frontMatter) + html
        }
        // Before the inliner: it only writes `data:` URIs, and the sanitizer's regexes would otherwise
        // scan every image's base64 on every render (PERF-6, 0.4 s for five photos).
        var blocked = 0
        if !remoteContent {
            (html, blocked) = RemoteContent.blocking(in: html)
        }
        var omitted: [URL] = []
        if let baseURL {
            (html, omitted) = ImageInliner(baseURL: baseURL, attachments: attachments, embedsOutsideImages: embedsOutsideImages).inlining(html)
        }
        return Body(html: html, blockedRemoteReferences: blocked, omittedImages: omitted)
    }

    /// The picture files `markdown` shows that lie outside the document's folder and its attachments
    /// folders (`ImageInliner`), by the path the file system has for them: what an export leaves out
    /// unless its reader says otherwise. Read from what cmark makes of the text, without the page's
    /// formulas, diagrams and highlighting, so it is there before a save panel opens.
    public func outsideImages(in markdown: String, baseURL: URL?, attachments: AttachmentSearch = .direct) -> [URL] {
        guard let baseURL else { return [] }
        let math = MathSource(FrontMatter.split(markdown).body)
        let html = math.restore(in: GFMRenderer.render(math.masked, sourcePositions: false))
        return ImageInliner(baseURL: baseURL, attachments: attachments, embedsOutsideImages: false).outsideImages(in: html)
    }

    /// Standalone HTML page with the theme's CSS inlined (Quick Look's). Nothing but its own policy
    /// guards that page: with `remoteContent` off it carries `HTMLDocument.offlinePolicy`, which lets
    /// nothing load from the web, and with it on `HTMLDocument.exportPolicy`, which still lets no script
    /// of the document run (Quick Look runs none; the page does not lean on that). `customCSS` is the
    /// user's stylesheet, after the theme's.
    public func renderDocument(_ markdown: String, title: String, baseURL: URL? = nil, theme: Theme = .default, diagrams: [String: PreRenderedDiagram] = [:],
                               remoteContent: Bool = false, attachments: AttachmentSearch = .direct, appearance: PageAppearance = .system,
                               customCSS: String = "") -> String {
        HTMLDocument.wrap(body: renderBody(markdown, baseURL: baseURL, diagrams: diagrams, remoteContent: remoteContent, attachments: attachments),
                          title: title, theme: theme, contentSecurityPolicy: remoteContent ? HTMLDocument.exportPolicy : HTMLDocument.offlinePolicy,
                          appearance: appearance, customCSS: customCSS)
    }

    /// A standalone page that leaves the app (File ▸ Export): no source positions or line numbers, a
    /// Content-Security-Policy that keeps the document's script off in any browser (`exportPolicy`, or
    /// `offlinePolicy` with remote content off), and every `<meta http-equiv>` disarmed. `systemColors`
    /// replaces the macOS theme's WebKit-only colors for other browsers (the HTML file); the PDF is
    /// printed by WebKit, fixed light through `appearance`. Only the document's own pictures are
    /// embedded, those in its folder and its attachments folders, unless `embedsOutsideImages`: a
    /// document can name any picture on the disk, and this page is handed on.
    public func renderExport(_ markdown: String, title: String, baseURL: URL? = nil, theme: Theme = .default, diagrams: [String: PreRenderedDiagram] = [:],
                             remoteContent: Bool = false, attachments: AttachmentSearch = .direct, appearance: PageAppearance = .system,
                             systemColors: SystemColors? = nil, customCSS: String = "", embedsOutsideImages: Bool = false) -> String {
        exportPage(markdown, title: title, baseURL: baseURL, theme: theme, diagrams: diagrams, remoteContent: remoteContent, attachments: attachments,
                   appearance: appearance, systemColors: systemColors, customCSS: customCSS, embedsOutsideImages: embedsOutsideImages).html
    }

    /// `renderExport`, with the pictures it left out.
    public func exportPage(_ markdown: String, title: String, baseURL: URL? = nil, theme: Theme = .default, diagrams: [String: PreRenderedDiagram] = [:],
                           remoteContent: Bool = false, attachments: AttachmentSearch = .direct, appearance: PageAppearance = .system,
                           systemColors: SystemColors? = nil, customCSS: String = "", embedsOutsideImages: Bool = false) -> (html: String, omittedImages: [URL]) {
        let body = render(markdown, baseURL: baseURL, diagrams: diagrams, remoteContent: remoteContent, attachments: attachments,
                          embedsOutsideImages: embedsOutsideImages)
        let html = HTMLDocument.wrap(body: RemoteContent.disarmMetaEquiv(in: body.html), title: title, theme: theme,
                                     contentSecurityPolicy: remoteContent ? HTMLDocument.exportPolicy : HTMLDocument.offlinePolicy,
                                     appearance: appearance, systemColors: systemColors, customCSS: customCSS)
        return (html, body.omittedImages)
    }
}
