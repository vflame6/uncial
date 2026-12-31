public enum HTMLDocument {
    /// The Content-Security-Policy of a page that must not reach the web (Quick Look, which has no
    /// content rule list, with remote content off): inline styles and `data:`/`file:` media only, no
    /// script, fonts only from `data:`, no base URL, no form target.
    public static let offlinePolicy = "default-src 'none'; img-src data: file:; media-src data: file:; style-src 'unsafe-inline'; font-src data:; base-uri 'none'; form-action 'none'"

    /// The Content-Security-Policy of a page that may load from the web and is shown by something other
    /// than the app's own web view: an export (File ▸ Export) and Quick Look's page, with remote content
    /// on. Whatever shows it may load from the web but runs no script from the document, embeds no
    /// plugin, takes no base URL and sends no form. With remote content off, `offlinePolicy` instead.
    public static let exportPolicy = "script-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'"

    /// A complete page: the theme's CSS inlined, the rendered fragment inside `article.markdown-body`.
    /// `lineNumbers` turns on the source-line gutter (needs `data-line` labels from `SourcePositions.annotate`).
    /// `wideTables` lets a table too wide for the article's column take the window's width (the sheet's
    /// `html.wide-tables` rules): for a window of the app, not for a page that leaves it.
    /// `contentSecurityPolicy` goes first in the head, ahead of anything it governs. `appearance` fixes
    /// the page to light or dark (`Stylesheet.css(for:appearance:)`); by default it follows its view.
    /// `systemColors` replaces WebKit's system colors for other browsers (`Stylesheet.css(for:appearance:systemColors:custom:)`),
    /// and `customCSS`, the user's own stylesheet, follows the theme's rules.
    public static func wrap(body: String, title: String, theme: Theme = .default, lineNumbers: Bool = false, wideTables: Bool = false,
                            contentSecurityPolicy: String? = nil, appearance: PageAppearance = .system, systemColors: SystemColors? = nil,
                            customCSS: String = "") -> String {
        let classes = [lineNumbers ? "line-numbers" : nil, wideTables ? "wide-tables" : nil].compactMap { $0 }.joined(separator: " ")
        return """
        <!DOCTYPE html>
        <html data-theme="\(theme.rawValue)"\(classes.isEmpty ? "" : " class=\"\(classes)\"")>
        <head>
        \(contentSecurityPolicy.map { "<meta http-equiv=\"Content-Security-Policy\" content=\"\($0)\">\n" } ?? "")<meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <meta name="color-scheme" content="\(appearance == .system ? "light dark" : appearance.rawValue)">
        <title>\(HTMLEscaping.escape(title))</title>
        <style>
        \(Stylesheet.css(for: theme, appearance: appearance, systemColors: systemColors, custom: customCSS))
        </style>
        </head>
        <body>
        <article class="markdown-body">
        \(body)
        </article>
        </body>
        </html>
        """
    }
}
