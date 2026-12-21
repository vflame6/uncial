/// A document theme: one stylesheet with light and dark variants plus matching editor colors.
public enum Theme: String, CaseIterable, Identifiable, Sendable {
    case macOS = "macos"
    case github
    case solarized

    public static let `default`: Theme = .macOS

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .macOS: "macOS"
        case .github: "GitHub"
        case .solarized: "Solarized"
        }
    }

    /// Editor colors that match the rendered document. nil means the system text colors.
    public var editorPalette: EditorPalette? {
        switch self {
        case .macOS:
            nil
        case .github:
            EditorPalette(
                light: .init(background: 0xFFFFFF, foreground: 0x1F2328, accent: 0x0969DA, muted: 0x59636E, code: 0x953800),
                dark: .init(background: 0x0D1117, foreground: 0xF0F6FC, accent: 0x4493F8, muted: 0x9198A1, code: 0xFFA657)
            )
        case .solarized:
            EditorPalette(
                light: .init(background: 0xFDF6E3, foreground: 0x657B83, accent: 0x268BD2, muted: 0x93A1A1, code: 0x2AA198),
                dark: .init(background: 0x002B36, foreground: 0x839496, accent: 0x268BD2, muted: 0x586E75, code: 0x2AA198)
            )
        }
    }
}

extension Theme {
    /// The page's type scale in CSS pixels at the system size, for an editor that renders Markdown in
    /// place: the body and heading sizes and line heights the theme's stylesheet sets.
    public var typography: PageTypography {
        switch self {
        case .macOS:
            PageTypography(bodySize: 15, lineHeight: 1.5, headingSizes: [26, 22, 17, 15, 13, 13], boldTopHeadings: true,
                           contentWidth: 760, radius: 6, headingTracking: [-0.02, -0.015, -0.01, 0, 0, 0], secondHeadingMarginTop: 32,
                           ruleHeight: 1, quoteBorderWidth: 3, bordersCodeBlocks: true, headerRowBorderWidth: 2, isAntialiased: true)
        case .github:
            PageTypography(bodySize: 16, lineHeight: 1.5, headingSizes: [32, 24, 20, 16, 14, 13.6], boldTopHeadings: false,
                           contentWidth: 860, radius: 6)
        case .solarized:
            PageTypography(bodySize: 16, lineHeight: 1.6, headingSizes: [32, 24, 20, 16, 14, 13.6], boldTopHeadings: false,
                           contentWidth: 820, radius: 4, strongTakesHeadingColor: true)
        }
    }

    /// The page's colors the editor palette does not carry, for an editor that draws the page's look
    /// itself: the values the theme's stylesheet sets. nil for the macOS theme, whose page uses the
    /// system's colors.
    public var pagePalette: PagePalette? {
        switch self {
        case .macOS:
            nil
        case .github:
            PagePalette(
                light: .init(heading: 0x1F2328, border: 0xD1D9E0, borderMuted: 0xD8DEE4, codeBackground: 0xF6F8FA, codeForeground: nil,
                             rowAlt: 0xF6F8FA, quoteBorder: 0xD1D9E0, mark: 0xFFF8C5, markAlpha: 1),
                dark: .init(heading: 0xF0F6FC, border: 0x3D444D, borderMuted: 0x30363D, codeBackground: 0x151B23, codeForeground: nil,
                            rowAlt: 0x151B23, quoteBorder: 0x3D444D, mark: 0x3A2D00, markAlpha: 1)
            )
        case .solarized:
            PagePalette(
                light: .init(heading: 0x586E75, border: 0xEEE8D5, borderMuted: 0xEEE8D5, codeBackground: 0xEEE8D5, codeForeground: 0x586E75,
                             rowAlt: 0xF6EFDC, quoteBorder: 0x93A1A1, mark: 0xB58900, markAlpha: 0.25),
                dark: .init(heading: 0x93A1A1, border: 0x073642, borderMuted: 0x073642, codeBackground: 0x073642, codeForeground: 0x93A1A1,
                            rowAlt: 0x03303C, quoteBorder: 0x586E75, mark: 0xB58900, markAlpha: 0.35)
            )
        }
    }

