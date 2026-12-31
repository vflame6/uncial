import Foundation

/// Shared layout and element rules. Every color, font and size comes from a custom property
/// that each theme sets (light values on `:root`, dark ones under `prefers-color-scheme: dark`).
/// The `.hljs-…` rules color highlighted code through the `--code-…` variables, one per
/// `CodeHighlighter.Scope`, which every theme sets to its `SyntaxPalette` values; the `.callout` rules
/// take their colors from `--callout-<role>` variables, one per `Callouts.Role`, set to `CalloutPalette`.
/// The `.code-block` and `.copy-code` rules dress what the app's window adds around a code block with
/// its own script (`PreviewScripts.copyButtons`); no other page has those elements.
/// `@media print` lays the page out for paper (the PDF export, and a browser printing an exported page);
/// WebKit honors `break-inside: avoid` but not `break-after: avoid`, hence `.print-keep`.
/// The `html.wide-tables` rules give a table too wide for the article's column the window's width
/// (`HTMLDocument.wrap(wideTables:)`, which only the app's windows ask for): the table's box, at least
/// the column's, grows by what the window has beyond the article and is set on the column's middle,
/// by whole pixels, so that a table that fits stays where it was and one that does not is centered
/// (the declarations with `round()` follow ones without, for a WebKit that does not know it). With
/// line numbers, whose gutter stands left of the column, the table keeps the column's left edge and
/// takes the room to the window's right.
public enum Stylesheet {
    /// The base sheet followed by the theme's variables and overrides. Fixed to light or dark (the
    /// app's Appearance setting, for Quick Look, whose window the extension cannot set), the sheet names
    /// that one `color-scheme`, so WebKit resolves the system colors and paints the canvas in it, and
    /// every `prefers-color-scheme` block is applied or dropped: that query answers for the window the
    /// page is shown in, and no CSS changes it. With `systemColors` (a page for other browsers) the
    /// WebKit-only system colors become variables with those values (`portable(_:colors:)`). `custom`,
    /// the user's own stylesheet, comes last, so its rules win over the theme's, and goes through the
    /// same two steps: its system colors travel, its light and dark blocks follow a fixed appearance.
    public static func css(for theme: Theme, appearance: PageAppearance = .system, systemColors: SystemColors? = nil, custom: String = "") -> String {
        var css = base + "\n" + themeBlock(for: theme)
        let custom = embeddable(custom)
        if !custom.isEmpty {
            css += "\n" + custom
        }
        if let systemColors {
            css = portable(css, colors: systemColors)
        }
        switch appearance {
        case .system: return css
        case .light: return fixed(css, to: "light")
        case .dark: return fixed(css, to: "dark")
        }
    }

