import AppKit
import Testing
import UncialCore
@testable import Uncial

/// The look Live Preview gives the lines the caret is not on: the rendered page's, from the theme's
/// own measures (here GitHub's: a 16 px body at 1.5, headings in em, a quarter-em quote border).
@MainActor
@Suite struct InlineStyleTests {
    private let style = EditorStyle(theme: .github, isDark: false)

    /// `text` styled, and what the styling hides beyond the tokens' markers.
    private func styled(_ text: String, revealed: NSRange = NSRange(location: 0, length: 0), textWidth: CGFloat = 600,
                        images: (String) -> NSImage? = { _ in nil }, loadedImages: (String) -> NSImage? = { _ in nil },
                        tables: (String, CGFloat) -> NSImage? = { _, _ in nil }) -> (storage: NSTextStorage, resolved: InlineStyle.Resolved) {
        let storage = NSTextStorage(string: text, attributes: style.baseAttributes)
        let resolved = InlineStyle(style: style).apply(MarkdownHighlighter.tokens(in: text), to: storage, images: images, loadedImages: loadedImages,
                                                       tables: tables, revealed: revealed, textWidth: textWidth)
        return (storage, resolved)
    }

    private func storage(_ text: String) -> NSTextStorage {
        styled(text).storage
    }

    private func font(_ storage: NSTextStorage, _ index: Int) -> NSFont {
        storage.attribute(.font, at: index, effectiveRange: nil) as! NSFont
    }

    private func color(_ storage: NSTextStorage, _ index: Int) -> NSColor? {
        storage.attribute(.foregroundColor, at: index, effectiveRange: nil) as? NSColor
    }

    private func paragraph(_ storage: NSTextStorage, _ index: Int) -> NSParagraphStyle? {
        storage.attribute(.paragraphStyle, at: index, effectiveRange: nil) as? NSParagraphStyle
    }

    private func decoration(_ storage: NSTextStorage, _ index: Int) -> BlockDecoration? {
        storage.attribute(.blockDecoration, at: index, effectiveRange: nil) as? BlockDecoration
    }

    private func line(_ storage: NSTextStorage, _ index: Int) -> PageLine? {
        storage.attribute(.pageLine, at: index, effectiveRange: nil) as? PageLine
    }

    private func gap(_ storage: NSTextStorage, _ index: Int) -> BlockGap? {
        storage.attribute(.blockGap, at: index, effectiveRange: nil) as? BlockGap
    }

    private func number(_ storage: NSTextStorage, _ key: NSAttributedString.Key, _ index: Int) -> CGFloat? {
        (storage.attribute(key, at: index, effectiveRange: nil) as? NSNumber).map { CGFloat($0.doubleValue) }
    }

    private func isHidden(_ resolved: InlineStyle.Resolved, _ index: Int) -> Bool {
        resolved.hidden.contains { NSLocationInRange(index, $0) }
    }