    /// Colors for highlighted code, the same values the theme's stylesheet sets as `--code-…`
    /// variables: Xcode's for the macOS theme, Primer's for GitHub, the Solarized accents.
    public var syntaxPalette: SyntaxPalette {
        switch self {
        case .macOS:
            SyntaxPalette(
                light: .init(comment: 0x5D6C79, keyword: 0x9B2393, string: 0xC41A16, number: 0x1C00CF, type: 0x3E8087, function: 0x4B21B0,
                             variable: 0x0F68A0, meta: 0x643820, tag: 0x0B4F79, addition: 0x1A7F37, deletion: 0xCF222E),
                dark: .init(comment: 0x6C7986, keyword: 0xFC5FA3, string: 0xFC6A5D, number: 0xD0BF69, type: 0x5DD8FF, function: 0xA167E6,
                            variable: 0x67B7A4, meta: 0xFD8F3F, tag: 0x41A1C0, addition: 0x3FB950, deletion: 0xF85149)
            )
        case .github:
            SyntaxPalette(
                light: .init(comment: 0x59636E, keyword: 0xCF222E, string: 0x0A3069, number: 0x0550AE, type: 0x0550AE, function: 0x8250DF,
                             variable: 0x953800, meta: 0x0550AE, tag: 0x116329, addition: 0x116329, deletion: 0x82071E),
                dark: .init(comment: 0x9198A1, keyword: 0xFF7B72, string: 0xA5D6FF, number: 0x79C0FF, type: 0x79C0FF, function: 0xD2A8FF,
                            variable: 0xFFA657, meta: 0x79C0FF, tag: 0x7EE787, addition: 0x3FB950, deletion: 0xF85149)
            )
        case .solarized:
            SyntaxPalette(
                light: .init(comment: 0x93A1A1, keyword: 0x859900, string: 0x2AA198, number: 0xD33682, type: 0xB58900, function: 0x268BD2,
                             variable: 0x6C71C4, meta: 0xCB4B16, tag: 0x268BD2, addition: 0x859900, deletion: 0xDC322F),
                dark: .init(comment: 0x586E75, keyword: 0x859900, string: 0x2AA198, number: 0xD33682, type: 0xB58900, function: 0x268BD2,
                            variable: 0x6C71C4, meta: 0xCB4B16, tag: 0x268BD2, addition: 0x859900, deletion: 0xDC322F)
            )
        }
    }

    /// Colors for callouts by `Callouts.Role`, the values the theme's stylesheet sets as `--callout-…`
    /// variables; nil for the macOS theme, whose page uses the system colors (tip is system teal).
    public var calloutPalette: CalloutPalette? {
        switch self {
        case .macOS:
            nil
        case .github:
            CalloutPalette(
                light: .init(note: 0x0969DA, tip: 0x0D8F87, success: 0x1A7F37, question: 0x9A6700, warning: 0xBC4C00, danger: 0xCF222E, example: 0x8250DF, quote: 0x59636E),
                dark: .init(note: 0x4493F8, tip: 0x39C5BB, success: 0x3FB950, question: 0xD29922, warning: 0xDB6D28, danger: 0xF85149, example: 0xAB7DF8, quote: 0x9198A1)
            )
        case .solarized:
            CalloutPalette(
                light: .init(note: 0x268BD2, tip: 0x2AA198, success: 0x859900, question: 0xB58900, warning: 0xCB4B16, danger: 0xDC322F, example: 0x6C71C4, quote: 0x586E75),
                dark: .init(note: 0x268BD2, tip: 0x2AA198, success: 0x859900, question: 0xB58900, warning: 0xCB4B16, danger: 0xDC322F, example: 0x6C71C4, quote: 0x93A1A1)
            )
        }
    }

