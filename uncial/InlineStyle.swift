import AppKit
import UncialCore

nonisolated extension NSAttributedString.Key {
    /// A `BlockDecoration` drawn by `InlineLayoutManager` behind a paragraph: the bars of the quotes and
    /// the boxes of the callouts around it, and its own box (code), rule or heading divider.
    static let blockDecoration = NSAttributedString.Key("uncialBlockDecoration")
    /// A `PageLine` on every character of a paragraph: the line box the page's CSS gives its lines.
    /// `ThemedTextView` lays lines out by it.
    static let pageLine = NSAttributedString.Key("uncialPageLine")
    /// A `BlockGap` on a paragraph's line break: the room the page leaves under its last line.
    static let blockGap = NSAttributedString.Key("uncialBlockGap")
    /// Room above a paragraph's first line, inside its decoration (a callout's padding), as a number on
    /// the paragraph's first character that shows.
    static let spaceAbove = NSAttributedString.Key("uncialSpaceAbove")
    /// A `ListMarker` on an item's first line: `InlineLayoutManager` draws the bullet, number or
    /// checkbox where the page has it, left of the text.
    static let listMarker = NSAttributedString.Key("uncialListMarker")
    /// `true` on an inline code span with its backticks: `InlineLayoutManager` draws the page's rounded
    /// box behind it.
    static let codeBox = NSAttributedString.Key("uncialCodeBox")
    /// A width on a character laid out as that much blank room: the backtick that stands for an inline
    /// code box's padding.
    static let spacer = NSAttributedString.Key("uncialSpacer")
    /// An `InlineImage` on the line break of a revealed paragraph: its picture, drawn under its source.
    static let inlineImage = NSAttributedString.Key("uncialInlineImage")
    /// A `MathPicture` on the one character that stands for a picture drawn in the text: a formula, an
    /// image, a table or a diagram.
    static let mathPicture = NSAttributedString.Key("uncialMathPicture")
    /// A `CalloutTitle` on a callout's first line: `InlineLayoutManager` draws the icon before it.
    static let calloutTitle = NSAttributedString.Key("uncialCalloutTitle")
    /// `true` on the characters whose glyphs `ThemedTextView` hides (a marker outside the revealed
    /// lines). It draws nothing and tells the glyphs what to do: attributes move with the text when it
    /// is edited, where an index of the text's positions is that of the text before the edit until the
    /// next styling pass, and a pass sees where they changed.
    static let hiddenMarker = NSAttributedString.Key("uncialHiddenMarker")
    /// `true` on a hidden line break that stays a line break, in a line of no height: one inside a long
    /// stretch of hidden text (a big table under its picture). TextKit lays hidden glyphs out at the end
    /// of the line before them, line breaks and all, and gives up on a line that holds too many: past
    /// some 24,000 of them, across line breaks, it leaves the rest of the text without a layout, and
    /// nothing from there on is drawn.
    static let hiddenBreak = NSAttributedString.Key("uncialHiddenBreak")
    /// A `LineReach` on text that stands above or under its line's baseline (`<sup>`, `<sub>`, a
    /// footnote's number): how far its own line box reaches, which the line grows to hold, as the
    /// page's does.
    static let lineReach = NSAttributedString.Key("uncialLineReach")
    /// A `LineNumber` on a paragraph the page numbers in its gutter (Show Line Numbers):
    /// `InlineLayoutManager` draws it left of the column.
    static let lineNumber = NSAttributedString.Key("uncialLineNumber")
    /// A `TrailingText` on a paragraph: what the page puts after its last word that the source does
    /// not hold, a footnote's ↩.
    static let trailingText = NSAttributedString.Key("uncialTrailingText")
}

/// How far the line box of raised or lowered text reaches above the baseline of the line it stands in,
/// and under it.
nonisolated final class LineReach: NSObject, @unchecked Sendable {
    let above: CGFloat
    let below: CGFloat

    init(above: CGFloat, below: CGFloat) {
        self.above = above
        self.below = below
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? LineReach else { return false }
        return above == other.above && below == other.below
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(above)
        hasher.combine(below)
        return hasher.finalize()
    }
}

/// The number the page shows in its gutter for a block, in a line of the body's height that starts
/// with the block's first line (`line`) or, for a block with room of its own above its text, at the
/// top of that room (`top`: a callout, whose number stands beside its box's upper edge). A code line's
/// and a revealed line's stand on their text's baseline. The number has its block's weight, as the
/// page's has (it is the block's `::before`): a heading's is as heavy as the heading.
nonisolated final class LineNumber: NSObject, @unchecked Sendable {
    enum Place: Equatable {
        case line, top, baseline
    }

    let number: Int
    let place: Place
    let weight: NSFont.Weight

    init(_ number: Int, place: Place = .line, weight: NSFont.Weight = .regular) {
        self.number = number
        self.place = place
        self.weight = weight
    }

    convenience init(_ number: Int, onBaseline: Bool) {
        self.init(number, place: onBaseline ? .baseline : .line)
    }

    var onBaseline: Bool { place == .baseline }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? LineNumber else { return false }
        return number == other.number && place == other.place && weight == other.weight
    }

    override var hash: Int { number }
}

/// Text drawn after a paragraph's last word, a space away: a footnote's ↩, once for every reference
/// to the footnote, each one after the first with its number raised behind it (↩ ↩²), as the page
/// has them.
nonisolated final class TrailingText: NSObject, @unchecked Sendable {
    let text: String
    let font: NSFont
    let color: NSColor
    let repeats: Int

    init(_ text: String, font: NSFont, color: NSColor, repeats: Int = 1) {
        self.text = text
        self.font = font
        self.color = color
        self.repeats = max(1, repeats)
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? TrailingText else { return false }
        return text == other.text && font == other.font && color == other.color && repeats == other.repeats
    }

    override var hash: Int { text.hashValue }
}

/// A callout's first line: the type it is drawn as, where its content starts from the column's left
/// edge (the icon sits there) and, when the line names no title, the title to draw after the icon.
nonisolated final class CalloutTitle: NSObject, @unchecked Sendable {
    let type: String
    let x: CGFloat
    let defaultTitle: String?
    /// For a callout that folds: whether it is open. The page draws a chevron after its title.
    let isOpen: Bool?

    init(type: String, x: CGFloat, defaultTitle: String?, isOpen: Bool? = nil) {
        self.type = type
        self.x = x
        self.defaultTitle = defaultTitle
        self.isOpen = isOpen
    }

    /// By value, as for the pictures below: every styling pass makes these anew, and the ones of a
    /// pass that changes nothing must equal the ones in the text.
    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? CalloutTitle else { return false }
        return type == other.type && x == other.x && defaultTitle == other.defaultTitle && isOpen == other.isOpen
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(type)
        hasher.combine(x)
        hasher.combine(defaultTitle)
        return hasher.finalize()
    }
}

/// The line box CSS gives a line of a block: `height` is the block's `line-height`, `baseline` how far
/// under the box's top the text stands (half the leading plus the font's ascent). A line with nothing
/// to show has no height: a blank line, a line whose text is all markers.
nonisolated final class PageLine: NSObject, @unchecked Sendable {
    let height: CGFloat
    let baseline: CGFloat

    static let collapsed = PageLine(height: 0, baseline: 0)

    init(height: CGFloat, baseline: CGFloat) {
        self.height = height
        self.baseline = baseline
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? PageLine else { return false }
        return height == other.height && baseline == other.baseline
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(height)
        hasher.combine(baseline)
        return hasher.finalize()
    }
}

/// The room under a block's last line: `inside` belongs to the block (a callout's padding, the room
/// above a heading's divider) and is painted with its decoration, `outside` is the page's margin to
/// the next block, painted only by the first `shared` levels of the decoration, the quotes and
/// callouts the next block is in too.
nonisolated final class BlockGap: NSObject, @unchecked Sendable {
    let inside: CGFloat
    let outside: CGFloat
    let shared: Int
    /// How far under the line box each level of the decoration reaches where that is not all of
    /// `inside`: a callout that ends in another one stops short of the outer one's padding.
    let reaches: [CGFloat]

    init(inside: CGFloat, outside: CGFloat, shared: Int, reaches: [CGFloat] = []) {
        self.inside = inside
        self.outside = outside
        self.shared = shared
        self.reaches = reaches
    }

    var height: CGFloat { inside + outside }

    /// How far under the line box level `index` of the decoration is painted, the margin aside.
    func reach(of index: Int) -> CGFloat {
        reaches.indices.contains(index) ? reaches[index] : inside
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? BlockGap else { return false }
        return inside == other.inside && outside == other.outside && shared == other.shared && reaches == other.reaches
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(inside)
        hasher.combine(outside)
        hasher.combine(shared)
        return hasher.finalize()
    }
}

/// What is painted behind a paragraph. `levels` are the quotes and callouts around it, outermost
/// first, each at `x` from the column's left edge (a callout's box also ends `right` short of the
/// column's right edge); `box` is the paragraph's own: a code block's box, a rule, the divider under
/// an h1 or h2, the rule over the footnotes.
nonisolated final class BlockDecoration: NSObject, @unchecked Sendable {
    enum Level: Hashable {
        case quote(x: CGFloat)
        case callout(type: String, x: CGFloat, right: CGFloat)
    }

    enum Box: Hashable {
        case none
        case code(x: CGFloat, right: CGFloat)
        case rule(x: CGFloat, right: CGFloat)
        case divider(x: CGFloat, right: CGFloat)
        /// A hairline at the top of the room above the paragraph: the rule over the footnotes.
        case overline(x: CGFloat, right: CGFloat)
    }

    let levels: [Level]
    let box: Box
    /// Worked out once: an attributed string asks for the hash of every attribute of every run it is
    /// given, and this one described `box` as a string each time (a quarter of a keystroke's pass in a
    /// text with code and quotes).
    private let hashed: Int

    init(levels: [Level], box: Box) {
        self.levels = levels
        self.box = box
        var hasher = Hasher()
        hasher.combine(levels)
        hasher.combine(box)
        hashed = hasher.finalize()
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? BlockDecoration else { return false }
        return other === self || (hashed == other.hashed && levels == other.levels && box == other.box)
    }

    override var hash: Int { hashed }
}

/// A list item's marker as the page draws it, left of the item's text, which starts `x` from the
/// column's left edge. A task's checkbox stands for the `[ ]` that is `boxOffset` characters into the line.
/// The marker is set in the body's font times `scale` (a footnote's number is smaller) and in `color`,
/// the item's own whatever its first word looks like; nil is the text color.
nonisolated final class ListMarker: NSObject, @unchecked Sendable {
    enum Kind: Equatable {
        case disc, circle, square
        case number(String)
        case task(checked: Bool)
    }

    let kind: Kind
    let x: CGFloat
    let boxOffset: Int?
    let scale: CGFloat
    let color: NSColor?

    init(kind: Kind, x: CGFloat, boxOffset: Int? = nil, scale: CGFloat = 1, color: NSColor? = nil) {
        self.kind = kind
        self.x = x
        self.boxOffset = boxOffset
        self.scale = scale
        self.color = color
    }

    /// The same marker in `color`.
    func colored(_ color: NSColor?) -> ListMarker {
        ListMarker(kind: kind, x: x, boxOffset: boxOffset, scale: scale, color: color)
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? ListMarker else { return false }
        return kind == other.kind && x == other.x && boxOffset == other.boxOffset && scale == other.scale && color == other.color
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(x)
        hasher.combine(boxOffset)
        return hasher.finalize()
    }
}

/// A loaded image and the size it is drawn at under its paragraph.
nonisolated final class InlineImage: NSObject, @unchecked Sendable {
    let image: NSImage
    let size: NSSize

    init(image: NSImage, size: NSSize) {
        self.image = image
        self.size = size
    }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? InlineImage else { return false }
        return image === other.image && size == other.size
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(ObjectIdentifier(image))
        hasher.combine(size.width)
        hasher.combine(size.height)
        return hasher.finalize()
    }
}

