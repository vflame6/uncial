import AppKit
import UncialCore

/// Fonts and colors for the editor. The source look is SF Mono with the theme's palette (or the
/// system colors); the rendered look, which Live Preview gives every line but the caret's, follows
/// the theme's page: the system font at the page's body and heading sizes and line heights.
nonisolated struct EditorStyle {
    let theme: Theme
    let background: NSColor
    let foreground: NSColor
    let accent: NSColor
    let muted: NSColor
    let code: NSColor
    /// The theme's colors for highlighted code, per `CodeHighlighter.Scope`.
    let syntax: SyntaxPalette.Colors
    let regular: NSFont
    let bold: NSFont
    let italic: NSFont
    /// Body size in points of the mono font; everything else scales from it (13 is the system size).
    let size: CGFloat
    /// Whether the colors are the dark variant.
    let isDark: Bool
    /// The page's type scale the rendered look follows.
    let typography: PageTypography
    /// The rendered look's text font: the system font at the theme's body size, scaled like the mono font.
    let body: NSFont
    /// The rendered look's colors: the page's own.
    let page: PageColors
    /// The page's accent as the appearance draws it, for what is drawn into a picture of text (a
    /// footnote's number): resolved here, on the main thread, where an appearance can be asked.
    let resolvedAccent: NSColor

    /// The colors of the rendered page, by the stylesheet's variable: `--fg`, `--heading`, `--muted`,
    /// `--accent`, `--border`, `--border-muted`, `--code-bg`, `--code-fg` (nil where the sheet says
    /// `currentColor`), `--row-alt`, `--quote-border` and `--mark`. The macOS theme's are the system
    /// colors its sheet names (`SystemColorResolver`), which follow the appearance on their own.
    struct PageColors {
        let foreground: NSColor
        let heading: NSColor
        let muted: NSColor
        let accent: NSColor
        let border: NSColor
        let borderMuted: NSColor
        let codeBackground: NSColor
        let codeForeground: NSColor?
        let rowAlt: NSColor
        let quoteBorder: NSColor
        let mark: NSColor
        /// `strong` text's color where the theme gives it one.
        let strong: NSColor?
    }

    @MainActor init(theme: Theme, isDark: Bool, size: CGFloat = 13) {
        self.theme = theme
        self.size = size
        self.isDark = isDark
        typography = theme.typography
        let syntaxPalette = theme.syntaxPalette
        syntax = isDark ? syntaxPalette.dark : syntaxPalette.light
        let colors = theme.editorPalette.map { isDark ? $0.dark : $0.light }
        background = colors.map { NSColor(rgb: $0.background) } ?? .textBackgroundColor
        foreground = colors.map { NSColor(rgb: $0.foreground) } ?? .textColor
        accent = colors.map { NSColor(rgb: $0.accent) } ?? .linkColor
        muted = colors.map { NSColor(rgb: $0.muted) } ?? .secondaryLabelColor
        code = colors.map { NSColor(rgb: $0.code) } ?? .systemTeal
        regular = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        bold = NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        italic = NSFontManager.shared.convert(regular, toHaveTrait: .italicFontMask)
        body = NSFont.systemFont(ofSize: CGFloat(typography.bodySize) * size / 13)
        if let colors, let palette = theme.pagePalette.map({ isDark ? $0.dark : $0.light }) {
            let heading = NSColor(rgb: palette.heading)
            page = PageColors(foreground: NSColor(rgb: colors.foreground), heading: heading, muted: NSColor(rgb: colors.muted),
                              accent: NSColor(rgb: colors.accent), border: NSColor(rgb: palette.border), borderMuted: NSColor(rgb: palette.borderMuted),
                              codeBackground: NSColor(rgb: palette.codeBackground), codeForeground: palette.codeForeground.map { NSColor(rgb: $0) },
                              rowAlt: NSColor(rgb: palette.rowAlt), quoteBorder: NSColor(rgb: palette.quoteBorder),
                              mark: NSColor(rgb: palette.mark).withAlphaComponent(CGFloat(palette.markAlpha)),
                              strong: typography.strongTakesHeadingColor ? heading : nil)
        } else {
            // `--code-bg: color-mix(in srgb, -apple-system-label 6%, transparent)`, 10% when dark: the
            // label's own alpha times that share.
            let label = Self.resolved(.labelColor, isDark: isDark)
            page = PageColors(foreground: .labelColor, heading: .labelColor, muted: .secondaryLabelColor, accent: .systemBlue,
                              border: .separatorColor, borderMuted: .gridColor,
                              codeBackground: label.withAlphaComponent(label.alphaComponent * (isDark ? 0.10 : 0.06)), codeForeground: nil,
                              rowAlt: NSColor.alternatingContentBackgroundColors[1], quoteBorder: .quaternaryLabelColor, mark: .findHighlightColor,
                              strong: nil)
        }
        resolvedAccent = Self.resolved(page.accent, isDark: isDark)
    }

    /// `color` as the appearance draws it, in sRGB.
    @MainActor static func resolved(_ color: NSColor, isDark: Bool) -> NSColor {
        var resolved = color
        NSAppearance(named: isDark ? .darkAqua : .aqua)?.performAsCurrentDrawingAppearance {
            resolved = color.usingColorSpace(.sRGB) ?? color
        }
        return resolved
    }

    var scale: CGFloat { size / 13 }

    func color(for scope: CodeHighlighter.Scope) -> NSColor {
        NSColor(rgb: syntax.color(for: scope))
    }

    var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: regular, .foregroundColor: foreground]
    }

    func attributes(for kind: MarkdownHighlighter.Kind) -> [NSAttributedString.Key: Any] {
        switch kind {
        case .heading: [.font: bold, .foregroundColor: accent]
        case .strong: [.font: bold]
        case .emphasis: [.font: italic]
        case .strikethrough: [.strikethroughStyle: NSUnderlineStyle.single.rawValue]
        case .inlineCode, .codeBlock, .math: [.foregroundColor: code]
        case .link, .listMarker: [.foregroundColor: accent]
        case .url, .quote, .rule, .frontMatter, .table, .html: [.foregroundColor: muted]
        case .callout: [.font: bold, .foregroundColor: accent]
        }
    }

    /// The theme's callout color for a role: the palette's, or the system color for the macOS theme
    /// (whose page uses the same `-apple-system-…` keywords; tip is system teal).
    func calloutColor(for role: Callouts.Role) -> NSColor {
        if let palette = theme.calloutPalette {
            return NSColor(rgb: (isDark ? palette.dark : palette.light).color(for: role))
        }
        switch role {
        case .note: return .systemBlue
        case .tip: return .systemTeal
        case .success: return .systemGreen
        case .question, .warning: return .systemOrange
        case .danger: return .systemRed
        case .example: return .systemPurple
        case .quote: return .systemGray
        }
    }

    /// A callout's title in the rendered look: the body font, semibold, like the page's 600.
    var calloutTitleFont: NSFont {
        NSFont.systemFont(ofSize: body.pointSize, weight: .semibold)
    }

    // MARK: Rendered look

    /// The rendered look's base: body font, text color, the page's line height.
    var renderedAttributes: [NSAttributedString.Key: Any] {
        [.font: body, .foregroundColor: page.foreground, .paragraphStyle: paragraphStyle(for: body, lineHeight: typography.lineHeight).copy() as! NSParagraphStyle]
    }

    /// A heading in the rendered look: the theme's size, semibold, bold for h1 and h2 where the page has them bold.
    func heading(level: Int) -> NSFont {
        let index = max(1, min(level, 6)) - 1
        let weight: NSFont.Weight = typography.boldTopHeadings && index < 2 ? .bold : .semibold
        return NSFont.systemFont(ofSize: CGFloat(typography.headingSizes[index]) * scale, weight: weight)
    }

    /// Code inside rendered text: the mono font at 85% of the font it sits in, like the page's `code`.
    func codeFont(within font: NSFont) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: font.pointSize * CGFloat(PageTypography.codeScale), weight: .regular)
    }

    /// `lineHeightMultiple` that gives `font` a line height of `lineHeight` times its size, as CSS
    /// would: the factor applies to the layout manager's default line height for the font.
    func lineHeightMultiple(for font: NSFont, lineHeight: Double) -> CGFloat {
        let natural = Self.naturalLineHeight(of: font)
        return natural > 0 ? font.pointSize * CGFloat(lineHeight) / natural : 1
    }

    /// The line height the text system gives `font` by itself, asked once per font: a pass may be
    /// worked out away from the main thread, and the layout manager that says it is one for all.
    private static func naturalLineHeight(of font: NSFont) -> CGFloat {
        measuring.withLock {
            if let height = naturalHeights[font] { return height }
            let height = measure.defaultLineHeight(for: font)
            if naturalHeights.count > 512 { naturalHeights.removeAll() }
            naturalHeights[font] = height
            return height
        }
    }

    nonisolated(unsafe) private static let measure = NSLayoutManager()
    nonisolated(unsafe) private static var naturalHeights: [NSFont: CGFloat] = [:]
    private static let measuring = NSLock()

    /// The line box CSS gives a line set in `font` with a `line-height` of `lineHeight`: that many
    /// times the font's size, with the font's ascent and descent centered in it (CoreText's, which
    /// WebKit takes as they are: measured 2026-12-11, a 15 px body line's baseline is 16.91 px under
    /// its top, a 22 px bold heading's 22.06).
    func pageLine(for font: NSFont, lineHeight: Double) -> PageLine {
        let height = font.pointSize * CGFloat(lineHeight)
        let ascent = CTFontGetAscent(font)
        return PageLine(height: height, baseline: (height - ascent - CTFontGetDescent(font)) / 2 + ascent)
    }

    /// The caret's line in Live Preview: the source font centered in a line box `height` tall.
    func revealedLine(height: CGFloat) -> PageLine {
        let ascent = CTFontGetAscent(regular)
        return PageLine(height: height, baseline: (height - ascent - CTFontGetDescent(regular)) / 2 + ascent)
    }

    /// The line height the text system gives `font` by itself.
    func naturalLineHeight(of font: NSFont) -> CGFloat {
        Self.naturalLineHeight(of: font)
    }

    /// The caret's lines in Live Preview: the source font at the page's line height, the text centered
    /// in its line (half the extra room above it through `lineHeightMultiple`, half below through
    /// `lineSpacing`), so a revealed paragraph that wraps or a revealed block keeps the page's rhythm.
    func revealedParagraphStyle() -> NSMutableParagraphStyle {
        let natural = Self.naturalLineHeight(of: regular)
        let half = max(0, regular.pointSize * CGFloat(typography.lineHeight) - natural) / 2
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = natural > 0 ? (natural + half) / natural : 1
        style.lineSpacing = half
        return style
    }

    func paragraphStyle(for font: NSFont, lineHeight: Double) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineHeightMultiple = lineHeightMultiple(for: font, lineHeight: lineHeight)
        return style
    }

    /// `<sup>` and `<sub>` text inside rendered text: the font it stands in at `font-size: smaller`,
    /// which WebKit takes as that size over 1.2.
    func scriptFont(within font: NSFont) -> NSFont {
        font.withSize(font.pointSize / 1.2)
    }

    /// How far above the baseline of the text it stands in the page sets `vertical-align: super` text
    /// (WebKit: a third of that text's size and a pixel), or, negative, how far under it `sub` text (a
    /// fifth and a pixel). A footnote's number is raised the same way.
    func scriptShift(within font: NSFont, lowered: Bool = false) -> CGFloat {
        let pixels = font.pointSize / scale
        return lowered ? -(pixels / 5 + 1) * scale : (pixels / 3 + 1) * scale
    }
}

nonisolated extension NSColor {
    convenience init(rgb: UInt32) {
        self.init(
            srgbRed: CGFloat((rgb >> 16) & 0xFF) / 255,
            green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255,
            alpha: 1
        )
    }
}