    /// Concrete colors for diagrams whose renderer bakes colors in (mermaid.js): the theme's page
    /// colors, with fixed stand-ins for the macOS theme's system colors.
    public var diagramPalette: DiagramPalette {
        switch self {
        case .macOS:
            return DiagramPalette(
                light: .init(background: 0xFFFFFF, foreground: 0x1D1D1F, accent: 0x007AFF, muted: 0x86868B),
                dark: .init(background: 0x1E1E1E, foreground: 0xF5F5F7, accent: 0x0A84FF, muted: 0x98989D)
            )
        case .github, .solarized:
            let palette = editorPalette!
            return DiagramPalette(
                light: .init(background: palette.light.background, foreground: palette.light.foreground, accent: palette.light.accent, muted: palette.light.muted),
                dark: .init(background: palette.dark.background, foreground: palette.dark.foreground, accent: palette.dark.accent, muted: palette.dark.muted)
            )
        }
    }
}

/// Colors as 0xRRGGBB for a renderer that cannot read CSS, one set per appearance.
public struct DiagramPalette: Equatable, Sendable {
    public struct Colors: Equatable, Sendable {
        public let background: UInt32
        public let foreground: UInt32
        public let accent: UInt32
        public let muted: UInt32

        public init(background: UInt32, foreground: UInt32, accent: UInt32, muted: UInt32) {
            self.background = background
            self.foreground = foreground
            self.accent = accent
            self.muted = muted
        }
    }

    public let light: Colors
    public let dark: Colors

    public init(light: Colors, dark: Colors) {
        self.light = light
        self.dark = dark
    }
}

/// A theme's type scale as the stylesheet sets it, in CSS pixels at the system size: what an editor
/// that renders Markdown in place needs to match the page. Foundation-only.
public struct PageTypography: Equatable, Sendable {
    /// `--font-size`.
    public let bodySize: Double
    /// `--line-height`, a multiple of the body size.
    public let lineHeight: Double
    /// `--h1-size` … `--h6-size`.
    public let headingSizes: [Double]
    /// Whether h1 and h2 are bold (700) rather than semibold (600).
    public let boldTopHeadings: Bool
    /// `--content-width`: the widest the article gets, its padding included.
    public let contentWidth: Double
    /// `--radius`: the corners of code, code blocks and callouts.
    public let radius: Double
    /// `letter-spacing` of h1 … h6, in em of the heading's size.
    public let headingTracking: [Double]
    /// `margin-top` of an h2 (the base sheet's is `headingMarginTop`, for every level).
    public let secondHeadingMarginTop: Double
    /// The height of an `hr`.
    public let ruleHeight: Double
    /// `border-left-width` of a blockquote.
    public let quoteBorderWidth: Double
    /// Whether a code block has a 1 px border in `--border-muted`.
    public let bordersCodeBlocks: Bool
    /// `border-bottom-width` of a table's header cells.
    public let headerRowBorderWidth: Double
    /// Whether `strong` text takes `--heading`'s color.
    public let strongTakesHeadingColor: Bool
    /// Whether the body has `-webkit-font-smoothing: antialiased`.
    public let isAntialiased: Bool
    /// The base sheet's line height for headings and for code blocks, and code's size relative to its text.
    public static let headingLineHeight = 1.25
    public static let codeLineHeight = 1.45
    public static let codeScale = 0.85
    /// The base sheet's measures in CSS pixels: the article's padding (and what it is in a view at most
    /// `narrowWidth` wide), the margin under a block and above a heading or around a rule, a list's and
    /// a quote's indentation in em, the room between list items in em, the padding of a code block, of
    /// inline code in em, of a table cell and of a callout, the room above a callout's content, the
    /// padding above an h1's or h2's divider in em, the left padding that holds the line numbers in em.
    public static let pagePadding = 40.0
    public static let pagePaddingTop = 32.0
    public static let pagePaddingBottom = 64.0
    public static let narrowWidth = 640.0
    public static let narrowPadding = 16.0
    public static let blockMargin = 16.0
    public static let headingMarginTop = 24.0
    public static let ruleMargin = 24.0
    public static let listIndent = 2.0
    public static let listItemGap = 0.25
    public static let quotePadding = 1.0
    public static let codeBlockPadding = 16.0
    public static let codePaddingHorizontal = 0.4
    public static let codePaddingVertical = 0.2
    public static let cellPaddingHorizontal = 13.0
    public static let cellPaddingVertical = 6.0
    public static let calloutPaddingHorizontal = 16.0
    public static let calloutPaddingVertical = 12.0
    public static let calloutContentMargin = 8.0
    public static let calloutTitleGap = 8.0
    public static let headingDividerPadding = 0.3
    public static let lineNumberGutter = 4.5
    public static let lineNumberWidth = 3.5
    /// The height of the scroll bar under a table too wide for the page, which scrolls in a box of its
    /// own; the bar's thumb is the text's color at `tableScrollbarOpacity`.
    public static let tableScrollbar = 8.0
    public static let tableScrollbarOpacity = 0.3
    /// The footnotes at the page's end: the room above them, the room between their rule and the
    /// first one (the section's padding and the 16 px above a list item's paragraph), their size
    /// against the body's, and a reference's against the text it stands in.
    /// The folded front matter's size against the body's.
    public static let frontMatterScale = 0.85
    public static let footnotesMarginTop = 32.0
    public static let footnotesPaddingTop = 8.0
    public static let footnoteScale = 0.85
    public static let footnoteReferenceScale = 0.75