/// A picture drawn in place of text, on the one character that stands for it: the bitmap, the size it
/// is drawn at in points, and the distance from its top to the text baseline. A formula's baseline is
/// its own; an image, a table and a diagram stand on the baseline, as an `<img>` does on the page.
/// `isText` marks a picture of text (an emoji for its shortcode, a footnote's number): like a glyph it
/// takes its width and leaves the line's height alone, and it is never scaled.
nonisolated final class MathPicture: NSObject, @unchecked Sendable {
    /// What a picture cut larger than its subject stands for in the line (a formula's, taken with a
    /// pixel and more around the formula for ink that overhangs): the subject's own box, by its
    /// extent above the baseline and under it, its width, and how far into the picture it starts.
    struct Box: Equatable {
        let above: CGFloat
        let below: CGFloat
        let width: CGFloat
        let left: CGFloat
    }

    /// How a picture wider than the room it has is seen: at its own size through a window `visible`
    /// wide, the rest reached by scrolling it sideways (a table too wide for the column, which the
    /// page scrolls in a box of its own). Its lowest `bar` points are empty: the room of the scroll
    /// bar, which the page's box has under its table and `InlineLayoutManager` draws there.
    struct Sideways: Equatable {
        let visible: CGFloat
        let bar: CGFloat
    }

    /// How a picture wider than the room its line has stands past it: its anchor takes `room` of the
    /// line, and the picture begins `lead` points before the anchor (a table that takes the window's
    /// width, set on the column's middle as the page sets it). What lies past the line lies past the
    /// text container too, where the text view draws nothing of its own accord: such a picture is
    /// drawn by `InlineLayoutManager.drawBreakouts`.
    struct Breakout: Equatable {
        let room: CGFloat
        let lead: CGFloat
    }

    let image: NSImage
    let size: NSSize
    let baseline: CGFloat
    let isText: Bool
    let box: Box?
    let sideways: Sideways?
    let breakout: Breakout?

    init(image: NSImage, size: NSSize, baseline: CGFloat, isText: Bool = false, box: Box? = nil, sideways: Sideways? = nil, breakout: Breakout? = nil) {
        self.image = image
        self.size = size
        self.baseline = baseline
        self.isText = isText
        self.box = box
        self.sideways = sideways
        self.breakout = breakout
    }

    /// How far the picture's subject reaches above the baseline and under it, and how wide it is.
    var above: CGFloat { box?.above ?? baseline }
    var below: CGFloat { box?.below ?? size.height - baseline }
    var advance: CGFloat { breakout?.room ?? sideways?.visible ?? box?.width ?? size.width }
    /// How wide the picture shows: its window's width when it is seen through one.
    var shownWidth: CGFloat { sideways?.visible ?? size.width }

    /// A picture that stands on the baseline.
    convenience init(image: NSImage, size: NSSize) {
        self.init(image: image, size: size, baseline: size.height)
    }

    /// Whether the picture stands on the baseline: an image, a table, a diagram.
    var standsOnBaseline: Bool { baseline == size.height }

    override func isEqual(_ object: Any?) -> Bool {
        guard let other = object as? MathPicture else { return false }
        return image === other.image && size == other.size && baseline == other.baseline && isText == other.isText && box == other.box
            && sideways == other.sideways && breakout == other.breakout
    }

    override var hash: Int {
        var hasher = Hasher()
        hasher.combine(ObjectIdentifier(image))
        hasher.combine(size.width)
        hasher.combine(size.height)
        hasher.combine(baseline)
        return hasher.finalize()
    }

    /// Seen through a window `width` wide and scrolled sideways, at its own size, with `bar` points
    /// at its foot for the scroll bar.
    func seen(through width: CGFloat, bar: CGFloat) -> MathPicture {
        MathPicture(image: image, size: size, baseline: baseline, isText: isText, box: box, sideways: Sideways(visible: width, bar: bar))
    }

    /// Standing past the `room` its line has, `lead` points of it before its anchor.
    func reaching(past room: CGFloat, lead: CGFloat) -> MathPicture {
        MathPicture(image: image, size: size, baseline: baseline, isText: isText, box: box, sideways: sideways, breakout: Breakout(room: room, lead: lead))
    }

    /// Scaled down, never up, to fit `width`.
    func fitted(to width: CGFloat) -> MathPicture {
        guard !isText, sideways == nil, size.width > width, size.width > 0 else { return self }
        let scale = width / size.width
        let fitted = NSSize(width: floor(size.width * scale), height: floor(size.height * scale))
        return MathPicture(image: image, size: fitted, baseline: standsOnBaseline ? fitted.height : (baseline * scale).rounded(),
                           box: box.map { Box(above: $0.above * scale, below: $0.below * scale, width: $0.width * scale, left: $0.left * scale) })
    }
}