    @Test func listsFencedBlocks() {
        // "```math" 0–6, "x" 8, "```" 10–12, "$$" 14–15, "y" 17, "$$" 19–20, "```mermaid" 22–31, "graph TD" 33–40 (unclosed).
        let text = "```math\nx\n```\n$$\ny\n$$\n```mermaid\ngraph TD"
        let blocks = InlineStyle.fencedBlocks(in: MarkdownHighlighter.tokens(in: text), text: text as NSString)
        #expect(blocks == [
            InlineStyle.FencedBlock(range: NSRange(location: 0, length: 13), info: "math", lines: ["x"], closing: 10),
            InlineStyle.FencedBlock(range: NSRange(location: 14, length: 7), info: "math", lines: ["y"], closing: 19),
            InlineStyle.FencedBlock(range: NSRange(location: 22, length: 19), info: "mermaid", lines: ["graph TD"], closing: nil),
        ])
        #expect(blocks.map(\.isMath) == [true, true, false] && blocks.map(\.isDiagram) == [false, false, true])
    }

    /// A line gets the line box CSS gives it: the block's line height with the font's ascent and
    /// descent centered in it. A blank line has none, and a fence line is its block's padding.
    @Test func linesTakeThePagesLineBoxes() {
        // "# Title\n" 0–7, "\n" 8, "plain\n" 9–14, "\n" 15, "```\n" 16–19, "x\n" 20–21, "```" 22–24.
        let text = storage("# Title\n\nplain\n\n```\nx\n```\n")
        let heading = style.heading(level: 1)
        #expect(line(text, 2) == style.pageLine(for: heading, lineHeight: 1.25) && line(text, 2)?.height == 40)
        #expect(line(text, 9)?.height == 24)
        let ascent = CTFontGetAscent(style.body)
        #expect(abs((line(text, 9)?.baseline ?? 0) - ((24 - ascent - CTFontGetDescent(style.body)) / 2 + ascent)) < 0.001)
        #expect(line(text, 8) == .collapsed && line(text, 15) == .collapsed)
        #expect(line(text, 16)?.height == 16 && line(text, 22)?.height == 16)
        #expect(abs((line(text, 20)?.height ?? 0) - 13.6 * 1.45) < 0.001)
    }

    /// Under a block's last line stands the page's margin to the next block, the largest of those that
    /// meet there; a heading's first two levels keep room for their divider above it.
    @Test func marginsStandUnderBlocks() {
        // "para\n" 0–4, "\n" 5, "## Two\n" 6–12, "text\n" 13–17, "\n" 18, "---\n" 19–22, "\n" 23, "- a\n" 24–27, "- b\n" 28–31, "\n" 32, "end" 33–35.
        let text = storage("para\n\n## Two\ntext\n\n---\n\n- a\n- b\n\nend")
        #expect(gap(text, 4) == BlockGap(inside: 0, outside: 24, shared: 0))
        #expect(abs((gap(text, 12)?.inside ?? 0) - (0.3 * 24 + 1)) < 0.001 && gap(text, 12)?.outside == 16)
        #expect(gap(text, 17)?.outside == 24 && gap(text, 22)?.outside == 24)
        #expect(gap(text, 27)?.outside == 4 && gap(text, 31)?.outside == 16)
        #expect(gap(text, 5) == nil && decoration(text, 6)?.box == .divider(x: 0, right: 0) && decoration(text, 19)?.box == .rule(x: 0, right: 0))
    }

    @Test func headingsAndTextLookLikeThePage() {
        // "# Title *em* `c`" 0–15 (em 9–10, c 14), "\n" 17, "###### six" 18–27 (six 25–27).
        let text = storage("# Title *em* `c`\n\n###### six")
        let h1 = font(text, 2)
        #expect(h1.pointSize == 32 && !h1.isFixedPitch && NSFontManager.shared.weight(of: h1) >= 8)
        #expect(font(text, 9).fontDescriptor.symbolicTraits.contains(.italic) && font(text, 9).pointSize == 32)
        #expect(font(text, 14).isFixedPitch && abs(font(text, 14).pointSize - 32 * 0.85) < 0.01)
        #expect(color(text, 2) == style.page.heading && color(text, 25) == style.page.muted)
        #expect(abs(font(text, 25).pointSize - 13.6) < 0.01)
        let plain = storage("plain")
        #expect(font(plain, 0) == style.body && style.body.pointSize == 16 && !style.body.isFixedPitch && color(plain, 0) == style.page.foreground)
        // The macOS theme tightens its first three heading levels.
        let system = EditorStyle(theme: .macOS, isDark: false)
        let tight = NSTextStorage(string: "## Two", attributes: system.baseAttributes)
        InlineStyle(style: system).apply(MarkdownHighlighter.tokens(in: "## Two"), to: tight)
        #expect(abs((tight.attribute(.kern, at: 3, effectiveRange: nil) as? CGFloat ?? 0) - (-0.015 * 22)) < 0.001)
    }

    @Test func inlineConstructsStyleTheirText() {
        // "**b**" 0–4, "~~s~~" 6–10, "`c`" 12–14, "[t](https://x)" 16–29, "<https://y>" 31–41, "https://z.example/p." 43–62.
        let text = storage("**b** ~~s~~ `c` [t](https://x) <https://y> https://z.example/p.")
        #expect(font(text, 2).fontDescriptor.symbolicTraits.contains(.bold) && !font(text, 2).isFixedPitch)
        #expect(text.attribute(.strikethroughStyle, at: 8, effectiveRange: nil) as? Int == NSUnderlineStyle.single.rawValue)
        #expect(text.attribute(.link, at: 17, effectiveRange: nil) as? String == "https://x" && color(text, 17) == style.page.accent)
        #expect(text.attribute(.link, at: 32, effectiveRange: nil) as? String == "https://y")
        // A bare address is a link on the page, without the full stop that ends the sentence.
        #expect(text.attribute(.link, at: 43, effectiveRange: nil) as? String == "https://z.example/p" && text.attribute(.link, at: 62, effectiveRange: nil) == nil)
    }

    /// Inline code is the page's `code`: mono at 85%, in a box the layout manager draws, with `.4em`
    /// of padding at each end where its backticks are.
    @Test func inlineCodeIsABox() {
        // "a `c` b": the backticks at 2 and 4, the code at 3.
        let text = storage("a `c` b")
        #expect(font(text, 3).isFixedPitch && abs(font(text, 3).pointSize - 13.6) < 0.001)
        #expect(text.attribute(.codeBox, at: 2, effectiveRange: nil) != nil && text.attribute(.codeBox, at: 4, effectiveRange: nil) != nil)
        #expect(text.attribute(.codeBox, at: 1, effectiveRange: nil) == nil && text.attribute(.backgroundColor, at: 3, effectiveRange: nil) == nil)
        #expect(abs((number(text, .spacer, 2) ?? 0) - 0.4 * 13.6) < 0.001 && abs((number(text, .spacer, 4) ?? 0) - 0.4 * 13.6) < 0.001)
        #expect(number(text, .spacer, 3) == nil)
    }

    /// A list's text starts 2 em in per level, where the page has it; its own indentation and marker
    /// hide, and the page's marker is drawn: a disc, a circle, squares, the number, a checkbox.
    @Test func listItemsStartWhereThePageHasThem() {
        // "- a\n" 0–3, "  - b\n" 4–9, "    - c\n" 10–17, "\n" 18, "1. one\n" 19–25, "1. two\n" 26–32, "\n" 33, "- [ ] todo\n" 34–44, "- [x] done" 45–54.
        let (text, resolved) = styled("- a\n  - b\n    - c\n\n1. one\n1. two\n\n- [ ] todo\n- [x] done")
        func marker(_ index: Int) -> ListMarker? { text.attribute(.listMarker, at: index, effectiveRange: nil) as? ListMarker }
        #expect(marker(2) == ListMarker(kind: .disc, x: 32) && marker(8) == ListMarker(kind: .circle, x: 64) && marker(16) == ListMarker(kind: .square, x: 96))
        #expect(paragraph(text, 2)?.headIndent == 32 && paragraph(text, 8)?.headIndent == 64 && paragraph(text, 16)?.firstLineHeadIndent == 96)
        #expect(isHidden(resolved, 0) && isHidden(resolved, 1) && !isHidden(resolved, 2) && isHidden(resolved, 4) && isHidden(resolved, 7) && !isHidden(resolved, 8))
        // The page counts from the list's start, whatever the source repeats.
        #expect(marker(22) == ListMarker(kind: .number("1. "), x: 32) && marker(29) == ListMarker(kind: .number("2. "), x: 32))
        // A task's box stands 1.5 em left of the text's place, the text after it; the box's room is a blank on the `[`.
        #expect(marker(40) == ListMarker(kind: .task(checked: false), x: 32, boxOffset: 2) && marker(51)?.kind == .task(checked: true))
        #expect(paragraph(text, 40)?.headIndent == 8)
        #expect(abs((number(text, .spacer, 36) ?? 0) - (12 + 4.4 + InlineStyle.width(of: " ", in: style.body))) < 0.001)
        #expect(isHidden(resolved, 34) && isHidden(resolved, 39) && !isHidden(resolved, 40))
        // Items of a tight list are a quarter em apart.
        #expect(gap(text, 3)?.outside == 0 || gap(text, 3) == nil)
        #expect(gap(text, 25)?.outside == 4)
    }

    /// Quotes are bars at their levels' places with muted text; a callout is a box from its level's
    /// place with its padding, its title after the icon's room, and nothing of it but the title when
    /// it is folded shut.
    @Test func quotesAndCalloutsAreLevels() {
        // "> q\n" 0–3, "> > n\n" 4–9, "\n" 10, "> [!tip] Hi\n" 11–22, "> body\n" 23–29, "\n" 30, "> [!Warning]-\n" 31–44, "> hidden\n" 45–53, "\n" 54, "after" 55–59.
        let (text, resolved) = styled("> q\n> > n\n\n> [!tip] Hi\n> body\n\n> [!Warning]-\n> hidden\n\nafter")
        #expect(decoration(text, 2)?.levels == [.quote(x: 0)] && decoration(text, 8)?.levels == [.quote(x: 0), .quote(x: 20)])
        #expect(paragraph(text, 2)?.headIndent == 20 && paragraph(text, 8)?.headIndent == 40 && paragraph(text, 2)?.tailIndent == -16)
        #expect(color(text, 2) == style.page.muted && color(text, 55) == style.page.foreground)
        let tip = style.calloutColor(for: .tip)
        #expect(decoration(text, 20)?.levels == [.callout(type: "tip", x: 0, right: 0)] && decoration(text, 25)?.levels == [.callout(type: "tip", x: 0, right: 0)])
        #expect(font(text, 20) == style.calloutTitleFont && color(text, 20) == tip && color(text, 25) == style.page.foreground)
        let title = text.attribute(.calloutTitle, at: 20, effectiveRange: nil) as? CalloutTitle
        #expect(title == CalloutTitle(type: "tip", x: 16, defaultTitle: nil) && text.attribute(.calloutTitle, at: 25, effectiveRange: nil) == nil)
        #expect(paragraph(text, 20)?.headIndent == 16 + 18 + 8 && paragraph(text, 25)?.headIndent == 16 && paragraph(text, 25)?.tailIndent == -16)
        // 12 px of padding above the title and under the last line, 8 px between the title and its content.
        #expect(number(text, .spaceAbove, 20) == 12 && gap(text, 22) == BlockGap(inside: 8, outside: 0, shared: 1))
        #expect(gap(text, 29)?.inside == 12 && gap(text, 29)?.outside == 16 && gap(text, 29)?.shared == 0)
        // Folded shut: the title, with the page's chevron, and its padding; the content has no line.
        let folded = text.attribute(.calloutTitle, at: 44, effectiveRange: nil) as? CalloutTitle
        #expect(folded == CalloutTitle(type: "warning", x: 16, defaultTitle: "Warning", isOpen: false))
        #expect(gap(text, 44)?.inside == 12 && line(text, 47) == .collapsed && isHidden(resolved, 47) && gap(text, 53)?.outside == 16)
        // The theme's callout colors, the system's in the macOS theme.
        #expect(style.calloutColor(for: .danger) == NSColor(rgb: Theme.github.calloutPalette!.light.danger))
        #expect(EditorStyle(theme: .macOS, isDark: false).calloutColor(for: .tip) == .systemTeal)
    }

    /// A fenced block is the page's `pre`: a box whose padding the fence lines are (their text, the
    /// language too, hidden), the code 16 px in, mono at 85%, a long line cut at the box's edge and not
    /// wrapped. Indented code has the padding around it.
    @Test func codeBlocksArePaddedBoxes() {
        // "```swift\n" 0–8, "let x\n" 9–14, "```\n" 15–18, "\n" 19, "    indented\n" 20–32, "\n" 33, "end" 34–36.
        let (text, resolved) = styled("```swift\nlet x\n```\n\n    indented\n\nend")
        let box = BlockDecoration.Box.code(x: 0, right: 0)
        #expect(decoration(text, 0)?.box == box && decoration(text, 9)?.box == box && decoration(text, 15)?.box == box && decoration(text, 34) == nil)
        #expect(isHidden(resolved, 0) && isHidden(resolved, 7) && isHidden(resolved, 15) && !isHidden(resolved, 9))
        #expect(font(text, 9).isFixedPitch && abs(font(text, 9).pointSize - 13.6) < 0.001 && paragraph(text, 9)?.headIndent == 16)
        #expect(paragraph(text, 9)?.lineBreakMode == .byClipping && paragraph(text, 9)?.tailIndent == -InlineStyle.lineFragmentPadding)
        #expect(paragraph(text, 34)?.lineBreakMode == .byWordWrapping)
        #expect(gap(text, 18)?.outside == 16 && gap(text, 14) == nil)
        // The four spaces that make it code are not the page's.
        #expect(isHidden(resolved, 20) && isHidden(resolved, 23) && !isHidden(resolved, 24))
        #expect(number(text, .spaceAbove, 24) == 16 && gap(text, 32) == BlockGap(inside: 16, outside: 16, shared: 0))
    }

    /// The page reads a line break inside a paragraph as a space and sets the lines as one text: the
    /// break is a blank of a space's width. A hard break stays a break. In raw HTML the lines of one
    /// text are joined the same way, and a line of tags alone takes no room.
    @Test func softBreaksJoinLines() {
        // "one\n" 0–3, "two  \n" 4–9, "three\n" 10–15, "\n" 16, `<p align="center">` 17–34, "\n" 35, "<b>x</b>\n" 36–44, "<i>y</i>\n" 45–53, "</p>" 54–57.
        let text = storage("one\ntwo  \nthree\n\n<p align=\"center\">\n<b>x</b>\n<i>y</i>\n</p>\n\nend")
        let space = InlineStyle.width(of: " ", in: style.body)
        #expect(number(text, .spacer, 3) == space && number(text, .spacer, 9) == nil && number(text, .spacer, 15) == nil)
        #expect(gap(text, 3) == nil && gap(text, 15)?.outside == 16)
        #expect(line(text, 17) == .collapsed && number(text, .spacer, 35) == nil)
        #expect(number(text, .spacer, 44) == space && number(text, .spacer, 53) == nil)
        #expect(paragraph(text, 39)?.alignment == .center && paragraph(text, 48)?.alignment == .center && paragraph(text, 0)?.alignment != .center)
        #expect(line(text, 54) == .collapsed && gap(text, 58)?.outside == 16)
        let facts = InlineStyle.Facts(text: "one\ntwo  \nthree\n\nend")
        #expect(facts.softBreaks == [0] && facts.joined == [NSRange(location: 0, length: 9)])
    }

    /// An image stands in its text like the page's `<img>`: on the baseline, its own size unless the
    /// column is narrower, on the first character of its source; the rest hides (`MarkerIndex`). The
    /// caret's paragraph keeps the picture it has under its source.
    @Test func imagesStandInTheirText() {
        let picture = NSImage(size: NSSize(width: 100, height: 40))
        // "![a](a.png) text\n" 0–16, "\n" 17, "end" 18–20.
        let text = "![a](a.png) text\n\nend"
        let (shown, resolved) = styled(text, images: { $0 == "a.png" ? picture : nil })
        #expect(resolved.images == [0])
        let standing = shown.attribute(.mathPicture, at: 0, effectiveRange: nil) as? MathPicture
        #expect(standing?.size == NSSize(width: 100, height: 40) && standing?.baseline == 40 && standing?.standsOnBaseline == true)
        #expect(shown.attribute(.mathPicture, at: 1, effectiveRange: nil) == nil && shown.attribute(.inlineImage, at: 16, effectiveRange: nil) == nil)
        let narrow = styled(text, textWidth: 50, images: { _ in picture }).storage
        #expect((narrow.attribute(.mathPicture, at: 0, effectiveRange: nil) as? MathPicture)?.size == NSSize(width: 50, height: 20))
        var asked = 0
        let (revealed, none) = styled(text, revealed: NSRange(location: 0, length: 17), images: { _ in asked += 1; return picture }, loadedImages: { _ in picture })
        #expect(none.images.isEmpty && asked == 0 && revealed.attribute(.mathPicture, at: 0, effectiveRange: nil) == nil)
        #expect((revealed.attribute(.inlineImage, at: 16, effectiveRange: nil) as? InlineImage)?.size == NSSize(width: 100, height: 40))
    }

    /// A table is its picture: asked for with its Markdown and the room it has, set on the first
    /// character of its last line in a line of the picture's own height; all else of it hides.
    @Test func tablesArePictures() {
        let picture = NSImage(size: NSSize(width: 120, height: 73))
        var asked: [(String, CGFloat)] = []
        // "| a | b |\n" 0–9, "|---|---|\n" 10–19, "| `c` | 2 |\n" 20–31, "\n" 32, "end" 33–35.
        let (text, resolved) = styled("| a | b |\n|---|---|\n| `c` | 2 |\n\nend", textWidth: 600, tables: { source, width in
            asked.append((source, width))
            return picture
        })
        #expect(asked.count == 1 && asked.first?.0 == "| a | b |\n|---|---|\n| `c` | 2 |" && asked.first?.1 == 600)
        #expect(resolved.tables == [0])
        #expect((text.attribute(.mathPicture, at: 20, effectiveRange: nil) as? MathPicture)?.size == NSSize(width: 120, height: 73))
        #expect(line(text, 20) == .collapsed && gap(text, 31)?.outside == 16)
        #expect(isHidden(resolved, 0) && isHidden(resolved, 9) && isHidden(resolved, 21) && !isHidden(resolved, 20) && !isHidden(resolved, 31))
        // Nothing in a cell is laid out on its own under the picture.
        #expect(text.attribute(.spacer, at: 22, effectiveRange: nil) == nil && text.attribute(.codeBox, at: 23, effectiveRange: nil) == nil)
        let revealed = styled("| a | b |\n|---|---|\n| 1 | 2 |\n\nend", revealed: NSRange(location: 0, length: 30), tables: { _, _ in picture }).resolved
        #expect(revealed.tables.isEmpty)
    }

    @Test func drawsMathInPlaceOfItsTeX() {
        let picture = MathPicture(image: NSImage(size: NSSize(width: 300, height: 60)), size: NSSize(width: 300, height: 60), baseline: 40)
        // "a $x$ b\n" 0–7 (token 2–4), "\n" 8, "$$z$$\n" 9–14, "\n" 15, "```math\n" 16–23, "y\n" 24–25, "```" 26–28.
        let text = "a $x$ b\n\n$$z$$\n\n```math\ny\n```"
        let storage = NSTextStorage(string: text, attributes: style.baseAttributes)
        var asked: [String] = []
        let resolved = InlineStyle(style: style).apply(MarkdownHighlighter.tokens(in: text), to: storage, math: { tex, display in
            asked.append("\(tex):\(display)")
            return tex == "z" ? nil : picture
        }, revealed: NSRange(location: 0, length: 0), textWidth: 200)
        #expect(asked == ["x:false", "z:true", "y:true"])
        #expect(resolved.math == [2: 2, 16: 26])
        // Fitted to the text width, baseline scaled along.
        let inline = storage.attribute(.mathPicture, at: 2, effectiveRange: nil) as? MathPicture
        #expect(inline?.size == NSSize(width: 200, height: 40) && inline?.baseline == 27)
        #expect(storage.attribute(.mathPicture, at: 9, effectiveRange: nil) == nil && storage.attribute(.mathPicture, at: 3, effectiveRange: nil) == nil)
        #expect((storage.attribute(.mathPicture, at: 26, effectiveRange: nil) as? MathPicture)?.size.width == 200)
        #expect(decoration(storage, 24) == nil && decoration(storage, 16) == nil)
        #expect(paragraph(storage, 26)?.alignment == .center && paragraph(storage, 0)?.alignment != .center)
        // A revealed formula stays TeX.
        let shown = NSTextStorage(string: text, attributes: style.baseAttributes)
        let none = InlineStyle(style: style).apply(MarkdownHighlighter.tokens(in: text), to: shown, math: { _, _ in picture }, revealed: NSRange(location: 0, length: 8), textWidth: 200)
        #expect(none.math == [9: 9, 16: 26] && shown.attribute(.mathPicture, at: 2, effectiveRange: nil) == nil)
    }

    /// The caret's lines keep the source look, SF Mono and the source coloring, in the line box their
    /// block has on the page, the text in its middle: the lines around them stay where they are. A
    /// blank line the caret is on stands in the margin it is in.
    @Test func revealedLinesKeepTheSourceLookInTheirLineBox() {
        // "# Title\n" 0–7, "\n" 8, "text `c`\n" 9–17, "\n" 18, "- item" 19–24.
        let text = "# Title\n\ntext `c`\n\n- item"
        let shown = styled(text, revealed: NSRange(location: 9, length: 9)).storage
        #expect(font(shown, 2).pointSize == 32 && font(shown, 23) == style.body)
        #expect(font(shown, 9) == style.regular && font(shown, 15) == style.regular)
        #expect(color(shown, 15) == style.code && shown.attribute(.codeBox, at: 15, effectiveRange: nil) == nil)
        #expect(line(shown, 9) == style.revealedLine(height: 24) && gap(shown, 17)?.outside == 16)
        let heading = styled(text, revealed: NSRange(location: 0, length: 8)).storage
        #expect(font(heading, 2) == style.bold && color(heading, 0) == style.accent && decoration(heading, 0) == nil)
        #expect(line(heading, 2)?.height == 40 && abs((gap(heading, 7)?.height ?? 0) - (0.3 * 32 + 1 + 16)) < 0.001)
        // The item's text stays where the page has it: its marker shows left of it.
        let item = styled(text, revealed: NSRange(location: 19, length: 6)).storage
        #expect(abs((paragraph(item, 19)?.firstLineHeadIndent ?? 0) - (32 - InlineStyle.width(of: "- ", in: style.regular))) < 0.001 && paragraph(item, 19)?.headIndent == 32)
        // A blank line takes the room of the margin it stands in, which the line before gives up.
        let blank = styled(text, revealed: NSRange(location: 18, length: 1)).storage
        #expect(line(blank, 18)?.height == 16 && gap(blank, 17) == nil && gap(shown, 17)?.outside == 16)
        #expect(InlineStyle.complement(of: NSRange(location: 8, length: 9), in: NSRange(location: 0, length: 23)) == [NSRange(location: 0, length: 8), NSRange(location: 17, length: 6)])
        #expect(InlineStyle.complement(of: NSRange(location: 0, length: 0), in: NSRange(location: 0, length: 23)) == [NSRange(location: 0, length: 23)])
    }

    /// What the page writes itself stands for its source as a picture of that text on one character,
    /// the rest hidden: the emoji of a shortcode, read where the page reads it (not in code), and a
    /// footnote's number, counted in the order of the first references whatever the labels are.
    @Test func emojiAndFootnoteNumbersStandForTheirSource() {
        // ":tada:" 0–5, "`:tada:`" 7–14, ":nosuch:" 16–23.
        let (emoji, hidden) = styled(":tada: `:tada:` :nosuch:")
        let picture = emoji.attribute(.mathPicture, at: 0, effectiveRange: nil) as? MathPicture
        #expect(picture?.isText == true && (picture?.size.width ?? 0) > 8)
        #expect(isHidden(hidden, 1) && isHidden(hidden, 5) && !isHidden(hidden, 0) && !isHidden(hidden, 6))
        #expect(emoji.attribute(.mathPicture, at: 8, effectiveRange: nil) == nil && emoji.attribute(.mathPicture, at: 16, effectiveRange: nil) == nil && !isHidden(hidden, 17))
        // A pass that changes nothing finds the very picture that is there.
        #expect(styled(":tada: `:tada:` :nosuch:").storage.attribute(.mathPicture, at: 0, effectiveRange: nil) as? MathPicture === picture)
        #expect(styled(":tada:", revealed: NSRange(location: 0, length: 6)).storage.attribute(.mathPicture, at: 0, effectiveRange: nil) == nil)

        // "a[^b] c[^a] d[^b]\n" 0–17 (labels at 3, 9, 15), "\n" 18, "[^a]: first\n" 19–30 (text 25–29), "[^b]: second\n" 31–43 (text 37–42), "    more" 44–51.
        let text = "a[^b] c[^a] d[^b]\n\n[^a]: first\n[^b]: second\n    more"
        #expect(InlineStyle.Facts(text: text).references == [1: 1, 7: 2, 13: 1])
        let (notes, resolved) = styled(text)
        let first = notes.attribute(.mathPicture, at: 3, effectiveRange: nil) as? MathPicture
        #expect(first?.isText == true && first === notes.attribute(.mathPicture, at: 15, effectiveRange: nil) as? MathPicture)
        #expect(first !== notes.attribute(.mathPicture, at: 9, effectiveRange: nil) as? MathPicture && notes.attribute(.mathPicture, at: 9, effectiveRange: nil) != nil)
        #expect(notes.attribute(.link, at: 3, effectiveRange: nil) as? String == "#fn-b")
        // The number stands a third of the text's size and a pixel above the baseline, in a line box of its own that the line holds.
        let reach = notes.attribute(.lineReach, at: 3, effectiveRange: nil) as? LineReach
        #expect((reach?.above ?? 0) > (line(notes, 0)?.baseline ?? 0) && abs((first?.baseline ?? 0) - ceil(CTFontGetAscent(style.body.withSize(12))) - (16.0 / 3 + 1)) < 0.001)
        // The definitions, where they are written, as the page sets its footnotes: numbered, small, muted, under a rule.
        func marker(_ index: Int) -> ListMarker? { notes.attribute(.listMarker, at: index, effectiveRange: nil) as? ListMarker }
        #expect(marker(25) == ListMarker(kind: .number("2. "), x: 2 * 13.6, scale: 0.85, color: style.page.muted) && marker(37)?.kind == .number("1. "))
        #expect(abs(font(notes, 25).pointSize - 13.6) < 0.001 && color(notes, 25) == style.page.muted && paragraph(notes, 25)?.headIndent == 2 * 13.6)
        #expect(isHidden(resolved, 19) && isHidden(resolved, 24) && !isHidden(resolved, 25) && isHidden(resolved, 44) && !isHidden(resolved, 48))
        #expect(gap(notes, 17)?.outside == 32 && number(notes, .spaceAbove, 25) == 1 + 8 + 16 && decoration(notes, 25)?.box == .overline(x: 0, right: 0))
        #expect(gap(notes, 30)?.outside == 16 && number(notes, .spaceAbove, 37) == nil && decoration(notes, 37) == nil)
        #expect((notes.attribute(.trailingText, at: 25, effectiveRange: nil) as? TrailingText)?.text == "↩" && notes.attribute(.trailingText, at: 37, effectiveRange: nil) == nil)
        // The footnote referred to twice has two links back, the second with its number raised, which the line holds.
        #expect((notes.attribute(.trailingText, at: 48, effectiveRange: nil) as? TrailingText)?.repeats == 2 && notes.attribute(.lineReach, at: 51, effectiveRange: nil) != nil)
        #expect((notes.attribute(.trailingText, at: 25, effectiveRange: nil) as? TrailingText)?.repeats == 1 && notes.attribute(.lineReach, at: 29, effectiveRange: nil) == nil)
    }

    /// The page shows nothing of a link reference definition: its line has no height and no margin of
    /// its own, and one that starts a paragraph leaves the paragraph's text.
    @Test func definitionsAreNotShown() {
        // "para\n" 0–4, "\n" 5, "[ref]: https://x\n" 6–22, "\n" 23, "Use [ref].\n" 24–34, "\n" 35, "[lead]: /y\n" 36–46, "then [lead] text" 47–62.
        let (text, resolved) = styled("para\n\n[ref]: https://x\n\nUse [ref].\n\n[lead]: /y\nthen [lead] text")
        #expect(line(text, 6) == .collapsed && isHidden(resolved, 6) && isHidden(resolved, 21) && gap(text, 22) == nil)
        #expect(gap(text, 4)?.outside == 16)
        #expect(text.attribute(.link, at: 29, effectiveRange: nil) as? String == "https://x")
        // A definition at a paragraph's start is hidden, and no space stands between it and the text.
        #expect(isHidden(resolved, 36) && isHidden(resolved, 45) && !isHidden(resolved, 47))
        #expect(number(text, .spacer, 46) == 0 && line(text, 36)?.height == 24)
        // Revealed, it is a line of source.
        let shown = styled("para\n\n[ref]: https://x\n\nend", revealed: NSRange(location: 6, length: 17)).storage
        #expect(line(shown, 6) == style.revealedLine(height: 24) && font(shown, 6) == style.regular)
    }

    /// The front matter is the page's folded block, drawn like a table: asked for with its source,
    /// set on the first character of its last line, all else hidden, the block's margin under it.
    /// Nothing between the delimiters shows nothing, as on the page.
    @Test func frontMatterIsThePagesFoldedBlock() {
        let picture = NSImage(size: NSSize(width: 600, height: 20))
        var asked: [String] = []
        // "---\n" 0–3, "title: T\n" 4–12, "---\n" 13–16, "\n" 17, "body" 18–21.
        let text = "---\ntitle: T\n---\n\nbody"
        #expect(InlineStyle.Facts(text: text).frontMatter == NSRange(location: 0, length: 16))
        let (folded, resolved) = styled(text, tables: { source, _ in
            asked.append(source)
            return picture
        })
        #expect(asked == ["---\ntitle: T\n---"] && resolved.tables == [0])
        // The block's 16 px meet the margin above the first block of the text: 24 px above a heading.
        #expect(gap(styled("---\ntitle: T\n---\n\n# Heading").storage, 16)?.outside == 24)
        #expect((folded.attribute(.mathPicture, at: 13, effectiveRange: nil) as? MathPicture)?.size == NSSize(width: 600, height: 20))
        #expect(line(folded, 0) == .collapsed && line(folded, 13) == .collapsed && gap(folded, 16)?.outside == 16)
        #expect(isHidden(resolved, 0) && isHidden(resolved, 12) && !isHidden(resolved, 13) && isHidden(resolved, 14) && !isHidden(resolved, 16))
        // Before the picture is here its room is: one line of the folded block's size, none of the source.
        let (waiting, pending) = styled(text)
        #expect(line(waiting, 0) == .collapsed && abs((line(waiting, 13)?.height ?? 0) - 0.85 * 16 * 1.5) < 0.001 && gap(waiting, 16)?.outside == 16)
        #expect(isHidden(pending, 0) && isHidden(pending, 5) && isHidden(pending, 13) && !isHidden(pending, 3))
        // Under the caret it is the source; and front matter the page shows as written is that until its picture comes.
        let shown = styled(text, revealed: NSRange(location: 0, length: 17), tables: { _, _ in picture })
        #expect(shown.resolved.tables.isEmpty && font(shown.storage, 5) == style.regular)
        #expect(font(styled("---\njust text\n---\n\nbody").storage, 5).isFixedPitch)
        var blank = 0
        let (empty, none) = styled("---\n---\n\nbody", tables: { _, _ in blank += 1; return picture })
        #expect(blank == 0 && line(empty, 0) == .collapsed && isHidden(none, 0) && isHidden(none, 4) && InlineStyle.Facts(text: "---\n---\n\nbody").frontMatterIsBlank)
    }

    /// With line numbers, a block carries the number the page shows in its gutter: its first line's, a
    /// callout's content the line's after its title, code every line's (on the code's baseline), fence
    /// lines none. The caret's lines, which are source, have every line's.
    @Test func blocksCarryThePagesLineNumbers() {
        // "# T\n" 0–3, "\n" 4, "para one\n" 5–13, "goes on\n" 14–21, "\n" 22, "```\n" 23–26, "code\n" 27–31, "more\n" 32–36, "```\n" 37–40, "\n" 41,
        // "- a\n" 42–45, "- b\n" 46–49, "\n" 50, "> [!note] N\n" 51–62, "> body" 63–68.
        let text = "# T\n\npara one\ngoes on\n\n```\ncode\nmore\n```\n\n- a\n- b\n\n> [!note] N\n> body"
        func numbered(revealed: NSRange = NSRange(location: 0, length: 0)) -> NSTextStorage {
            let storage = NSTextStorage(string: text, attributes: style.baseAttributes)
            InlineStyle(style: style, numbersLines: true).apply(MarkdownHighlighter.tokens(in: text), to: storage, revealed: revealed)
            return storage
        }
        func number(_ storage: NSTextStorage, _ index: Int) -> LineNumber? { storage.attribute(.lineNumber, at: index, effectiveRange: nil) as? LineNumber }
        let page = numbered()
        // A heading's number is as heavy as the heading (it is the heading's `::before` on the page).
        #expect(number(page, 2) == LineNumber(1, weight: .semibold) && number(page, 5) == LineNumber(3) && number(page, 14) == nil)
        #expect(number(page, 23) == nil && number(page, 27) == LineNumber(7, onBaseline: true) && number(page, 32) == LineNumber(8, onBaseline: true) && number(page, 37) == nil)
        // A callout's number stands at the top of its box; its content's is the next line's.
        #expect(number(page, 44) == LineNumber(11) && number(page, 48) == LineNumber(12) && number(page, 60) == LineNumber(14, place: .top) && number(page, 65) == LineNumber(15))
        #expect(number(storage(text), 2) == nil)
        let source = numbered(revealed: NSRange(location: 5, length: 17))
        #expect(number(source, 5) == LineNumber(3, onBaseline: true) && number(source, 14) == LineNumber(4, onBaseline: true) && number(source, 2) == LineNumber(1, weight: .semibold))
    }

    /// `<sup>` and `<sub>` as WebKit sets them: the font at its size over 1.2, a third of the text's
    /// size and a pixel up or a fifth and a pixel down, and the room their own line box takes.
    @Test func raisedAndLoweredTextTakesItsRoom() {
        // "H<sub>2</sub>O x<sup>2</sup>": the lowered 2 at 6, the raised one at 21.
        let text = storage("H<sub>2</sub>O x<sup>2</sup>")
        #expect(abs(font(text, 6).pointSize - 16 / 1.2) < 0.001 && abs(font(text, 21).pointSize - 16 / 1.2) < 0.001)
        #expect(abs((number(text, .baselineOffset, 6) ?? 0) + (16.0 / 5 + 1)) < 0.001 && abs((number(text, .baselineOffset, 21) ?? 0) - (16.0 / 3 + 1)) < 0.001)
        let raised = text.attribute(.lineReach, at: 21, effectiveRange: nil) as? LineReach
        let lowered = text.attribute(.lineReach, at: 6, effectiveRange: nil) as? LineReach
        let body = line(text, 0)!
        #expect((raised?.above ?? 0) > body.baseline && (lowered?.below ?? 0) > body.height - body.baseline && text.attribute(.lineReach, at: 0, effectiveRange: nil) == nil)
    }
}