    public init(bodySize: Double, lineHeight: Double, headingSizes: [Double], boldTopHeadings: Bool, contentWidth: Double, radius: Double,
                headingTracking: [Double] = [0, 0, 0, 0, 0, 0], secondHeadingMarginTop: Double = PageTypography.headingMarginTop,
                ruleHeight: Double? = nil, quoteBorderWidth: Double? = nil, bordersCodeBlocks: Bool = false, headerRowBorderWidth: Double = 1,
                strongTakesHeadingColor: Bool = false, isAntialiased: Bool = false) {
        self.bodySize = bodySize
        self.lineHeight = lineHeight
        self.headingSizes = headingSizes
        self.boldTopHeadings = boldTopHeadings
        self.contentWidth = contentWidth
        self.radius = radius
        self.headingTracking = headingTracking
        self.secondHeadingMarginTop = secondHeadingMarginTop
        // The base sheet gives both in em of the body: `hr { height: .25em }`, `border-left: .25em solid`.
        self.ruleHeight = ruleHeight ?? bodySize * 0.25
        self.quoteBorderWidth = quoteBorderWidth ?? bodySize * 0.25
        self.bordersCodeBlocks = bordersCodeBlocks
        self.headerRowBorderWidth = headerRowBorderWidth
        self.strongTakesHeadingColor = strongTakesHeadingColor
        self.isAntialiased = isAntialiased
    }
}

/// The page's colors beyond `EditorPalette`'s as 0xRRGGBB, one set per appearance: `--heading`,
/// `--border`, `--border-muted`, `--code-bg`, `--code-fg` (nil for `currentColor`), `--row-alt`,
/// `--quote-border` and `--mark` with its alpha.
public struct PagePalette: Equatable, Sendable {
    public struct Colors: Equatable, Sendable {
        public let heading: UInt32
        public let border: UInt32
        public let borderMuted: UInt32
        public let codeBackground: UInt32
        public let codeForeground: UInt32?
        public let rowAlt: UInt32
        public let quoteBorder: UInt32
        public let mark: UInt32
        public let markAlpha: Double

        public init(heading: UInt32, border: UInt32, borderMuted: UInt32, codeBackground: UInt32, codeForeground: UInt32?, rowAlt: UInt32,
                    quoteBorder: UInt32, mark: UInt32, markAlpha: Double) {
            self.heading = heading
            self.border = border
            self.borderMuted = borderMuted
            self.codeBackground = codeBackground
            self.codeForeground = codeForeground
            self.rowAlt = rowAlt
            self.quoteBorder = quoteBorder
            self.mark = mark
            self.markAlpha = markAlpha
        }
    }