/// Attributes for the inline presentation. Outside the revealed lines the text is laid out as the
/// rendered page lays it out, from the same measures (`PageTypography`, `EditorStyle.page`) and from
/// what cmark makes of every line (`MarkdownLines`):
///
/// - every line gets the line box CSS gives it (`PageLine`: the block's line height, the font centered
///   in it), a blank line none, and the page's collapsed margin stands under each block (`BlockGap`),
///   so blocks sit where the page has them;
/// - a block's text starts where its containers put it: 2 em per list level, a quote's border and
///   padding, a callout's padding; the source's own indentation and markers are hidden and the
///   bullets, numbers and checkboxes are drawn (`ListMarker`);
/// - code spans get the page's box, fenced code its padded box (the fence lines are the padding),
///   headings the page's sizes, tracking and divider, links the accent color;
/// - an image, a formula, a table, a mermaid diagram and the folded front matter are pictures on one
///   character of their source (`MathPicture`), the rest of which is hidden; so are the few characters
///   the page writes itself: the emoji of a shortcode, a footnote's number;
/// - what the page does not show is not shown: link reference definitions, a footnote definition
///   nothing refers to; a footnote that is referred to is set where it is written as the page sets it
///   at its end, small, numbered, under a rule;
/// - with `numbersLines` every block carries the number the page shows in its gutter (`LineNumber`).
///
/// The revealed lines, the caret's paragraph or its block, keep the source look: SF Mono and the
/// source presentation's coloring, in a line box of the height their block has on the page, so that
/// the caret moving through a paragraph moves little else; `InlineLayoutManager` draws a band behind
/// them. An image stays under its paragraph there. Attribute-only, so undo never sees it.
nonisolated struct InlineStyle {
    /// Room kept between a revealed paragraph's last line and the image drawn under it.
    static let imageGap: CGFloat = 8
    /// Room between the caret's lines and the edges of the band behind them, above and below their
    /// text, at the system size.
    static let revealPadding: CGFloat = 3
    /// A callout's icon, in points at the system size.
    static let calloutIconSize: CGFloat = 18
    /// The page's checkbox at the system size: its side, the margin the sheet puts under it and the
    /// one after it (`margin: 0 .4em .25em 0` of the control's own 11 px em).
    static let taskBoxSize: CGFloat = 12
    static let taskBoxMargin: CGFloat = 2.75
    static let taskBoxGap: CGFloat = 4.4
    /// The room the editor's text container keeps at both ends of a line (`NSTextContainer`'s own 5
    /// points, set by `ThemedTextView.standalone()`): text that is cut and not wrapped is cut at the
    /// line's end, that far past the column.
    static let lineFragmentPadding: CGFloat = 5

    /// What `apply` drew as pictures: the image tokens' locations, the opening fences of diagrams, the
    /// first lines of tables, and for formulas the token or block start → the character that stands for
    /// the picture (the opening dollar, or a block's closing fence start); and what it hides beyond the
    /// tokens' markers: the indentation and markers of list items, the text of fence lines and rules,
    /// a table's source under its picture.
    struct Resolved: Equatable {
        var images: Set<Int> = []
        var diagrams: Set<Int> = []
        var tables: Set<Int> = []
        var math: [Int: Int] = [:]
        var hidden: [NSRange] = []
    }

    /// A fenced block: ``` or ~~~ with its info string, or a `$$` math block (info `math`). `range`
    /// spans both fence lines (an unclosed one ends at its last content line), `lines` is the
    /// content, `closing` the closing fence line's start.
    struct FencedBlock: Equatable {
        let range: NSRange
        let info: String
        let lines: [String]
        let closing: Int?

        var isDiagram: Bool { firstWord == "mermaid" && !lines.isEmpty }
        var isMath: Bool { firstWord == "math" && !lines.isEmpty }
        private var firstWord: Substring? { info.split(whereSeparator: { $0 == " " || $0 == "\t" }).first }
    }

    /// The pictures a pass asks for. `images` loads an image token's destination, `diagrams` a mermaid
    /// fence's picture, `tables` a table's (its Markdown, the room it has) and `math` a formula's (TeX,
    /// display); nil keeps any of them as source. Nothing inside the revealed lines is asked for, but
    /// an image there gets the picture `loadedImages` has, which must fetch nothing. `scrollsSideways`
    /// says of a table's picture whether it was drawn wider than its room, to be scrolled sideways.
    fileprivate struct Pictures {
        var images: (String) -> NSImage?
        var loadedImages: (String) -> NSImage?
        var diagrams: (String) -> NSImage?
        var tables: (String, CGFloat) -> NSImage?
        var scrollsSideways: (NSImage) -> Bool
        var math: (String, Bool) -> MathPicture?
    }

    let style: EditorStyle
    /// Whether blocks carry their line numbers (Show Line Numbers), as the page's do.
    var numbersLines = false

    var codeBackground: NSColor { style.page.codeBackground }
    /// The band behind the caret's lines: the accent, faint, so it reads apart from code's gray.
    var revealBackground: NSColor { style.accent.withAlphaComponent(style.isDark ? 0.14 : 0.08) }

    init(style: EditorStyle, numbersLines: Bool = false) {
        self.style = style
        self.numbersLines = numbersLines
    }

    fileprivate var scale: CGFloat { style.scale }
    fileprivate var em: CGFloat { style.body.pointSize }

    /// Fonts with a trait added, for every pass: a document uses a handful, and converting one through
    /// NSFontManager for every bold or italic span was a quarter of a dense document's pass (PERF-2).
    nonisolated(unsafe) private static var convertedFonts: [ConvertedFont: NSFont] = [:]
    /// A pass may be worked out away from the main thread (`ThemedTextView.styleAside`), beside one
    /// on it: what passes share, these tables, is behind this lock.
    private static let shared = NSLock()

    private struct ConvertedFont: Hashable {
        let font: NSFont
        let trait: UInt
    }

    private static func font(_ font: NSFont, with trait: NSFontTraitMask) -> NSFont {
        let key = ConvertedFont(font: font, trait: trait.rawValue)
        if let converted = shared.withLock({ convertedFonts[key] }) { return converted }
        // The font manager is the main thread's. The lock is not held while it is asked: the main
        // thread may be waiting for that lock.
        nonisolated(unsafe) var converted = font
        if Thread.isMainThread {
            MainActor.assumeIsolated { converted = NSFontManager.shared.convert(font, toHaveTrait: trait) }
        } else {
            DispatchQueue.main.sync { converted = NSFontManager.shared.convert(font, toHaveTrait: trait) }
        }
        return shared.withLock {
            // Text-size and theme changes bring new fonts; a few hundred is far more than a session sees.
            if convertedFonts.count > 512 { convertedFonts.removeAll() }
            convertedFonts[key] = converted
            return converted
        }
    }

    /// The width `text` takes laid out in `font`.
    static func width(of text: String, in font: NSFont) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        return (text as NSString).size(withAttributes: [.font: font]).width
    }

    func headingFont(level: Int) -> NSFont {
        style.heading(level: level)
    }

    /// A footnote's text: the body's font at the footnotes' 85%.
    fileprivate var footnoteFont: NSFont {
        style.body.withSize(style.body.pointSize * CGFloat(PageTypography.footnoteScale))
    }

    // MARK: - Text as pictures

    private struct TextPictureKey: Hashable {
        let text: String
        let font: NSFont
        let color: NSColor?
        let raise: CGFloat
    }

    /// Every pass asks for the same few, and a pass that changes nothing must find the very pictures
    /// that are in the text (`MathPicture` compares its image by identity).
    nonisolated(unsafe) private static var textPictures: [TextPictureKey: MathPicture] = [:]

    /// `text` set in `font` as a picture that stands in a line like a glyph: its width the text's
    /// advance, its baseline `raise` above the line's. `color` nil leaves the text its own (an emoji's).
    /// The font's fallbacks are CoreText's, which WebKit's are too.
    static func textPicture(_ text: String, font: NSFont, color: NSColor? = nil, raise: CGFloat = 0) -> MathPicture {
        let key = TextPictureKey(text: text, font: font, color: color, raise: raise)
        if let picture = shared.withLock({ textPictures[key] }) { return picture }
        var attributes: [NSAttributedString.Key: Any] = [.font: font]
        if let color { attributes[.foregroundColor] = color }
        let string = NSAttributedString(string: text, attributes: attributes)
        var ascent: CGFloat = 0, descent: CGFloat = 0
        let width = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), &ascent, &descent, nil))
        let above = ceil(ascent), below = ceil(descent)
        let size = NSSize(width: max(width, 0), height: max(above + below, 1))
        let image = NSImage(size: size, flipped: false) { _ in
            // Without a line fragment origin the point is the first line's baseline.
            string.draw(with: NSRect(x: 0, y: below, width: 0, height: 0), options: [])
            return true
        }
        let picture = MathPicture(image: image, size: size, baseline: above + raise, isText: true)
        return shared.withLock {
            // Two passes may have made it at once: the first one's is the picture.
            if let made = textPictures[key] { return made }
            if textPictures.count > 2048 { textPictures.removeAll() }
            textPictures[key] = picture
            return picture
        }
    }

    // MARK: - The pass

    /// `storage` must already carry the base attributes for its whole text. `facts` are the text's
    /// (read here when not given). `images` loads an image token's
    /// destination, `diagrams` a mermaid fence's picture, `tables` a table's (its Markdown, the room it
    /// has) and `math` a formula's (TeX, display); nil keeps any of them as source, and nothing inside
    /// `revealed` is asked for: a destination or a formula being typed is not fetched or drawn letter
    /// by letter. An image there gets the picture `loadedImages` has for its destination, which must
    /// fetch nothing. `textWidth` is the room for text, which bounds the pictures: one wider is scaled
    /// down, but a table's that `scrollsSideways` (drawn whole, wider than its room, because the page
    /// scrolls that table in a box of its own) is seen through the room at its own size. With
    /// `tableRoom` a table that has the column to itself has that room instead of its line's, and
    /// stands past the line when it is wider (`MathPicture.Breakout`). Returns what got a picture and
    /// what else is hidden.
    ///
    /// With `range`, only that part of the text is styled, from the tokens that start in it: whole
    /// lines carrying the base attributes, that hold every block (fenced code, callout, table) they
    /// hold a line of, and the line before a blank one. That is how a caret move restyles the lines it
    /// leaves and enters.
    @discardableResult
    func apply(_ tokens: [MarkdownHighlighter.Token], facts given: Facts? = nil, to storage: NSTextStorage,
               images: (String) -> NSImage? = { _ in nil }, loadedImages: (String) -> NSImage? = { _ in nil },
               diagrams: (String) -> NSImage? = { _ in nil }, tables: (String, CGFloat) -> NSImage? = { _, _ in nil },
               scrollsSideways: (NSImage) -> Bool = { _ in false },
               math: (String, Bool) -> MathPicture? = { _, _ in nil }, revealed: NSRange = NSRange(location: 0, length: 0),
               textWidth: CGFloat = .greatestFiniteMagnitude, tableRoom: InlineLayout.WideRoom? = nil, range: NSRange? = nil) -> Resolved {
        withoutActuallyEscaping(images) { images in
            withoutActuallyEscaping(loadedImages) { loadedImages in
                withoutActuallyEscaping(diagrams) { diagrams in
                    withoutActuallyEscaping(tables) { tables in
                        withoutActuallyEscaping(scrollsSideways) { scrollsSideways in
                            withoutActuallyEscaping(math) { math in
                                let pictures = Pictures(images: images, loadedImages: loadedImages, diagrams: diagrams, tables: tables,
                                                        scrollsSideways: scrollsSideways, math: math)
                                return apply(tokens, facts: given, to: storage, pictures: pictures, revealed: revealed, textWidth: textWidth,
                                             tableRoom: tableRoom, range: range)
                            }
                        }
                    }
                }
            }
        }
    }

    private func apply(_ tokens: [MarkdownHighlighter.Token], facts given: Facts?, to storage: NSTextStorage,
                       pictures: Pictures, revealed: NSRange, textWidth: CGFloat, tableRoom: InlineLayout.WideRoom?, range: NSRange?) -> Resolved {
        let text = storage.string as NSString
        let whole = range ?? NSRange(location: 0, length: text.length)
        let facts = given ?? Facts(text: storage.string)
        // The rendered look everywhere but the revealed lines, which keep the source look and get
        // the source presentation's coloring.
        for range in Self.complement(of: revealed, in: whole) where range.length > 0 {
            storage.addAttributes(style.renderedAttributes, range: range)
        }
        if NSIntersectionRange(revealed, whole).length > 0 {
            for span in MarkdownHighlighter.spans(from: tokens) where NSLocationInRange(span.range.location, revealed) && NSMaxRange(span.range) <= text.length {
                storage.addAttributes(style.attributes(for: span.kind), range: span.range)
            }
        }
        var resolved = Resolved()
        let blocks = Self.fencedBlocks(in: tokens, text: text)
        var layout = Layout(self, text: text, facts: facts, revealed: revealed)
        layout.apply(to: storage, in: whole, resolved: &resolved)
        // A table's picture stands for everything in it, and the front matter is drawn the same way,
        // as the page's own folded block: the pictures are asked for first, and what is inside a table
        // that has one is not styled at all. (It was, token by token, and then stripped of what a
        // hidden table must not hold: a third of a keystroke's pass in a report of large tables.)
        var drawn = layout.tables(in: whole)
        if let frontMatter = facts.frontMatter, !facts.frontMatterIsBlank, frontMatter.location < NSMaxRange(whole), NSMaxRange(frontMatter) > whole.location {
            drawn.insert(Array(facts.lines.prefix { $0.isFrontMatter }), at: 0)
        }
        let pictured = tablePictures(of: drawn, in: storage, pictures: pictures, revealed: revealed, textWidth: textWidth, tableRoom: tableRoom)
        let tables = pictured.filter { !$0.isFrontMatter }.map(\.block)
        let shown = tables.isEmpty ? tokens : tokens.filter { !Self.holds(tables, $0.range.location) }
        applyInline(shown, to: storage, text: text, revealed: revealed)
        reserveReplacements(shown, facts: facts, in: storage, revealed: revealed, range: whole, resolved: &resolved)
        reserveImages(tokens, in: storage, pictures: pictures, revealed: revealed, textWidth: textWidth, resolved: &resolved)
        reserveDiagrams(blocks, in: storage, pictures: pictures, revealed: revealed, textWidth: textWidth, resolved: &resolved)
        reserveMath(shown, blocks: blocks, in: storage, pictures: pictures, revealed: revealed, textWidth: textWidth, resolved: &resolved)
        reserveTables(pictured, facts: facts, in: storage, pictures: pictures, resolved: &resolved)
        // What the page does not show at all stands for nothing: a picture's anchor and a blank are
        // laid out wherever they are, hidden lines included.
        for range in layout.unseen where range.length > 0 {
            for key in [NSAttributedString.Key.mathPicture, .spacer, .lineReach, .inlineImage, .codeBox] {
                storage.removeAttribute(key, range: range)
            }
        }
        return resolved
    }

    /// Whether one of `blocks`, which are in order and apart, holds `location`.
    private static func holds(_ blocks: [NSRange], _ location: Int) -> Bool {
        var low = 0
        var high = blocks.count - 1
        while low <= high {
            let middle = (low + high) / 2
            if location < blocks[middle].location {
                high = middle - 1
            } else if location >= NSMaxRange(blocks[middle]) {
                low = middle + 1
            } else {
                return true
            }
        }
        return false
    }

    /// The parts of `whole` outside `range`: where the rendered look goes.
    static func complement(of range: NSRange, in whole: NSRange) -> [NSRange] {
        let clamped = NSIntersectionRange(range, whole)
        guard clamped.length > 0 else { return [whole] }
        return [NSRange(location: whole.location, length: clamped.location - whole.location),
                NSRange(location: NSMaxRange(clamped), length: NSMaxRange(whole) - NSMaxRange(clamped))]
    }

    /// Whether the revealed range reaches into `range`; an empty one (nothing revealed) never does.
    private static func touches(_ revealed: NSRange, _ range: NSRange) -> Bool {
        revealed.length > 0 && (NSIntersectionRange(range, revealed).length > 0 || NSLocationInRange(revealed.location, range))
    }

    private func font(at index: Int, in storage: NSTextStorage) -> NSFont {
        guard index < storage.length else { return style.body }
        return storage.attribute(.font, at: index, effectiveRange: nil) as? NSFont ?? style.body
    }

    /// A copy of the paragraph style in force at `index` (the rendered base, or what an earlier step set).
    private func mutableParagraphStyle(at index: Int, in storage: NSTextStorage) -> NSMutableParagraphStyle {
        guard index < storage.length,
              let existing = storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle,
              let copy = existing.mutableCopy() as? NSMutableParagraphStyle else {
            return NSMutableParagraphStyle()
        }
        return copy
    }

    private func setAlignment(_ alignment: NSTextAlignment, of paragraph: NSRange, in storage: NSTextStorage) {
        let aligned = mutableParagraphStyle(at: paragraph.location, in: storage)
        aligned.alignment = alignment
        storage.addAttribute(.paragraphStyle, value: aligned, range: paragraph)
    }

    private func addTrait(_ trait: NSFontTraitMask, to storage: NSTextStorage, in range: NSRange) {
        storage.enumerateAttribute(.font, in: range, options: []) { value, subrange, _ in
            let font = (value as? NSFont) ?? style.regular
            storage.addAttribute(.font, value: Self.font(font, with: trait), range: subrange)
        }
    }

    // MARK: - Facts

    /// What a pass needs to know of the whole text, whatever part of it it styles: the text's lines
    /// (`MarkdownHighlighter.read`), its callouts, and what its tokens and raw HTML say about lines.
    struct Facts {
        let lines: [MarkdownHighlighter.SourceLine]
        let callouts: [MarkdownHighlighter.CalloutBlock]
        /// Per line: the alignment raw HTML asks for; whether a figure (display math, a diagram)
        /// starts there; whether it is a line of a `$$` block; where a callout's title starts and what
        /// it is called when the line names none.
        private(set) var alignments: [Int: NSTextAlignment] = [:]
        private(set) var figures: Set<Int> = []
        private(set) var mathLines: Set<Int> = []
        private(set) var titles: [Int: (start: Int, defaultTitle: String, fold: Callouts.Fold?)] = [:]
        /// The lines of a callout that is folded shut (`[!type]-`), its title's aside, with the quote
        /// depth of that callout: the page shows the title alone.
        private(set) var folded: [Int: Int] = [:]
        /// The lines whose break the page reads as a space: inside a paragraph (a soft break), and
        /// between the lines of one text of raw HTML.
        private(set) var softBreaks: Set<Int> = []
        /// Each run of lines the page sets as one text, from its first line's start to its last
        /// line's end: Live Preview lays them out as one, and they reveal together.
        private(set) var joined: [NSRange] = []
        /// The front matter, from its first delimiter to the end of its last, and whether nothing
        /// stands between the two (the page then shows nothing for it).
        private(set) var frontMatter: NSRange?
        private(set) var frontMatterIsBlank = false
        /// Per line: the link reference definition on it, which the page does not show.
        private(set) var definitions: [Int: NSRange] = [:]
        /// The number the page gives each footnote reference, by the reference's place in the text:
        /// footnotes count from 1 in the order they are first referred to.
        private(set) var references: [Int: Int] = [:]
        /// Per line a footnote definition starts on: where its text starts after `[^label]:`, its
        /// number, and how often the text refers to it.
        private(set) var footnotes: [Int: (textStart: Int, number: Int, references: Int)] = [:]
        /// Whether the page folds the front matter into one line (a mapping of keys); it shows any
        /// other front matter as written, open.
        private(set) var frontMatterFolds = false

        init(text: String) {
            let read = MarkdownHighlighter.read(text)
            self.init(tokens: read.tokens, lines: read.lines, text: text as NSString)
        }

        init(tokens: [MarkdownHighlighter.Token], lines: [MarkdownHighlighter.SourceLine], text: NSString) {
            self.lines = lines
            callouts = MarkdownHighlighter.calloutBlocks(in: tokens, text: text)
            read(tokens, text: text)
            readFootnotes(tokens, text: text)
            readFrontMatter(text: text)
            readAlignments(text: text)
            readSoftBreaks(text: text)
        }

        /// The footnotes' numbers, as cmark gives them: in the order of the first reference to each.
        private mutating func readFootnotes(_ tokens: [MarkdownHighlighter.Token], text: NSString) {
            var numbers: [String: Int] = [:]
            var counts: [String: Int] = [:]
            let found = tokens.filter { $0.kind == .footnoteReference && $0.range.length > 3 }.sorted { $0.range.location < $1.range.location }
            for token in found {
                let label = MarkdownHighlighter.normalized(label: text.substring(with: NSRange(location: token.range.location + 2, length: token.range.length - 3)))
                if numbers[label] == nil { numbers[label] = numbers.count + 1 }
                counts[label, default: 0] += 1
                references[token.range.location] = numbers[label]
            }
            guard !numbers.isEmpty else { return }
            for token in tokens where token.kind == .footnoteDefinition && token.range.length > 4 {
                let index = line(at: token.range.location)
                guard lines[index].layout.startsFootnote else { continue }
                // `[^label]:`
                let label = MarkdownHighlighter.normalized(label: text.substring(with: NSRange(location: token.range.location + 2, length: token.range.length - 4)))
                guard let number = numbers[label] else { continue }
                var start = NSMaxRange(token.range)
                while start < NSMaxRange(lines[index].range), [0x20, 0x09].contains(text.character(at: start)) { start += 1 }
                footnotes[index] = (start, number, counts[label] ?? 1)
            }
        }

        private mutating func readFrontMatter(text: NSString) {
            let count = lines.prefix { $0.isFrontMatter }.count
            guard count >= 2, let first = lines.first else { return }
            let last = lines[count - 1]
            frontMatter = NSRange(location: first.range.location, length: NSMaxRange(last.range) - first.range.location)
            let inner = lines[1..<(count - 1)].map { text.substring(with: $0.range) }
            frontMatterIsBlank = inner.allSatisfy { $0.allSatisfy(\.isWhitespace) }
            frontMatterFolds = FrontMatter.folds(inner.joined(separator: "\n"))
        }

        /// The index of the line that holds `location`.
        func line(at location: Int) -> Int {
            var low = 0
            var high = lines.count - 1
            while low < high {
                let mid = (low + high + 1) / 2
                if lines[mid].range.location <= location {
                    low = mid
                } else {
                    high = mid - 1
                }
            }
            return max(0, low)
        }

        /// The lines the page sets as one text with line `index`, itself included.
        func run(holding index: Int) -> ClosedRange<Int> {
            var first = index
            while first > 0, softBreaks.contains(first - 1) { first -= 1 }
            var last = index
            while softBreaks.contains(last) { last += 1 }
            return first...max(first, min(last, lines.count - 1))
        }

        /// What the tokens say about lines: display math, mermaid fences, a callout's title, and the
        /// alignment an element inside a paragraph asks for.
        private mutating func read(_ tokens: [MarkdownHighlighter.Token], text: NSString) {
            guard !lines.isEmpty else { return }
            var inMath = false
            var fenceStart: Int?
            var isDiagram = false
            for token in tokens {
                switch token.kind {
                case .html(let element?, let attributes):
                    if let alignment = Self.alignment(attributes["align"]) ?? (element == "center" ? .center : nil) {
                        let index = line(at: token.range.location)
                        if lines[index].layout.leaf != .html { alignments[index] = alignment }
                    }
                case .mathFence:
                    let index = line(at: token.range.location)
                    if !inMath { figures.insert(index) }
                    mathLines.insert(index)
                    inMath.toggle()
                case .math(display: true) where token.markers.isEmpty:
                    mathLines.insert(line(at: token.range.location))
                case .fence:
                    if let start = fenceStart {
                        if isDiagram { figures.insert(start) }
                        fenceStart = nil
                    } else {
                        fenceStart = line(at: token.range.location)
                        let markerEnd = token.markers.first.map { NSMaxRange($0) } ?? token.range.location
                        let info = text.substring(with: NSRange(location: markerEnd, length: max(0, NSMaxRange(token.range) - markerEnd)))
                        isDiagram = info.split(whereSeparator: { $0 == " " || $0 == "\t" }).first == "mermaid"
                    }
                case .linkDefinition:
                    definitions[line(at: token.range.location)] = token.range
                case .callout(_, _, let defaultTitle):
                    let marker = token.markers.last ?? NSRange(location: token.range.location, length: 0)
                    let written = text.substring(with: NSRange(location: marker.location, length: max(0, NSMaxRange(token.range) - marker.location)))
                    titles[line(at: token.range.location)] = (NSMaxRange(marker), defaultTitle, Callouts.marker(in: written)?.fold)
                default:
                    break
                }
            }
            // Outermost first, so that a line keeps the depth of the outermost callout that hides it.
            for callout in callouts.sorted(by: { $0.depth > $1.depth }) {
                let first = line(at: callout.range.location)
                guard titles[first]?.fold == .closed else { continue }
                var index = first + 1
                while index < lines.count, lines[index].range.location < NSMaxRange(callout.range) {
                    folded[index] = callout.depth
                    index += 1
                }
            }
        }

        private static func alignment(_ name: String?) -> NSTextAlignment? {
            switch name?.lowercased() {
            case "left": .left
            case "center": .center
            case "right": .right
            default: nil
            }
        }

        private static let tag = try! NSRegularExpression(pattern: #"<(/?)([A-Za-z][A-Za-z0-9-]*)((?:\s(?:[^<>"']|"[^"]*"|'[^']*')*)?)(/?)>"#)
        private static let alignAttribute = try! NSRegularExpression(pattern: #"\balign\s*=\s*["']?(left|center|right)\b"#, options: .caseInsensitive)
        private static let voidElements: Set<String> = ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"]
        /// The elements that start a line of their own on the page: a line break before or after one
        /// of their tags is no space in a text.
        private static let blockElements: Set<String> = [
            "address", "article", "aside", "blockquote", "br", "center", "dd", "details", "dialog", "div", "dl", "dt", "fieldset", "figcaption", "figure",
            "footer", "form", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hr", "li", "main", "nav", "ol", "p", "pre", "section", "summary", "table",
            "tbody", "td", "tfoot", "th", "thead", "tr", "ul",
        ]

        /// The alignment in force on every line of a block of raw HTML: an `align` attribute or a
        /// `<center>` holds from its opening tag to its closing one, over the lines between too.
        private mutating func readAlignments(text: NSString) {
            var open: [(name: String, alignment: NSTextAlignment?)] = []
            var block = -1
            for (index, line) in lines.enumerated() where line.layout.leaf == .html {
                if line.layout.block != block {
                    open = []
                    block = line.layout.block
                }
                var alignment = open.last { $0.alignment != nil }?.alignment ?? nil
                let source = text.substring(with: line.range)
                let whole = NSRange(location: 0, length: (source as NSString).length)
                for match in Self.tag.matches(in: source, range: whole) {
                    let name = (source as NSString).substring(with: match.range(at: 2)).lowercased()
                    if match.range(at: 1).length == 1 {
                        if let last = open.lastIndex(where: { $0.name == name }) { open.removeSubrange(last...) }
                        continue
                    }
                    let attributes = (source as NSString).substring(with: match.range(at: 3))
                    let asked = Self.alignAttribute.firstMatch(in: attributes, range: NSRange(location: 0, length: (attributes as NSString).length))
                        .flatMap { Self.alignment((attributes as NSString).substring(with: $0.range(at: 1))) } ?? (name == "center" ? .center : nil)
                    if let asked { alignment = asked }
                    if match.range(at: 4).length == 0, !Self.voidElements.contains(name) { open.append((name, asked)) }
                }
                if let alignment { alignments[index] = alignment }
            }
        }

        /// Whether a line of raw HTML has anything but tags and room.
        static func showsText(_ line: MarkdownHighlighter.SourceLine, in text: NSString) -> Bool {
            var depth = 0
            for offset in 0..<line.range.length {
                let unit = text.character(at: line.range.location + offset)
                if unit == 0x3C { // "<"
                    depth += 1
                    // An image shows.
                    if offset + 4 <= line.range.length,
                       text.substring(with: NSRange(location: line.range.location + offset, length: 4)).lowercased() == "<img" { return true }
                } else if unit == 0x3E { // ">"
                    depth = max(0, depth - 1)
                } else if depth == 0, ![0x20, 0x09].contains(unit) {
                    return true
                }
            }
            return false
        }

        /// The names of the tags a line of raw HTML starts with and ends with, when it does.
        private static func edgeTags(of line: MarkdownHighlighter.SourceLine, in text: NSString) -> (first: String?, last: String?) {
            let source = text.substring(with: line.range).trimmingCharacters(in: .whitespaces)
            let whole = NSRange(location: 0, length: (source as NSString).length)
            let matches = tag.matches(in: source, range: whole)
            func name(_ match: NSTextCheckingResult) -> String { (source as NSString).substring(with: match.range(at: 2)).lowercased() }
            let first = matches.first.flatMap { $0.range.location == 0 ? name($0) : nil }
            let last = matches.last.flatMap { NSMaxRange($0.range) == whole.length ? name($0) : nil }
            return (first, last)
        }

        /// The line breaks the page reads as a space, and the runs of lines they join.
        private mutating func readSoftBreaks(text: NSString) {
            for index in lines.indices.dropLast() {
                let line = lines[index]
                let next = lines[index + 1]
                guard !line.isFrontMatter, line.layout.block >= 0, line.layout.block == next.layout.block else { continue }
                switch line.layout.leaf {
                case .paragraph, .heading:
                    // Not the lines of a `$$` block, set apart like code until their picture is
                    // there, and not a callout's title, which the page splits off its content.
                    if line.layout.joinsNext, !mathLines.contains(index), !mathLines.contains(index + 1), titles[index] == nil {
                        softBreaks.insert(index)
                    }
                case .html:
                    guard next.layout.leaf == .html else { continue }
                    let source = text.substring(with: line.range).lowercased()
                    // Text in a `<pre>` keeps its lines; so does anything the page may not flow.
                    guard !source.contains("<pre"), !source.contains("<script"), !source.contains("<style"), !source.contains("<!--") else { continue }
                    if let last = Self.edgeTags(of: line, in: text).last, Self.blockElements.contains(last) { continue }
                    if let first = Self.edgeTags(of: next, in: text).first, Self.blockElements.contains(first) { continue }
                    softBreaks.insert(index)
                default:
                    break
                }
            }
            var index = 0
            while index < lines.count {
                guard softBreaks.contains(index) else {
                    index += 1
                    continue
                }
                let run = self.run(holding: index)
                joined.append(NSRange(location: lines[run.lowerBound].range.location, length: NSMaxRange(lines[run.upperBound].range) - lines[run.lowerBound].range.location))
                index = run.upperBound + 1
            }
        }
    }

    // MARK: - Blocks

    /// The block layout of the lines: what each line's paragraph gets from the block it is in and the
    /// containers around it.
    fileprivate struct Layout {
        let inline: InlineStyle
        let text: NSString
        let facts: Facts
        let revealed: NSRange
        private var looks: [Int: Look] = [:]
        /// The lines `apply` wrote of which the page shows nothing.
        private(set) var unseen: [NSRange] = []
        /// The body's line box, code's font and code's line box: the same for every line of a pass
        /// (asked of the system for each line, the code font was a visible part of a pass).
        private let bodyLine: PageLine
        private let codeFont: NSFont
        private let codeLine: PageLine

        private var lines: [MarkdownHighlighter.SourceLine] { facts.lines }
        private var callouts: [MarkdownHighlighter.CalloutBlock] { facts.callouts }
        private var style: EditorStyle { inline.style }
        private var scale: CGFloat { inline.scale }
        private var em: CGFloat { inline.em }

        /// What one line's paragraph looks like.
        struct Look {
            var page: PageLine
            /// Where the text starts from the column's left edge, and the room kept at its right edge.
            var indent: CGFloat = 0
            var tail: CGFloat = 0
            /// Characters laid out as blanks of a width (`.spacer`).
            var spacers: [(range: NSRange, width: CGFloat)] = []
            /// What the line starts with before its own text: indentation, quote and list markers.
            var prefix = NSRange(location: 0, length: 0)
            var alignment: NSTextAlignment = .natural
            var levels: [BlockDecoration.Level] = []
            var box: BlockDecoration.Box = .none
            var marker: ListMarker?
            var hidden: [NSRange] = []
            var font: NSFont?
            var color: NSColor?
            var kern: CGFloat = 0
            /// Room above the line and under it that belongs to its block.
            var above: CGFloat = 0
            var below: CGFloat = 0
            /// The page's margin under the line's block, when the line ends it.
            var margin: CGFloat?
            /// The levels of the callouts whose last line this is: each ends with its padding.
            var endingCallouts: [Int] = []
            var callout: CalloutTitle?
            /// Whether the line shows text of its own: revealed, it keeps its line box.
            var isText = true
            var isBlank = false
            /// The width of the blank the line's break is on the page, when the page joins the line
            /// to the next one.
            var softBreak: CGFloat?
            /// The number the page shows in its gutter for the line's block.
            var number: LineNumber?
            /// What the page puts after the line's last word.
            var trailing: TrailingText?
            /// The line does not wrap: what runs past its box's edge is cut, as the page cuts code
            /// until it is scrolled.
            var clips = false
            /// The page shows nothing of the line (a definition, the content of a callout folded
            /// shut): all of it hides, the pictures and blanks its text would stand for too.
            var isUnseen = false
        }

        init(_ inline: InlineStyle, text: NSString, facts: Facts, revealed: NSRange) {
            self.inline = inline
            self.text = text
            self.facts = facts
            self.revealed = revealed
            let style = inline.style
            bodyLine = style.pageLine(for: style.body, lineHeight: style.typography.lineHeight)
            codeFont = style.codeFont(within: style.body)
            codeLine = style.pageLine(for: codeFont, lineHeight: PageTypography.codeLineHeight)
        }

        /// The index of the line that holds `location`.
        func line(at location: Int) -> Int {
            facts.line(at: location)
        }

        private func isRevealed(_ index: Int) -> Bool {
            revealed.length > 0 && NSLocationInRange(lines[index].range.location, revealed)
        }

        /// The source line's paragraph: its characters and its line break.
        private func paragraph(_ index: Int) -> NSRange {
            let end = index + 1 < lines.count ? lines[index + 1].range.location : text.length
            return NSRange(location: lines[index].range.location, length: end - lines[index].range.location)
        }

        /// The tables that have a line in `range`: each one's lines, in order.
        func tables(in range: NSRange) -> [[MarkdownHighlighter.SourceLine]] {
            guard !lines.isEmpty else { return [] }
            var tables: [[MarkdownHighlighter.SourceLine]] = []
            var current: [MarkdownHighlighter.SourceLine] = []
            var block = -1
            var index = line(at: range.location)
            while index < lines.count, lines[index].range.location < max(NSMaxRange(range), range.location + 1) {
                let layout = lines[index].layout
                let isTable = [.tableHeader, .tableDelimiter, .tableRow].contains(layout.leaf)
                if isTable, layout.block == block {
                    current.append(lines[index])
                } else {
                    if current.count >= 2 { tables.append(current) }
                    current = isTable ? [lines[index]] : []
                    block = isTable ? layout.block : -1
                }
                index += 1
            }
            if current.count >= 2 { tables.append(current) }
            return tables
        }

        // MARK: One line

        /// The quotes and callouts around a line, each at its place, and where the line's text starts
        /// and ends in the column.
        private func containers(of index: Int) -> (levels: [BlockDecoration.Level], indent: CGFloat, tail: CGFloat) {
            let line = lines[index]
            var levels: [BlockDecoration.Level] = []
            // A footnote is an item of the footnotes' list: `ol { padding-left: 2em }` at their size.
            var x: CGFloat = line.layout.inFootnote ? CGFloat(PageTypography.listIndent) * inline.footnoteFont.pointSize : 0
            var right: CGFloat = 0
            var depth = 0
            let typography = style.typography
            for container in line.layout.containers {
                switch container {
                case .list:
                    x += CGFloat(PageTypography.listIndent) * em
                case .quote:
                    depth += 1
                    if let callout = callouts.first(where: { $0.depth == depth && NSLocationInRange(line.range.location, $0.range) }) {
                        levels.append(.callout(type: callout.type, x: x, right: right))
                        x += CGFloat(PageTypography.calloutPaddingHorizontal) * scale
                        right += CGFloat(PageTypography.calloutPaddingHorizontal) * scale
                    } else {
                        levels.append(.quote(x: x))
                        x += CGFloat(typography.quoteBorderWidth) * scale + CGFloat(PageTypography.quotePadding) * em
                        right += CGFloat(PageTypography.quotePadding) * em
                    }
                }
            }
            return (levels, x, right)
        }

        /// Where a line's own text starts: after its indentation, the `>` of its quotes and, on the
        /// line an item starts on, the item's marker and task box (whose range comes back too).
        private func contentStart(of index: Int) -> (start: Int, box: NSRange?) {
            let line = lines[index]
            var position = line.range.location
            let end = NSMaxRange(line.range)
            func skipSpaces() {
                while position < end, [0x20, 0x09].contains(text.character(at: position)) { position += 1 }
            }
            skipSpaces()
            for container in line.layout.containers where container == .quote {
                // A lazy continuation line has no `>`.
                guard position < end, text.character(at: position) == 0x3E else { break }
                position += 1
                skipSpaces()
            }
            guard line.layout.item != nil else { return (position, nil) }
            // The markers of every item that starts on this line (`- - a` starts two).
            while position < end {
                var marker = position
                let unit = text.character(at: marker)
                if [0x2D, 0x2B, 0x2A].contains(unit) { // - + *
                    marker += 1
                } else if (0x30...0x39).contains(unit) {
                    while marker < end, (0x30...0x39).contains(text.character(at: marker)) { marker += 1 }
                    guard marker < end, [0x2E, 0x29].contains(text.character(at: marker)) else { break }
                    marker += 1
                } else {
                    break
                }
                // A marker needs room after it, or the line's end.
                guard marker == end || [0x20, 0x09].contains(text.character(at: marker)) else { break }
                position = marker
                skipSpaces()
            }
            var box: NSRange?
            if line.layout.item?.isChecked != nil, position + 2 < end, text.character(at: position) == 0x5B, text.character(at: position + 2) == 0x5D {
                box = NSRange(location: position, length: 3)
                position += 3
                skipSpaces()
            }
            return (position, box)
        }

        /// The marker of the item that starts on a line: the page draws a disc for a list's first
        /// level, a circle for the second, squares below; a number counted from the list's start; a
        /// checkbox for a task.
        private func marker(of index: Int, at x: CGFloat, box: NSRange?) -> ListMarker? {
            guard let item = lines[index].layout.item else { return nil }
            let line = lines[index]
            if let checked = item.isChecked {
                return ListMarker(kind: .task(checked: checked), x: x, boxOffset: box.map { $0.location - line.range.location })
            }
            if let ordinal = item.ordinal {
                return ListMarker(kind: .number("\(ordinal). "), x: x)
            }
            switch line.layout.listDepth {
            case ...1: return ListMarker(kind: .disc, x: x)
            case 2: return ListMarker(kind: .circle, x: x)
            default: return ListMarker(kind: .square, x: x)
            }
        }

        /// The look of line `index`, remembered: its neighbors ask for it too.
        mutating func look(_ index: Int) -> Look {
            if let look = looks[index] { return look }
            let look = makeLook(index)
            looks[index] = look
            return look
        }

        private func makeLook(_ index: Int) -> Look {
            let line = lines[index]
            let layout = line.layout
            let typography = style.typography
            let around = containers(of: index)
            var look = Look(page: bodyLine, indent: around.indent, tail: around.tail, levels: around.levels)
            look.margin = layout.marginsAfter.map { CGFloat($0.height(typography)) * scale }
            let codePadding = (CGFloat(PageTypography.codeBlockPadding) + (typography.bordersCodeBlocks ? 1 : 0)) * scale
            if line.isFrontMatter {
                if facts.frontMatterIsBlank {
                    // Nothing between the delimiters: the page shows nothing for it.
                    look.page = .collapsed
                    look.isText = false
                    look.isUnseen = true
                    look.hidden.append(line.range)
                    look.margin = nil
                    return look
                }
                if facts.frontMatterFolds {
                    // The page's folded block is one line, "Front Matter", which a picture brings
                    // (`reserveTables`). Its room is there before the picture is: one line of the
                    // block's size on the last line, nothing of the source.
                    let isLast = index + 1 >= lines.count || !lines[index + 1].isFrontMatter
                    let summary = style.body.withSize(style.body.pointSize * CGFloat(PageTypography.frontMatterScale))
                    look.page = isLast ? style.pageLine(for: summary, lineHeight: typography.lineHeight) : .collapsed
                    look.isText = false
                    look.hidden.append(line.range)
                    return look
                }
                // Front matter the page shows as written, until that block is drawn in its place: the
                // source, set apart like code.
                look.page = codeLine
                look.font = codeFont
                look.color = style.page.muted
                return look
            }
            if let depth = facts.folded[index] {
                // Inside a callout that is folded shut: nothing of the line shows.
                look.page = .collapsed
                look.isText = false
                look.isUnseen = true
                look.isBlank = layout.leaf == .blank
                look.hidden.append(line.range)
                look.levels = Array(look.levels.prefix(depth - 1))
                return look
            }
            let start = contentStart(of: index)
            let prefix = NSRange(location: line.range.location, length: start.start - line.range.location)
            look.prefix = prefix
            func setCode(clips: Bool = false) {
                look.page = codeLine
                look.font = codeFont
                look.box = .code(x: around.indent, right: around.tail)
                look.indent += codePadding
                // Code does not wrap on the page: a long line runs on through the padding and is cut
                // at the box's edge (`overflow: auto`).
                look.tail += clips ? (typography.bordersCodeBlocks ? scale : 0) + InlineStyle.lineFragmentPadding : codePadding
                look.clips = clips
            }
            switch layout.leaf {
            case .blank:
                look.page = .collapsed
                look.isBlank = true
                look.isText = false
            case .other:
                // A definition, which the page takes in and does not show.
                look.page = .collapsed
                look.isText = false
                look.isUnseen = true
                look.hidden.append(line.range)
            case .paragraph:
                if prefix.length > 0 { look.hidden.append(prefix) }
                look.marker = marker(of: index, at: around.indent, box: start.box)
                if case .task? = look.marker?.kind, let box = start.box {
                    // `li:has(> input) { margin-left: -1.5em }`: the box stands 1.5 em left of where the
                    // item's text would start, the text follows it, and the item's next lines start
                    // under the box. The room for the box is a blank on the `[`: a paragraph that
                    // starts with hidden markers gets its first line indented like the others (they
                    // are laid out at the end of the line before, which makes it the second).
                    look.indent = around.indent - 1.5 * em
                    // The box, its margin, and the space the source has between the box and the text.
                    look.spacers.append((NSRange(location: box.location, length: 1),
                                         (InlineStyle.taskBoxSize + InlineStyle.taskBoxGap) * scale + InlineStyle.width(of: " ", in: style.body)))
                }
                if facts.mathLines.contains(index) {
                    // A `$$` block until its picture is here: set apart like code.
                    setCode()
                    look.color = style.code
                }
                if layout.inFootnote { applyFootnote(to: &look, index: index, indent: around.indent) }
                if let definition = facts.definitions[index] {
                    // A link reference definition at a paragraph's start: the page keeps the text after it.
                    look.hidden.append(definition)
                    if layout.item == nil, definition.location <= start.start, !facts.softBreaks.contains(index) {
                        look.page = .collapsed
                        look.isText = false
                    }
                }
            case .heading(let level):
                let font = style.heading(level: level)
                look.page = style.pageLine(for: font, lineHeight: PageTypography.headingLineHeight)
                look.font = font
                look.color = level == 6 ? style.page.muted : style.page.heading
                look.kern = CGFloat(typography.headingTracking[max(0, min(level, 6) - 1)]) * font.pointSize
                if prefix.length > 0 { look.hidden.append(prefix) }
                // The room above the divider and the divider stand under the heading's last line: an
                // ATX heading's own, a setext heading's underline.
                if level <= 2, layout.marginsAfter != nil || !continuesBlock(index) {
                    look.box = .divider(x: around.indent, right: around.tail)
                    look.below = CGFloat(PageTypography.headingDividerPadding) * font.pointSize + scale
                }
            case .setextUnderline:
                look.page = .collapsed
                look.isText = false
                look.hidden.append(line.range)
                if let level = headingLevel(above: index), level <= 2 {
                    look.box = .divider(x: around.indent, right: around.tail)
                    look.below = CGFloat(PageTypography.headingDividerPadding) * style.heading(level: level).pointSize + scale
                }
            case .fenceOpening, .fenceClosing:
                // A fence line is the block's padding; its text, the language too, is not the page's.
                look.page = PageLine(height: codePadding, baseline: codePadding)
                look.isText = false
                look.hidden.append(line.range)
                look.font = codeFont
                look.box = .code(x: around.indent, right: around.tail)
                look.indent += codePadding
                look.prefix.length = 0
            case .fencedCode, .indentedCode:
                setCode(clips: true)
                look.color = style.page.codeForeground ?? style.page.foreground
                look.prefix.length = 0
                look.hidden += codeIndentation(of: index, after: prefix)
                // Without a fence line the padding stands above the first line and under the last.
                if index == 0 || lines[index - 1].layout.block != layout.block { look.above = codePadding }
                if !continuesBlock(index) { look.below = codePadding }
            case .rule:
                let height = max(1, (CGFloat(typography.ruleHeight) * scale).rounded())
                look.page = PageLine(height: height, baseline: height)
                look.isText = false
                look.hidden.append(line.range)
                look.box = .rule(x: around.indent, right: around.tail)
            case .html:
                let source = text.substring(with: line.range).trimmingCharacters(in: .whitespaces).lowercased()
                if source == "<hr>" || source == "<hr/>" || source == "<hr />" {
                    let height = max(1, (CGFloat(typography.ruleHeight) * scale).rounded())
                    look.page = PageLine(height: height, baseline: height)
                    look.box = .rule(x: around.indent, right: around.tail)
                    look.isText = false
                } else {
                    // Room at a line's start is not the page's. A line of tags alone takes no room,
                    // unless the page sets it in one text with lines that show something.
                    if prefix.length > 0 { look.hidden.append(prefix) }
                    if !facts.run(holding: index).contains(where: { Facts.showsText(lines[$0], in: text) }) {
                        look.page = .collapsed
                        look.isText = false
                    }
                }
            case .tableHeader, .tableDelimiter, .tableRow:
                // Until the table's picture is here: its source, the delimiter muted.
                if layout.leaf == .tableDelimiter { look.color = style.page.muted }
            }
            if let alignment = facts.alignments[index] { look.alignment = alignment }
            applySoftBreak(to: &look, index: index)
            applyCallouts(to: &look, index: index)
            if inline.numbersLines, let number = pageNumber(of: index) {
                // A callout's number stands beside the top of its box, above its title's line; a
                // heading's has the heading's weight.
                var weight = NSFont.Weight.regular
                if case .heading(let level) = layout.leaf { weight = typography.boldTopHeadings && level <= 2 ? .bold : .semibold }
                look.number = LineNumber(number.number, place: look.callout != nil ? .top : number.place, weight: weight)
            }
            return look
        }

        /// A line the page has nothing for: a blank one, a definition it takes in.
        private func isUnseen(_ index: Int) -> Bool {
            !lines[index].isFrontMatter && [.blank, .other].contains(lines[index].layout.leaf)
        }

        /// A footnote where it is written, as the page sets the footnotes at its end
        /// (`section.footnotes`): 85% of the body's size and muted, an item of a numbered list, the
        /// first one under a rule with the section's padding and the room an item's paragraph keeps
        /// above it, the last line followed by the link back to the reference.
        private func applyFootnote(to look: inout Look, index: Int, indent: CGFloat) {
            let line = lines[index]
            let font = inline.footnoteFont
            look.font = font
            look.color = style.page.muted
            look.page = style.pageLine(for: font, lineHeight: style.typography.lineHeight)
            if let footnote = facts.footnotes[index] {
                let label = NSRange(location: line.range.location, length: footnote.textStart - line.range.location)
                look.hidden.append(label)
                look.prefix = label
                look.marker = ListMarker(kind: .number("\(footnote.number). "), x: indent, scale: CGFloat(PageTypography.footnoteScale))
                var previous = index - 1
                while previous >= 0, isUnseen(previous) { previous -= 1 }
                if previous < 0 || lines[previous].isFrontMatter || !lines[previous].layout.inFootnote {
                    look.above += (1 + CGFloat(PageTypography.footnotesPaddingTop) + CGFloat(PageTypography.blockMargin)) * scale
                    look.box = .overline(x: 0, right: 0)
                }
            }
            if line.layout.endsFootnote {
                var start = index
                while start > 0, !lines[start].layout.startsFootnote { start -= 1 }
                look.trailing = TrailingText("↩", font: NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .regular), color: style.page.accent,
                                             repeats: facts.footnotes[start]?.references ?? 1)
            }
            // The list's own margin stands under the last footnote, where the text ends with them.
            if look.margin == nil, !continuesBlock(index), nextBlock(after: index) == nil {
                look.margin = CGFloat(PageTypography.blockMargin) * scale
            }
        }

        /// The number the page shows in its gutter for line `index` (`SourcePositions.annotate`): a
        /// block has its first line's, a callout's content the line's after its title, code every
        /// line's; raw HTML, fence lines and what the page does not show have none.
        private func pageNumber(of index: Int) -> LineNumber? {
            let layout = lines[index].layout
            switch layout.leaf {
            case .fencedCode, .indentedCode:
                return LineNumber(index + 1, onBaseline: true)
            case .paragraph, .heading, .rule, .tableHeader:
                guard layout.block >= 0 else { return nil }
                let startsBlock = index == 0 || lines[index - 1].isFrontMatter || lines[index - 1].layout.block != layout.block
                return startsBlock || facts.titles[index - 1] != nil ? LineNumber(index + 1) : nil
            case .blank, .other, .html, .fenceOpening, .fenceClosing, .setextUnderline, .tableDelimiter, .tableRow:
                return nil
            }
        }

        /// Whether the next line is of the same block.
        private func continuesBlock(_ index: Int) -> Bool {
            index + 1 < lines.count && lines[index + 1].layout.block == lines[index].layout.block && lines[index].layout.block >= 0
        }

        private func headingLevel(above index: Int) -> Int? {
            guard index > 0, case .heading(let level) = lines[index - 1].layout.leaf else { return nil }
            return level
        }

        /// The indentation cmark takes off a code line, after the `prefix` of its containers: what the
        /// opening fence is indented by, or the four spaces of indented code.
        private func codeIndentation(of index: Int, after prefix: NSRange) -> [NSRange] {
            let line = lines[index]
            // The prefix scan went through the line's whole indentation: the code's own starts after
            // the containers' markers, which only quotes have.
            guard line.layout.quoteDepth == 0 else { return [] }
            var strip = 4
            if line.layout.leaf == .fencedCode {
                var opening = index
                while opening > 0, lines[opening].layout.leaf != .fenceOpening, lines[opening - 1].layout.block == line.layout.block { opening -= 1 }
                strip = leadingSpaces(of: opening)
            } else if line.layout.listDepth > 0 {
                return []
            }
            let count = min(strip, leadingSpaces(of: index))
            return count > 0 ? [NSRange(location: line.range.location, length: count)] : []
        }

        private func leadingSpaces(of index: Int) -> Int {
            let line = lines[index]
            var count = 0
            while count < line.range.length, text.character(at: line.range.location + count) == 0x20 { count += 1 }
            return count
        }

        /// The page reads a line break inside a paragraph, and between the lines of one text of raw
        /// HTML, as a space: the line is laid out with the next one, its break a blank of a space's
        /// width, or of none where a space is there already or nothing shows on one side.
        private func applySoftBreak(to look: inout Look, index: Int) {
            guard facts.softBreaks.contains(index) else { return }
            let line = lines[index]
            // A definition's line shows nothing: no space stands between it and the text after it.
            if let definition = facts.definitions[index], line.layout.item == nil, definition.location <= NSMaxRange(look.prefix) {
                look.softBreak = 0
                return
            }
            let space = InlineStyle.width(of: " ", in: look.font ?? style.body)
            if line.layout.leaf == .html {
                let run = facts.run(holding: index)
                let showsAfter = run.contains { $0 > index && Facts.showsText(lines[$0], in: text) }
                look.softBreak = Facts.showsText(line, in: text) && showsAfter && !endsWithSpace(line) ? space : 0
            } else {
                look.softBreak = endsWithSpace(line) ? 0 : space
            }
        }

        private func endsWithSpace(_ line: MarkdownHighlighter.SourceLine) -> Bool {
            line.range.length > 0 && [0x20, 0x09].contains(text.character(at: NSMaxRange(line.range) - 1))
        }

        /// A callout's padding above its first line and under its last, the room between its title
        /// and its content, and the title itself.
        private func applyCallouts(to look: inout Look, index: Int) {
            let line = lines[index]
            let vertical = CGFloat(PageTypography.calloutPaddingVertical) * scale
            for callout in callouts where NSLocationInRange(line.range.location, callout.range) {
                let isFirst = callout.range.location == line.range.location
                let isLast = NSMaxRange(callout.range) <= NSMaxRange(line.range)
                var endsHere = isLast
                if isFirst {
                    look.above += vertical
                    // The title: after the icon, in the role's color, semibold.
                    let title = facts.titles[index]
                    let titleStart = title?.start ?? line.range.location
                    let range = NSRange(location: titleStart, length: max(0, NSMaxRange(line.range) - titleStart))
                    let hasTitle = !text.substring(with: range).trimmingCharacters(in: .whitespaces).isEmpty
                    look.callout = CalloutTitle(type: callout.type, x: look.indent, defaultTitle: hasTitle ? nil : title?.defaultTitle ?? Callouts.defaultTitle(for: callout.type),
                                                isOpen: title?.fold.map { $0 == .open })
                    look.indent += InlineStyle.calloutIconSize * scale + CGFloat(PageTypography.calloutTitleGap) * scale
                    look.font = style.calloutTitleFont
                    look.color = style.calloutColor(for: Callouts.role(for: callout.type))
                    look.hidden.append(NSRange(location: line.range.location, length: titleStart - line.range.location))
                    if !isLast {
                        // The title is a block of its own on the page: no margin of the paragraph it is
                        // written in, the content's 8 px above what follows; folded shut, nothing follows.
                        look.margin = nil
                        if title?.fold == .closed {
                            endsHere = true
                        } else {
                            look.below += CGFloat(PageTypography.calloutContentMargin) * scale
                        }
                    }
                }
                if endsHere {
                    look.below += vertical
                    look.endingCallouts.append(callout.depth - 1)
                }
            }
        }

        // MARK: Writing

        /// The next line after `index` that is not blank.
        private func nextBlock(after index: Int) -> Int? {
            var next = index + 1
            while next < lines.count {
                if !isUnseen(next) { return next }
                next += 1
            }
            return nil
        }

        /// How tall a revealed blank line stands: it takes the room of the margin it is in, so that
        /// the caret entering it moves nothing, and at least the source font's own line.
        private func revealedBlankHeight(margin: CGFloat) -> CGFloat {
            let natural = style.naturalLineHeight(of: style.regular)
            let body = style.pageLine(for: style.body, lineHeight: style.typography.lineHeight).height
            return margin >= natural ? min(margin, body) : natural
        }

        /// The room under line `index`: its block's own, and when it ends its block the page's margin
        /// to the next one, less what the revealed blank lines in that margin take.
        private mutating func gap(after index: Int) -> BlockGap? {
            let look = look(index)
            guard !look.isBlank else { return nil }
            var outside = look.margin ?? 0
            var shared = 0
            if let next = nextBlock(after: index) {
                // A figure has a margin above it too (`figure.mermaid`, `p.math`).
                if facts.figures.contains(next), look.margin != nil { outside = max(outside, CGFloat(PageTypography.blockMargin) * scale) }
                let following = self.look(next).levels
                while shared < look.levels.count, shared < following.count, look.levels[shared] == following[shared] { shared += 1 }
                if next > index + 1 {
                    var taken: CGFloat = 0
                    for blank in (index + 1)..<next where isRevealed(blank) && lines[blank].layout.leaf == .blank {
                        taken += revealedBlankHeight(margin: outside)
                    }
                    outside = max(0, outside - taken)
                }
            }
            guard look.below > 0 || outside > 0 else { return nil }
            // A revealed line keeps the room and loses the decoration.
            guard !isRevealed(index) else { return BlockGap(inside: 0, outside: look.below + outside, shared: 0) }
            // Where callouts end, each level reaches as far as its own padding: an inner callout's box
            // stops above the padding of the one around it, and the block's own box above both.
            var reaches: [CGFloat] = []
            if !look.endingCallouts.isEmpty {
                let padding = CGFloat(PageTypography.calloutPaddingVertical) * scale
                let own = look.below - padding * CGFloat(look.endingCallouts.count)
                reaches = look.levels.indices.map { level in
                    level < shared ? look.below : own + padding * CGFloat(look.endingCallouts.filter { $0 >= level }.count)
                }
                reaches.append(own)
                if reaches.allSatisfy({ $0 == look.below }) { reaches = [] }
            }
            return BlockGap(inside: look.below, outside: outside, shared: shared, reaches: reaches)
        }

        /// The margin a blank line stands in: the one under the block before it.
        private mutating func margin(around blank: Int) -> CGFloat {
            var previous = blank - 1
            while previous >= 0, isUnseen(previous) { previous -= 1 }
            guard previous >= 0 else { return 0 }
            let look = look(previous)
            var margin = look.margin ?? 0
            if let next = nextBlock(after: previous), facts.figures.contains(next), look.margin != nil { margin = max(margin, CGFloat(PageTypography.blockMargin) * scale) }
            return margin
        }

        /// Writes the block attributes of the lines in `range`.
        mutating func apply(to storage: NSTextStorage, in range: NSRange, resolved: inout Resolved) {
            guard !lines.isEmpty, range.length > 0 else { return }
            var index = line(at: range.location)
            while index < lines.count, lines[index].range.location < NSMaxRange(range) {
                defer { index += 1 }
                let paragraph = paragraph(index)
                guard paragraph.length > 0 else { continue }
                let look = look(index)
                if isRevealed(index) {
                    // The source look in the line box its block has on the page, the text centered in
                    // it; a line that shows nothing of its own on the page gets the body's.
                    let body = style.pageLine(for: style.body, lineHeight: style.typography.lineHeight).height
                    let height = look.isBlank ? revealedBlankHeight(margin: margin(around: index))
                        : (look.isText ? max(look.page.height, style.naturalLineHeight(of: style.regular)) : body)
                    // Its text stays where the page has it, as far as its own markers leave room: a
                    // list item's marker shows left of the text, which does not move.
                    let lead = InlineStyle.width(of: text.substring(with: look.prefix), in: style.regular)
                    let textStart = look.indent + (look.spacers.first?.width ?? 0)
                    let source = NSMutableParagraphStyle()
                    source.firstLineHeadIndent = max(0, textStart - lead)
                    source.headIndent = source.firstLineHeadIndent + lead
                    storage.addAttributes([.pageLine: style.revealedLine(height: height), .paragraphStyle: source], range: paragraph)
                    // The source has every line's number, on its text's baseline.
                    if inline.numbersLines { storage.addAttribute(.lineNumber, value: LineNumber(index + 1, onBaseline: true), range: paragraph) }
                } else {
                    write(look, index: index, paragraph: paragraph, to: storage, resolved: &resolved)
                    if look.isUnseen { unseen.append(lines[index].range) }
                }
                let lineBreak = NSRange(location: NSMaxRange(lines[index].range), length: NSMaxRange(paragraph) - NSMaxRange(lines[index].range))
                guard lineBreak.length > 0 else { continue }
                if let width = look.softBreak, !isRevealed(index) {
                    // The break is a blank in the line: the next source line goes on in it.
                    storage.addAttribute(.spacer, value: width, range: NSRange(location: lineBreak.location, length: 1))
                    if lineBreak.length > 1 {
                        storage.addAttribute(.spacer, value: 0 as CGFloat, range: NSRange(location: lineBreak.location + 1, length: lineBreak.length - 1))
                    }
                } else if let gap = gap(after: index) {
                    storage.addAttribute(.blockGap, value: gap, range: lineBreak)
                }
            }
        }

        private func write(_ look: Look, index: Int, paragraph: NSRange, to storage: NSTextStorage, resolved: inout Resolved) {
            let line = lines[index]
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.firstLineHeadIndent = look.indent
            paragraphStyle.headIndent = look.indent
            paragraphStyle.tailIndent = -look.tail
            paragraphStyle.alignment = look.alignment
            if look.clips { paragraphStyle.lineBreakMode = .byClipping }
            var attributes: [NSAttributedString.Key: Any] = [.paragraphStyle: paragraphStyle, .pageLine: look.page]
            if let font = look.font { attributes[.font] = font }
            if let color = look.color {
                attributes[.foregroundColor] = color
            } else if look.levels.contains(where: { if case .quote = $0 { true } else { false } }) {
                // Text in a quote is muted; in a callout it keeps its color.
                attributes[.foregroundColor] = style.page.muted
            }
            if look.kern != 0 { attributes[.kern] = look.kern }
            if !look.levels.isEmpty || look.box != .none {
                attributes[.blockDecoration] = BlockDecoration(levels: look.levels, box: look.box)
            }
            // A marker has its item's color, whatever the item's first word looks like.
            if let marker = look.marker { attributes[.listMarker] = marker.colored(attributes[.foregroundColor] as? NSColor) }
            if let callout = look.callout { attributes[.calloutTitle] = callout }
            if let number = look.number { attributes[.lineNumber] = number }
            if let trailing = look.trailing { attributes[.trailingText] = trailing }
            storage.addAttributes(attributes, range: paragraph)
            if let trailing = look.trailing, trailing.repeats > 1, line.range.length > 0 {
                // A repeated ↩ has its number raised behind it, and the line holds that: on the
                // line's last character, which is in the line on screen the ↩ follows.
                let small = trailing.font.withSize(trailing.font.pointSize * CGFloat(PageTypography.footnoteReferenceScale))
                let shift = style.scriptShift(within: trailing.font)
                let ascent = CTFontGetAscent(small), descent = CTFontGetDescent(small)
                let leading = (small.pointSize * CGFloat(style.typography.lineHeight) - ascent - descent) / 2
                storage.addAttribute(.lineReach, value: LineReach(above: max(0, shift + leading + ascent), below: max(0, descent + leading - shift)),
                                     range: NSRange(location: NSMaxRange(line.range) - 1, length: 1))
            }
            for spacer in look.spacers where NSMaxRange(spacer.range) <= NSMaxRange(paragraph) {
                storage.addAttribute(.spacer, value: spacer.width, range: spacer.range)
            }
            resolved.hidden += look.hidden.filter { $0.length > 0 }
            if look.above > 0 {
                // On the first character that shows, which is in the paragraph's own first line: the
                // markers a paragraph starts with are laid out at the end of the line before.
                var first = line.range.location
                for range in MarkerIndex.merged(look.hidden) where NSLocationInRange(first, range) { first = NSMaxRange(range) }
                first = min(first, NSMaxRange(paragraph) - 1)
                storage.addAttribute(.spaceAbove, value: look.above, range: NSRange(location: first, length: 1))
            }
        }
    }

    // MARK: - Inline

    /// The look of what stands in a line: everything a token styles inside its block.
    private func applyInline(_ tokens: [MarkdownHighlighter.Token], to storage: NSTextStorage, text: NSString, revealed: NSRange) {
        for token in tokens where !NSLocationInRange(token.range.location, revealed) && NSMaxRange(token.range) <= text.length {
            switch token.kind {
            case .strong:
                addTrait(.boldFontMask, to: storage, in: token.range)
                if let color = style.page.strong { storage.addAttribute(.foregroundColor, value: color, range: token.range) }
            case .emphasis:
                addTrait(.italicFontMask, to: storage, in: token.range)
            case .strikethrough:
                storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: token.range)
            case .inlineCode:
                styleCode(token.range, open: token.markers.first, close: token.markers.count == 2 ? token.markers.last : nil, in: storage)
            case .link(let destination), .autolink(let destination):
                storage.addAttributes([.foregroundColor: style.page.accent, .link: destination], range: token.range)
            case .footnoteReference:
                // Its number is drawn in `reserveReplacements`; a click goes to the footnote.
                let label = NSRange(location: token.range.location + 2, length: max(0, token.range.length - 3))
                storage.addAttributes([.foregroundColor: style.page.accent, .link: "#fn-" + text.substring(with: label)], range: token.range)
            case .footnoteDefinition, .linkDefinition:
                storage.addAttribute(.foregroundColor, value: style.page.muted, range: token.range)
            case .html(let element, let attributes):
                apply(html: element, attributes: attributes, token: token, to: storage)
            case .tableRow(_, let isHeader, let pipes):
                for pipe in pipes where pipe < text.length {
                    storage.addAttribute(.foregroundColor, value: style.page.muted, range: NSRange(location: pipe, length: 1))
                }
                if isHeader { addTrait(.boldFontMask, to: storage, in: token.range) }
            case .math(let display) where !(display && token.markers.isEmpty):
                storage.addAttributes([.font: style.codeFont(within: font(at: token.range.location, in: storage)), .foregroundColor: style.code], range: token.range)
            case .heading, .headingUnderline, .image, .listItem, .quote, .callout, .rule, .fence, .code, .math, .mathFence, .frontMatter, .tableDelimiter, .escape:
                break
            }
            for marker in token.markers where NSMaxRange(marker) <= text.length {
                storage.addAttribute(.foregroundColor, value: style.page.muted, range: marker)
            }
        }
    }

    /// Inline code as the page's `code`: the mono font at 85% of the text around it, in a rounded box
    /// (`InlineLayoutManager` draws it) with `.4em` of padding at each end. The first backtick of the
    /// opening run and the last of the closing one stand for that padding, as blanks of its width.
    private func styleCode(_ range: NSRange, open: NSRange?, close: NSRange?, in storage: NSTextStorage) {
        let codeFont = style.codeFont(within: font(at: range.location, in: storage))
        var attributes: [NSAttributedString.Key: Any] = [.font: codeFont, .codeBox: true]
        if let color = style.page.codeForeground { attributes[.foregroundColor] = color }
        storage.addAttributes(attributes, range: range)
        guard let open, let close, open.length > 0, close.length > 0 else { return }
        let padding = CGFloat(PageTypography.codePaddingHorizontal) * codeFont.pointSize
        storage.addAttribute(.spacer, value: padding, range: NSRange(location: open.location, length: 1))
        storage.addAttribute(.spacer, value: padding, range: NSRange(location: NSMaxRange(close) - 1, length: 1))
    }

    /// What HTML can look like in a text view: the common inline tags map to font traits, colors
    /// and offsets on the element's content. The tags themselves are markers.
    private func apply(html element: String?, attributes: [String: String], token: MarkdownHighlighter.Token, to storage: NSTextStorage) {
        guard let element, token.markers.count == 2 else { return }
        let content = NSRange(location: NSMaxRange(token.markers[0]), length: token.markers[1].location - NSMaxRange(token.markers[0]))
        guard content.length > 0 else { return }
        switch element {
        case "b", "strong":
            addTrait(.boldFontMask, to: storage, in: content)
            if let color = style.page.strong { storage.addAttribute(.foregroundColor, value: color, range: content) }
        case "i", "em", "cite", "dfn", "var":
            addTrait(.italicFontMask, to: storage, in: content)
        case "u", "ins":
            storage.addAttribute(.underlineStyle, value: NSUnderlineStyle.single.rawValue, range: content)
        case "s", "del", "strike":
            storage.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: content)
        case "code", "samp", "tt":
            styleCode(token.range, open: token.markers[0], close: token.markers[1], in: storage)
        case "kbd":
            storage.addAttributes([.font: style.codeFont(within: font(at: content.location, in: storage)), .backgroundColor: codeBackground], range: content)
        case "mark":
            storage.addAttribute(.backgroundColor, value: style.page.mark, range: content)
        case "sup", "sub":
            // `font-size: smaller` and `vertical-align: super` or `sub`, as WebKit sets them, and the
            // room the raised or lowered text's own line box takes of the line.
            let around = font(at: content.location, in: storage)
            let script = style.scriptFont(within: around)
            let shift = style.scriptShift(within: around, lowered: element == "sub")
            storage.addAttributes([.font: script, .baselineOffset: shift, .lineReach: lineReach(of: script, shift: shift, at: content.location, in: storage)], range: content)
        case "a":
            storage.addAttribute(.foregroundColor, value: style.page.accent, range: content)
            if let destination = attributes["href"], !destination.isEmpty {
                storage.addAttribute(.link, value: destination, range: content)
            }
        case "h1", "h2", "h3", "h4", "h5", "h6":
            let level = Int(element.dropFirst()) ?? 6
            storage.addAttributes([.font: headingFont(level: level), .foregroundColor: level == 6 ? style.page.muted : style.page.heading], range: content)
        default:
            break
        }
    }

    /// How far the line box of text set in `font`, `shift` above the baseline of the line it stands in,
    /// reaches above that baseline and under it. Its line height is the block's, as a multiple of its
    /// own size (CSS inherits the number).
    private func lineReach(of font: NSFont, shift: CGFloat, at location: Int, in storage: NSTextStorage) -> LineReach {
        var multiple = CGFloat(style.typography.lineHeight)
        if location < storage.length, let line = storage.attribute(.pageLine, at: location, effectiveRange: nil) as? PageLine, line.height > 0 {
            // The block's font is the one its paragraph starts in.
            let block = self.font(at: storage.mutableString.paragraphRange(for: NSRange(location: location, length: 0)).location, in: storage)
            if block.pointSize > 0 { multiple = line.height / block.pointSize }
        }
        let ascent = CTFontGetAscent(font), descent = CTFontGetDescent(font)
        let leading = (font.pointSize * multiple - ascent - descent) / 2
        return LineReach(above: max(0, shift + leading + ascent), below: max(0, descent + leading - shift))
    }

    /// What the page writes itself where the source says something else: the number of a footnote
    /// reference (footnotes count in the order they are first referred to, whatever their labels are)
    /// and the emoji of a shortcode (`:tada:`). Each is a small picture of that text
    /// (`textPicture`) on one character of the source, the rest of which hides. Shortcodes are read
    /// where the page reads them: in text, not in code, formulas, destinations or tags.
    private func reserveReplacements(_ tokens: [MarkdownHighlighter.Token], facts: Facts, in storage: NSTextStorage, revealed: NSRange, range: NSRange,
                                     resolved: inout Resolved) {
        let text = storage.string as NSString
        var protected: [NSRange] = []
        for token in tokens where NSMaxRange(token.range) <= text.length {
            switch token.kind {
            case .footnoteReference:
                protected.append(token.range)
                guard token.range.length > 3, !NSLocationInRange(token.range.location, revealed), let number = facts.references[token.range.location] else { continue }
                let label = NSRange(location: token.range.location + 2, length: token.range.length - 3)
                let around = font(at: token.range.location, in: storage)
                let small = around.withSize(around.pointSize * CGFloat(PageTypography.footnoteReferenceScale))
                let shift = style.scriptShift(within: around)
                let color = style.resolvedAccent
                storage.addAttributes([.mathPicture: Self.textPicture(String(number), font: small, color: color, raise: shift),
                                       .lineReach: lineReach(of: small, shift: shift, at: label.location, in: storage)],
                                      range: NSRange(location: label.location, length: 1))
                resolved.hidden += MarkerIndex.excluding(label.location, from: label)
            case .inlineCode, .code, .fence, .math, .mathFence, .frontMatter, .linkDefinition, .image:
                protected.append(token.range)
            default:
                break
            }
            protected += token.markers
        }
        guard text.range(of: ":", options: [], range: range).location != NSNotFound else { return }
        protected = MarkerIndex.merged(protected.filter { $0.length > 0 })
        /// Whether `match` reaches into something that is no text of the page's.
        func isProtected(_ match: NSRange) -> Bool {
            var low = 0
            var high = protected.count - 1
            while low <= high {
                let mid = (low + high) / 2
                if NSMaxRange(protected[mid]) <= match.location {
                    low = mid + 1
                } else if protected[mid].location >= NSMaxRange(match) {
                    high = mid - 1
                } else {
                    return true
                }
            }
            return false
        }
        for part in Self.complement(of: revealed, in: range) where part.length > 0 {
            for match in EmojiShortcodes.matches(in: text, range: part) where !isProtected(match.range) {
                let line = facts.lines.isEmpty ? nil : facts.lines[facts.line(at: match.range.location)]
                // Not in what the page does not show or shows as written.
                if let line, line.isFrontMatter || line.layout.leaf == .other { continue }
                storage.addAttribute(.mathPicture, value: Self.textPicture(match.emoji, font: font(at: match.range.location, in: storage)),
                                     range: NSRange(location: match.range.location, length: 1))
                resolved.hidden += MarkerIndex.excluding(match.range.location, from: match.range)
            }
        }
    }

    // MARK: - Pictures

    /// How wide the paragraph at `location` can set a picture.
    private func room(at location: Int, in storage: NSTextStorage, textWidth: CGFloat) -> CGFloat {
        guard storage.length > 0 else { return max(40, textWidth) }
        let paragraph = storage.attribute(.paragraphStyle, at: min(location, storage.length - 1), effectiveRange: nil) as? NSParagraphStyle
        return max(40, textWidth - (paragraph?.headIndent ?? 0) + (paragraph?.tailIndent ?? 0))
    }

    /// An image whose picture is here stands in its text as the page's `<img>` does: on the baseline,
    /// as wide as it is unless the column is narrower, in place of its source, which hides but for the
    /// character the picture rides on. A revealed paragraph keeps the first picture it has (`loaded`,
    /// which fetches nothing) under its source: nothing below the caret moves far as it passes a picture.
    private func reserveImages(_ tokens: [MarkdownHighlighter.Token], in storage: NSTextStorage, pictures: Pictures, revealed: NSRange,
                               textWidth: CGFloat, resolved: inout Resolved) {
        let text = storage.string as NSString
        var decorated: Set<Int> = []
        for token in tokens {
            guard case .image(let destination) = token.kind, token.range.length > 0, NSMaxRange(token.range) <= text.length else { continue }
            let paragraph = text.paragraphRange(for: token.range)
            let isRevealed = Self.touches(revealed, paragraph)
            guard let image = isRevealed ? pictures.loadedImages(destination) : pictures.images(destination),
                  image.size.width > 0, image.size.height > 0 else { continue }
            let available = room(at: token.range.location, in: storage, textWidth: textWidth)
            // As the page sizes an `<img>`: its own size, the column's width at most, nothing rounded.
            let scale = min(1, available / image.size.width)
            let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            if isRevealed {
                guard !decorated.contains(paragraph.location) else { continue }
                decorated.insert(paragraph.location)
                storage.addAttribute(.inlineImage, value: InlineImage(image: image, size: size), range: NSRange(location: NSMaxRange(paragraph) - 1, length: 1))
            } else {
                storage.addAttribute(.mathPicture, value: MathPicture(image: image, size: size), range: NSRange(location: token.range.location, length: 1))
                resolved.images.insert(token.range.location)
            }
        }
    }

    /// The lines of a block drawn as one picture, from its first line through the paragraph of the
    /// character the picture rides on (`anchor`): nothing but the picture's own height, the picture
    /// where the page has it, `outdent` left of where the anchor's line starts. All of them, not the
    /// anchor's alone: hidden lines are laid out at the end of the line before them, but at the text's
    /// start there is none, and the first line's look is then the picture's line's. `number` is the
    /// line number the page shows for the block.
    private func setPictureLines(_ block: NSRange, anchor: Int, alignment: NSTextAlignment, outdent: CGFloat = 0, number: LineNumber? = nil,
                                 line box: PageLine = .collapsed, in storage: NSTextStorage) {
        let line = mutableParagraphStyle(at: anchor, in: storage)
        line.alignment = alignment
        line.lineBreakMode = .byWordWrapping
        line.firstLineHeadIndent = max(0, line.firstLineHeadIndent - outdent)
        line.headIndent = max(0, line.headIndent - outdent)
        storage.addAttributes([.paragraphStyle: line, .pageLine: box], range: block)
        for key in [NSAttributedString.Key.spaceAbove, .lineNumber, .trailingText, .lineReach] {
            storage.removeAttribute(key, range: block)
        }
        if let number { storage.addAttribute(.lineNumber, value: number, range: block) }
    }

    /// A mermaid fence outside `revealed` whose picture is ready is the picture, centered like the
    /// page's figure: it rides on the closing fence's first character, the rest of the block hides
    /// (`MarkerIndex`) and its lines but the last collapse.
    private func reserveDiagrams(_ blocks: [FencedBlock], in storage: NSTextStorage, pictures: Pictures, revealed: NSRange, textWidth: CGFloat, resolved: inout Resolved) {
        let text = storage.string as NSString
        for block in blocks where block.isDiagram {
            guard block.range.length > 0, NSMaxRange(block.range) <= text.length, let closing = block.closing, closing < text.length,
                  !Self.touches(revealed, block.range),
                  let image = pictures.diagrams(MermaidRenderer.key(for: block.lines.joined(separator: "\n"))), image.size.width > 0, image.size.height > 0 else { continue }
            let whole = text.paragraphRange(for: block.range)
            storage.removeAttribute(.blockDecoration, range: whole)
            // The figure has the room of what its block stands in, not that of a code box's inside.
            let padding = (CGFloat(PageTypography.codeBlockPadding) + (style.typography.bordersCodeBlocks ? 1 : 0)) * self.scale
            // The page's figure is a line of the body's with the drawing standing on its baseline: the
            // line's room under the baseline is under the drawing.
            let body = style.pageLine(for: style.body, lineHeight: style.typography.lineHeight)
            setPictureLines(whole, anchor: closing, alignment: .center, outdent: padding, line: body, in: storage)
            let scale = min(1, room(at: closing, in: storage, textWidth: textWidth) / image.size.width)
            let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
            storage.addAttribute(.mathPicture, value: MathPicture(image: image, size: size), range: NSRange(location: closing, length: 1))
            resolved.diagrams.insert(block.range.location)
        }
    }

    /// A table, or the front matter, that is drawn as a picture: its lines' characters, the first of
    /// its last line, which the picture rides on, the room its line has (`available`), the room the
    /// picture has (`wide`: more than the line's for a table that may stand past it, in `reach`),
    /// and the picture.
    fileprivate struct TablePicture {
        let block: NSRange
        let anchor: Int
        let isFrontMatter: Bool
        let available: CGFloat
        let wide: CGFloat
        let reach: InlineLayout.WideRoom?
        let image: NSImage
    }

    /// The tables of `tables` outside `revealed` whose pictures are ready, each asked for at the width
    /// its paragraph has (the lines' own look must be in `storage` already), or at `tableRoom`'s when
    /// it has the column to itself: a table in a list, a quote or a callout keeps to its paragraph, as
    /// on the page (`.markdown-body > table`), and so does the front matter.
    private func tablePictures(of tables: [[MarkdownHighlighter.SourceLine]], in storage: NSTextStorage, pictures: Pictures, revealed: NSRange,
                               textWidth: CGFloat, tableRoom: InlineLayout.WideRoom?) -> [TablePicture] {
        let text = storage.string as NSString
        return tables.compactMap { table in
            guard let first = table.first, let last = table.last else { return nil }
            let start = first.range.location
            let block = NSRange(location: start, length: NSMaxRange(last.range) - start)
            guard block.length > 0, NSMaxRange(block) <= text.length, last.range.length > 0, !Self.touches(revealed, block) else { return nil }
            let available = floor(room(at: start, in: storage, textWidth: textWidth))
            let reach = first.isFrontMatter || available < floor(textWidth) ? nil : tableRoom
            let wide = max(available, floor(reach?.width ?? 0))
            guard let image = pictures.tables(text.substring(with: block), wide), image.size.width > 0, image.size.height > 0 else { return nil }
            return TablePicture(block: block, anchor: last.range.location, isFrontMatter: first.isFrontMatter, available: available, wide: wide, reach: reach, image: image)
        }
    }

    /// A table outside `revealed` whose picture is ready is that picture, the page's own table drawn
    /// by WebKit at the width the text has: it rides on the first character of the table's last line,
    /// the rest hides and the other lines collapse.
    private func reserveTables(_ tables: [TablePicture], facts: Facts, in storage: NSTextStorage, pictures: Pictures, resolved: inout Resolved) {
        let text = storage.string as NSString
        for table in tables {
            let block = table.block
            let start = block.location
            let anchor = table.anchor
            let available = table.available
            let image = table.image
            // Nothing in the table is laid out but the picture: a blank or a picture of a cell would be
            // a glyph of a width among the hidden ones, a line of its own.
            for key in [NSAttributedString.Key.spacer, .mathPicture, .codeBox, .inlineImage] {
                storage.removeAttribute(key, range: block)
            }
            resolved.images = resolved.images.filter { !NSLocationInRange($0, block) }
            resolved.math = resolved.math.filter { !NSLocationInRange($0.key, block) }
            // The page numbers a table by its first line; the folded front matter has no number.
            let number = numbersLines && !table.isFrontMatter ? LineNumber(facts.line(at: start) + 1) : nil
            setPictureLines(NSRange(location: start, length: NSMaxRange(text.paragraphRange(for: NSRange(location: anchor, length: 0))) - start),
                            anchor: anchor, alignment: .left, number: number, in: storage)
            // A table too wide for its room is drawn whole and scrolls sideways in that room, as in its
            // box on the page; any other picture wider than the room (one drawn for another width,
            // standing in during a resize) is scaled to it.
            let whole = MathPicture(image: image, size: image.size)
            let wide = table.wide
            let scrolls = image.size.width > wide + 0.5 && pictures.scrollsSideways(image)
            var picture = scrolls ? whole.seen(through: wide, bar: CGFloat(PageTypography.tableScrollbar) * scale) : whole.fitted(to: wide)
            // With more room than its line has, a table wider than the line stands past it, where the
            // page sets it: its anchor takes the line.
            if let reach = table.reach, picture.shownWidth > available + 0.5 {
                picture = picture.reaching(past: available, lead: InlineLayout.lead(ofTable: picture.shownWidth, column: available, in: reach, scale: scale))
            }
            storage.addAttribute(.mathPicture, value: picture, range: NSRange(location: anchor, length: 1))
            resolved.tables.insert(start)
            // All of the block hides but the character the picture rides on, whatever hid it before
            // (the front matter's lines are hidden while its picture is on its way).
            resolved.hidden = resolved.hidden.flatMap { NSLocationInRange(anchor, $0) ? MarkerIndex.excluding(anchor, from: $0) : [$0] }
            resolved.hidden += MarkerIndex.excluding(anchor, from: block)
        }
    }

    /// A formula outside `revealed` whose picture is ready is drawn in place of its TeX. The picture
    /// rides on one character, the anchor: the opening dollar, or for a `$$` or ```math block the
    /// closing fence's first character, so that the block's other lines (hidden, they attach to the
    /// previous line) collapse and the anchor's paragraph keeps its newline. `MarkerIndex` hides the
    /// rest and `ThemedTextView` lays the anchor out as a box of the picture's size. A display formula
    /// alone on its line is centered; a block also loses its code look.
    private func reserveMath(_ tokens: [MarkdownHighlighter.Token], blocks: [FencedBlock], in storage: NSTextStorage, pictures: Pictures, revealed: NSRange,
                             textWidth: CGFloat, resolved: inout Resolved) {
        let text = storage.string as NSString
        for token in tokens {
            guard case .math(let display) = token.kind, token.markers.count == 2, NSMaxRange(token.range) <= text.length, !Self.touches(revealed, token.range) else { continue }
            let open = NSMaxRange(token.markers[0])
            let tex = text.substring(with: NSRange(location: open, length: max(0, token.markers[1].location - open))).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !tex.isEmpty, let picture = pictures.math(tex, display) else { continue }
            let paragraph = text.paragraphRange(for: token.range)
            let anchor = token.range.location
            storage.addAttribute(.mathPicture, value: picture.fitted(to: room(at: anchor, in: storage, textWidth: textWidth)), range: NSRange(location: anchor, length: 1))
            if display, text.substring(with: paragraph).trimmingCharacters(in: .whitespacesAndNewlines) == text.substring(with: token.range) {
                // The page's display formula is a block: its paragraph is as tall as the formula.
                setAlignment(.center, of: paragraph, in: storage)
                storage.addAttribute(.pageLine, value: PageLine.collapsed, range: paragraph)
            }
            resolved.math[anchor] = anchor
        }
        for block in blocks where block.isMath {
            let tex = block.lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard let closing = block.closing, closing < text.length, !tex.isEmpty, !Self.touches(revealed, block.range), let picture = pictures.math(tex, true) else { continue }
            let whole = text.paragraphRange(for: block.range)
            storage.removeAttribute(.blockDecoration, range: whole)
            let last = text.paragraphRange(for: NSRange(location: closing, length: 0))
            let centered = mutableParagraphStyle(at: last.location, in: storage)
            centered.alignment = .center
            centered.lineBreakMode = .byWordWrapping
            centered.firstLineHeadIndent = 0
            centered.headIndent = 0
            centered.tailIndent = 0
            // The page's display formula is a block as tall as the formula itself. The block's hidden
            // lines get the same look: at the text's start they are laid out with the formula's line.
            storage.addAttributes([.paragraphStyle: centered, .pageLine: PageLine.collapsed], range: whole)
            storage.removeAttribute(.spaceAbove, range: whole)
            // The paragraph a `$$` block is has its first line's number on the page; a fence has none.
            let number = storage.attribute(.lineNumber, at: block.range.location, effectiveRange: nil) as? LineNumber
            storage.removeAttribute(.lineNumber, range: whole)
            if let number, !number.onBaseline { storage.addAttribute(.lineNumber, value: number, range: whole) }
            storage.addAttribute(.mathPicture, value: picture.fitted(to: room(at: closing, in: storage, textWidth: textWidth)), range: NSRange(location: closing, length: 1))
            resolved.math[block.range.location] = closing
        }
    }

    /// Every fenced block in order: ``` and ~~~ fences with their info string, `$$` blocks as `math`.
    static func fencedBlocks(in tokens: [MarkdownHighlighter.Token], text: NSString) -> [FencedBlock] {
        var blocks: [FencedBlock] = []
        var open: (start: Int, info: String)?
        var end = 0
        var lines: [String] = []
        for token in tokens {
            switch token.kind {
            case .fence, .mathFence:
                if let current = open {
                    blocks.append(FencedBlock(range: NSRange(location: current.start, length: NSMaxRange(token.range) - current.start), info: current.info, lines: lines, closing: token.range.location))
                    open = nil
                } else {
                    let info: String
                    if token.kind == .mathFence {
                        info = "math"
                    } else {
                        let markerEnd = token.markers.first.map { NSMaxRange($0) } ?? token.range.location
                        info = text.substring(with: NSRange(location: markerEnd, length: max(0, NSMaxRange(token.range) - markerEnd)))
                    }
                    open = (token.range.location, info)
                    end = NSMaxRange(token.range)
                    lines = []
                }
            case .code, .math:
                guard open != nil else { continue }
                lines.append(text.substring(with: token.range))
                end = NSMaxRange(token.range)
            default:
                break
            }
        }
        if let current = open {
            blocks.append(FencedBlock(range: NSRange(location: current.start, length: max(end, current.start) - current.start), info: current.info, lines: lines, closing: nil))
        }
        return blocks
    }
}