    private static let styleEnd = try! NSRegularExpression(pattern: #"</(?=style)"#, options: .caseInsensitive)

    /// The user's stylesheet as it goes into the page's `<style>` element: nothing for a blank one, and
    /// `</style` spelled `<\/style`, which a CSS string reads the same and the HTML parser does not take
    /// for the element's end.
    static func embeddable(_ custom: String) -> String {
        let trimmed = custom.trimmingCharacters(in: .whitespacesAndNewlines)
        return styleEnd.stringByReplacingMatches(in: trimmed, range: NSRange(location: 0, length: (trimmed as NSString).length), withTemplate: #"<\\/"#)
    }

    private static let systemColor = try! NSRegularExpression(pattern: #"-apple-system-([a-z]+(?:-[a-z]+)*)"#)

    /// Every WebKit system color the sheets name (`text-background`, `label`, …), in order of first use.
    public static let systemColorNames: [String] = namedSystemColors(in: base + "\n" + Theme.allCases.map(themeBlock(for:)).joined(separator: "\n"))

    /// The `-apple-system-<name>` colors `css` names, each once, in order of first use. The font keyword
    /// `-apple-system` (no name after it) is not a color.
    static func namedSystemColors(in css: String) -> [String] {
        let text = css as NSString
        var names: [String] = []
        for match in systemColor.matches(in: css, range: NSRange(location: 0, length: text.length)) {
            let name = text.substring(with: match.range(at: 1))
            if !names.contains(name) { names.append(name) }
        }
        return names
    }

    /// `css` with every `-apple-system-<name>` color `colors` has a light value for replaced by
    /// `var(--system-<name>)`, and those variables declared ahead of it: the light values on `:root`, the
    /// dark ones (the light one where there is none) under `prefers-color-scheme: dark`, which a fixed
    /// appearance applies or drops like the theme's own dark rules. Other browsers drop a declaration
    /// naming a WebKit system color, and the macOS theme names nothing else.
    static func portable(_ css: String, colors: SystemColors) -> String {
        let names = namedSystemColors(in: css).filter { colors.light[$0] != nil }
        guard !names.isEmpty else { return css }
        let text = css as NSString
        var result = css
        for match in systemColor.matches(in: css, range: NSRange(location: 0, length: text.length)).reversed() {
            let name = text.substring(with: match.range(at: 1))
            guard names.contains(name), let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: "var(--system-\(name))")
        }
        let light = names.map { "  --system-\($0): \(colors.light[$0]!);" }.joined(separator: "\n")
        let dark = names.map { "    --system-\($0): \(colors.dark[$0] ?? colors.light[$0]!);" }.joined(separator: "\n")
        return ":root {\n\(light)\n}\n@media (prefers-color-scheme: dark) {\n  :root {\n\(dark)\n  }\n}\n" + result
    }

    /// However it is spaced: the user's stylesheet goes through `fixed(_:to:)` too.
    private static let colorSchemeQuery = try! NSRegularExpression(pattern: #"@media\s*\(\s*prefers-color-scheme\s*:\s*(light|dark)\s*\)\s*\{"#)

    /// `css` with `color-scheme: light dark` narrowed to `scheme` and each `@media (prefers-color-scheme: …)`
    /// block replaced by its rules when it names `scheme`, removed otherwise.
    static func fixed(_ css: String, to scheme: String) -> String {
        var result = css.replacingOccurrences(of: "color-scheme: light dark;", with: "color-scheme: \(scheme);")
        while let match = colorSchemeQuery.firstMatch(in: result, range: NSRange(location: 0, length: (result as NSString).length)) {
            let text = result as NSString
            let rulesStart = NSMaxRange(match.range)
            var depth = 1
            var index = rulesStart
            while index < text.length, depth > 0 {
                switch text.character(at: index) {
                case 0x7B: depth += 1 // "{"
                case 0x7D: depth -= 1 // "}"
                default: break
                }
                index += 1
            }
            let rules = text.substring(with: NSRange(location: rulesStart, length: max(0, index - 1 - rulesStart)))
            let kept = text.substring(with: match.range(at: 1)) == scheme ? rules : ""
            result = text.replacingCharacters(in: NSRange(location: match.range.location, length: index - match.range.location), with: kept)
        }
        return result
    }

    static func themeBlock(for theme: Theme) -> String {
        switch theme {
        case .macOS: macOS
        case .github: github
        case .solarized: solarized
        }
    }

    static let base = #"""
    html, body { margin: 0; padding: 0; background: var(--bg); color: var(--fg); }
    body {
      font-family: var(--font-body);
      font-size: var(--font-size);
      line-height: var(--line-height);
      -webkit-text-size-adjust: 100%;
      word-wrap: break-word;
    }
    .markdown-body { max-width: var(--content-width); margin: 0 auto; padding: 32px 40px 64px; box-sizing: border-box; }
    @media (max-width: 640px) { .markdown-body { padding: 16px; } }
    .markdown-body > :first-child { margin-top: 0; }
    .markdown-body > :last-child { margin-bottom: 0; }
    html.line-numbers .markdown-body { position: relative; padding-left: 4.5em; }
    html.line-numbers .markdown-body [data-line]::before { content: attr(data-line); position: absolute; left: 0; width: 3.5em; text-align: right; font-family: var(--font-mono); font-size: calc(var(--font-size) * .85); line-height: calc(var(--line-height) / .85); color: var(--muted); user-select: none; pointer-events: none; }
    html.line-numbers .markdown-body .line::before { font-size: inherit; line-height: inherit; }
    h1, h2, h3, h4, h5, h6 { margin-top: 24px; margin-bottom: 16px; font-weight: var(--heading-weight); line-height: 1.25; color: var(--heading); }
    h1 { font-size: var(--h1-size); padding-bottom: .3em; border-bottom: var(--h1-border); }
    h2 { font-size: var(--h2-size); padding-bottom: .3em; border-bottom: var(--h2-border); }
    h3 { font-size: var(--h3-size); }
    h4 { font-size: var(--h4-size); }
    h5 { font-size: var(--h5-size); }
    h6 { font-size: var(--h6-size); color: var(--muted); }
    p, blockquote, ul, ol, dl, table, pre, details { margin-top: 0; margin-bottom: 16px; }
    a { color: var(--accent); text-decoration: none; }
    a:hover { text-decoration: underline; }
    img { max-width: 100%; box-sizing: content-box; }
    code, pre, kbd, samp { font-family: var(--font-mono); }
    code { padding: .2em .4em; margin: 0; font-size: 85%; color: var(--code-fg); background: var(--code-bg); border-radius: var(--radius); white-space: break-spaces; }
    pre { padding: 16px; overflow: auto; font-size: 85%; line-height: 1.45; color: var(--code-fg); background: var(--code-bg); border-radius: var(--radius); }
    pre code { padding: 0; margin: 0; font-size: 100%; color: inherit; background: transparent; border: 0; white-space: pre; word-break: normal; }
    .code-block { margin: 0 0 16px; }
    .code-block > pre { margin-bottom: 0; }
    .copy-code-anchor { position: relative; height: 0; }
    .copy-code { position: absolute; top: 6px; right: 6px; z-index: 1; display: inline-flex; padding: 5px; margin: 0; line-height: 0; color: var(--muted); background: var(--bg); border: 1px solid var(--border); border-radius: var(--radius); opacity: 0; transition: opacity .12s; cursor: pointer; -webkit-appearance: none; appearance: none; -webkit-user-select: none; user-select: none; }
    .code-block:hover .copy-code, .copy-code:focus-visible, .copy-code.copied { opacity: 1; }
    .copy-code:hover { color: var(--fg); }
    .copy-code.copied { color: var(--callout-success); }
    .copy-code svg { width: 16px; height: 16px; }
    .hljs-comment, .hljs-quote { color: var(--code-comment); }
    .hljs-keyword, .hljs-doctag, .hljs-template-tag { color: var(--code-keyword); }
    .hljs-string, .hljs-regexp, .hljs-char.escape_, .hljs-code, .hljs-formula { color: var(--code-string); }
    .hljs-number, .hljs-literal, .hljs-symbol, .hljs-bullet { color: var(--code-number); }
    .hljs-type, .hljs-built_in, .hljs-title.class_ { color: var(--code-type); }
    .hljs-title, .hljs-section { color: var(--code-function); }
    .hljs-variable, .hljs-template-variable, .hljs-attr, .hljs-attribute, .hljs-property, .hljs-selector-attr, .hljs-selector-pseudo { color: var(--code-variable); }
    .hljs-meta { color: var(--code-meta); }
    .hljs-name, .hljs-selector-tag, .hljs-selector-id, .hljs-selector-class { color: var(--code-tag); }
    .hljs-subst { color: var(--fg); }
    .hljs-addition { color: var(--code-addition); background: color-mix(in srgb, var(--code-addition) 12%, transparent); }
    .hljs-deletion { color: var(--code-deletion); background: color-mix(in srgb, var(--code-deletion) 12%, transparent); }
    .hljs-emphasis { font-style: italic; }
    .hljs-strong { font-weight: 600; }
    blockquote { margin: 0 0 16px; padding: 0 1em; color: var(--muted); border-left: .25em solid var(--quote-border); }
    blockquote > :first-child { margin-top: 0; }
    blockquote > :last-child { margin-bottom: 0; }
    .callout { --callout-color: var(--callout-note); margin: 0 0 16px; padding: 12px 16px; border-radius: var(--radius); background: color-mix(in srgb, var(--callout-color) 10%, transparent); }
    .callout[data-callout="abstract"], .callout[data-callout="tip"] { --callout-color: var(--callout-tip); }
    .callout[data-callout="success"] { --callout-color: var(--callout-success); }
    .callout[data-callout="question"] { --callout-color: var(--callout-question); }
    .callout[data-callout="warning"] { --callout-color: var(--callout-warning); }
    .callout[data-callout="failure"], .callout[data-callout="danger"], .callout[data-callout="bug"] { --callout-color: var(--callout-danger); }
    .callout[data-callout="example"] { --callout-color: var(--callout-example); }
    .callout[data-callout="quote"] { --callout-color: var(--callout-quote); }
    .callout-title { display: flex; align-items: center; gap: 8px; margin: 0; color: var(--callout-color); font-weight: 600; }
    .callout-icon, .callout-fold { display: inline-flex; flex: none; }
    .callout-icon svg, .callout-fold svg { width: 18px; height: 18px; }
    .callout-fold { opacity: .7; transition: transform .15s; }
    details[open] > .callout-title .callout-fold { transform: rotate(90deg); }
    summary.callout-title { cursor: pointer; list-style: none; }
    summary.callout-title::-webkit-details-marker { display: none; }
    .callout-content { margin-top: 8px; }
    .callout-content > :last-child { margin-bottom: 0; }
    ul, ol { padding-left: 2em; }
    ul ul, ul ol, ol ol, ol ul { margin-top: 0; margin-bottom: 0; }
    li + li { margin-top: .25em; }
    li > p { margin-top: 16px; }
    li:has(> input[type=checkbox]) { list-style: none; margin-left: -1.5em; }
    li > input[type=checkbox] { margin: 0 .4em .25em 0; vertical-align: middle; }
    table { border-spacing: 0; border-collapse: collapse; display: block; width: max-content; max-width: 100%; overflow: auto; }
    table::-webkit-scrollbar { height: 8px; }
    table::-webkit-scrollbar-thumb { background: color-mix(in srgb, var(--fg) 30%, transparent); border-radius: 4px; }
    @media screen {
      html.wide-tables .markdown-body > table { min-width: 100%; max-width: calc(100% + max(0px, 100vw - var(--content-width))); margin-left: 50%; margin-left: round(down, 50%, 1px); transform: translateX(-50%); transform: translateX(round(up, -50%, 1px)); }
      html.wide-tables.line-numbers .markdown-body > table { max-width: calc(100% + max(0px, (100vw - var(--content-width)) / 2)); margin-left: 0; transform: none; }
    }
    th, td { padding: 6px 13px; border: 1px solid var(--border); }
    th { font-weight: 600; }
    tr { background: var(--bg); border-top: 1px solid var(--border-muted); }
    tbody tr:nth-child(2n) { background: var(--row-alt); }
    hr { height: .25em; padding: 0; margin: 24px 0; background: var(--border); border: 0; }
    math { font-family: "STIX Two Math", "Latin Modern Math", STIXGeneral, serif; }
    p.math { margin: 16px 0; }
    figure.mermaid { margin: 16px 0; text-align: center; --diagram-bg: var(--bg); --diagram-fg: var(--fg); --diagram-accent: var(--accent); --diagram-muted: var(--muted); }
    figure.mermaid svg { max-width: 100%; height: auto; }
    figure.mermaid .dark { display: none; }
    @media (prefers-color-scheme: dark) { figure.mermaid .light { display: none; } figure.mermaid .dark { display: block; } }
    details summary { cursor: pointer; font-weight: 600; }
    mark { background: var(--mark); color: inherit; }
    kbd {
      display: inline-block; padding: 3px 5px; font-size: 11px; line-height: 10px; vertical-align: middle;
      background: var(--code-bg); border: 1px solid var(--border); border-radius: var(--radius); box-shadow: inset 0 -1px 0 var(--border);
    }
    sup.footnote-ref { font-size: 75%; }
    a.footnote-backref { font-family: var(--font-mono); text-decoration: none; }
    section.footnotes { margin-top: 32px; padding-top: 8px; font-size: 85%; color: var(--muted); border-top: 1px solid var(--border); }
    section.footnotes p { margin-bottom: 8px; }
    details.front-matter { color: var(--muted); font-size: 85%; }
    details.front-matter table { margin: 8px 0 0; }
    details.front-matter th, details.front-matter td { padding: 4px 10px; border: 1px solid var(--border); text-align: left; vertical-align: top; }
    details.front-matter th { white-space: nowrap; }
    details.front-matter td { white-space: pre-wrap; }
    details.front-matter tr, details.front-matter tbody tr:nth-child(2n) { background: transparent; border-top: 0; }
    details.front-matter pre { margin: 8px 0 0; font-size: 100%; background: transparent; border: 1px dashed var(--border); }
    :target { scroll-margin-top: 16px; }
    @media print {
      .markdown-body { max-width: none; padding: 0; }
      html, body { -webkit-print-color-adjust: exact; print-color-adjust: exact; }
      h1, h2, h3, h4, h5, h6 { break-after: avoid; }
      pre, table, figure, img, .callout, p.math, .print-keep { break-inside: avoid; }
      pre, pre code { white-space: pre-wrap; overflow-wrap: anywhere; }
      table { display: table; width: auto; }
      .copy-code { display: none; }
      .markdown-body > .print-keep:first-child > :first-child { margin-top: 0; }
    }
    """#
}