    public let light: Colors
    public let dark: Colors

    public init(light: Colors, dark: Colors) {
        self.light = light
        self.dark = dark
    }
}

/// Colors for callouts as 0xRRGGBB, one set per appearance, one per `Callouts.Role`.
public struct CalloutPalette: Equatable, Sendable {
    public struct Colors: Equatable, Sendable {
        public let note: UInt32
        public let tip: UInt32
        public let success: UInt32
        public let question: UInt32
        public let warning: UInt32
        public let danger: UInt32
        public let example: UInt32
        public let quote: UInt32

        public init(note: UInt32, tip: UInt32, success: UInt32, question: UInt32, warning: UInt32, danger: UInt32, example: UInt32, quote: UInt32) {
            self.note = note
            self.tip = tip
            self.success = success
            self.question = question
            self.warning = warning
            self.danger = danger
            self.example = example
            self.quote = quote
        }

        public func color(for role: Callouts.Role) -> UInt32 {
            switch role {
            case .note: note
            case .tip: tip
            case .success: success
            case .question: question
            case .warning: warning
            case .danger: danger
            case .example: example
            case .quote: quote
            }
        }
    }

    public let light: Colors
    public let dark: Colors

    public init(light: Colors, dark: Colors) {
        self.light = light
        self.dark = dark
    }
}

/// Colors for highlighted code as 0xRRGGBB, one set per appearance, one per `CodeHighlighter.Scope`.
public struct SyntaxPalette: Equatable, Sendable {
    public struct Colors: Equatable, Sendable {
        public let comment: UInt32
        public let keyword: UInt32
        public let string: UInt32
        public let number: UInt32
        public let type: UInt32
        public let function: UInt32
        public let variable: UInt32
        public let meta: UInt32
        public let tag: UInt32
        public let addition: UInt32
        public let deletion: UInt32

        public init(comment: UInt32, keyword: UInt32, string: UInt32, number: UInt32, type: UInt32, function: UInt32,
                    variable: UInt32, meta: UInt32, tag: UInt32, addition: UInt32, deletion: UInt32) {
            self.comment = comment
            self.keyword = keyword
            self.string = string
            self.number = number
            self.type = type
            self.function = function
            self.variable = variable
            self.meta = meta
            self.tag = tag
            self.addition = addition
            self.deletion = deletion
        }

        public func color(for scope: CodeHighlighter.Scope) -> UInt32 {
            switch scope {
            case .comment: comment
            case .keyword: keyword
            case .string: string
            case .number: number
            case .type: type
            case .function: function
            case .variable: variable
            case .meta: meta
            case .tag: tag
            case .addition: addition
            case .deletion: deletion
            }
        }
    }

    public let light: Colors
    public let dark: Colors

    public init(light: Colors, dark: Colors) {
        self.light = light
        self.dark = dark
    }
}

/// Editor colors as 0xRRGGBB. Foundation-only so the Quick Look extension can link UncialCore.
public struct EditorPalette: Equatable, Sendable {
    /// Roles: `accent` for links, list markers and headings; `muted` for quotes, rules and URLs;
    /// `code` for inline and fenced code.
    public struct Colors: Equatable, Sendable {
        public let background: UInt32
        public let foreground: UInt32
        public let accent: UInt32
        public let muted: UInt32
        public let code: UInt32

        public init(background: UInt32, foreground: UInt32, accent: UInt32, muted: UInt32, code: UInt32) {
            self.background = background
            self.foreground = foreground
            self.accent = accent
            self.muted = muted
            self.code = code
        }
    }

    public let light: Colors
    public let dark: Colors

    public init(light: Colors, dark: Colors) {
        self.light = light
        self.dark = dark
    }
}
