import AppKit
import UncialCore

/// Draws what the inline presentation paints itself, as the rendered page has it: behind a paragraph
/// the bars of its quotes, the boxes of its callouts and its own box (a code block's, with the theme's
/// border), rule or heading divider (`.blockDecoration`); the rounded boxes of inline code (`.codeBox`);
/// list markers left of their items (`.listMarker`: discs, circles, squares, numbers, checkboxes); a
/// callout's icon and default title (`.calloutTitle`); a footnote's ↩ after its last word
/// (`.trailingText`); the page's line numbers left of the column (`.lineNumber`); the pictures that
/// stand for images, formulas, tables, diagrams, emoji and footnote numbers on their anchor characters
/// (`.mathPicture`), and a revealed paragraph's picture under it (`.inlineImage`); and a tinted band
/// behind the revealed lines (the caret's, in the source look).
///
/// A line's rect is `ThemedTextView`'s doing (see its layout delegate): above the line box the room
/// that belongs to the block (`.spaceAbove`), the line box itself, which is the used rect, and under
/// it the block's own room and the page's margin (`.blockGap`).
final class InlineLayoutManager: NSLayoutManager {
    /// The page's colors and measures (`EditorStyle`), set by the view with every style.
    var style = EditorStyle(theme: .default, isDark: false)
    /// The callout colors per role: the box is the color at 10%, icon and title the color itself.
    var calloutColors: [Callouts.Role: NSColor] = [:]
    /// The paragraphs whose markers are shown; they are drawn as source, without decorations.
    var revealed = NSRange(location: 0, length: 0)
    /// The band behind the revealed lines, and its room above and below their text.
    var revealBackground: NSColor = .clear
    var revealPadding: CGFloat = InlineStyle.revealPadding
    /// Told of every picture about to be drawn: one from a file gets its bitmap then, if it has none
    /// (`LocalPictures`).
    var willDrawPicture: ((NSImage) -> Void)?
    /// Off where the page has `-webkit-font-smoothing: antialiased` (the macOS theme): its glyphs are
    /// drawn without the stem darkening AppKit adds, which reads as a heavier weight next to the page.
    var smoothsFonts = true
    /// Set while the text is not to show: a long text in Live Preview whose look is still on its way
    /// (`ThemedTextView.hideUntilStyled()`). Nothing of it is drawn, neither behind the glyphs nor they.
    var hidesText = false

    private var scale: CGFloat { style.scale }
    private var radius: CGFloat { CGFloat(style.typography.radius) * scale }

    /// Called when the text's characters have changed, before anything is laid out again; with true
    /// when the change is all of the text (another text put in its place).
    var charactersChanged: ((Bool) -> Void)?

    /// Where the text's characters changed since `takeEditedRange()` last asked: what lies before
    /// `start` and the last `tail` characters did not.
    private var edited: (start: Int, tail: Int)?

    override func processEditing(for textStorage: NSTextStorage, edited editMask: NSTextStorageEditActions, range newCharRange: NSRange,
                                 changeInLength delta: Int, invalidatedRange invalidatedCharRange: NSRange) {
        if editMask.contains(.editedCharacters) {
            let range = NSUnionRange(newCharRange, invalidatedCharRange)
            let tail = max(0, textStorage.length - NSMaxRange(range))
            edited = (min(edited?.start ?? range.location, range.location), min(edited?.tail ?? tail, tail))
            // Before the layout below: it may resize the view and scroll it, and whoever hears of
            // that asks where the text's lines are.
            charactersChanged?(newCharRange.location == 0 && newCharRange.length == textStorage.length)
        }
        super.processEditing(for: textStorage, edited: editMask, range: newCharRange, changeInLength: delta, invalidatedRange: invalidatedCharRange)
    }

    /// The stretch of the text, as it is now, that edits changed since this was last asked; nil for none.
    /// TextKit laid those lines out again by itself, from where the edit was: `ThemedTextView` has them
    /// laid out from a line's start that a layout of the whole text has too.
    func takeEditedRange() -> NSRange? {
        defer { edited = nil }
        guard let edited, let length = textStorage?.length else { return nil }
        let start = min(edited.start, length)
        return NSRange(location: start, length: max(start, length - edited.tail) - start)
    }

    // MARK: - Behind the text

    /// One line on screen, in the view's coordinates: its whole rect, its line box (the used rect's
    /// height), the column the text has, and the characters it holds.
    private struct Line {
        let rect: NSRect
        /// Where the line's text ends.
        let textEnd: CGFloat
        let box: NSRect
        let column: ClosedRange<CGFloat>
        let characters: NSRange
        let glyphs: NSRange
        let paragraph: NSRange
        /// The line is its paragraph's first on screen, its last.
        let startsParagraph: Bool
        let endsParagraph: Bool
        /// From the view's top to the text's baseline.
        let baseline: CGFloat
        let gap: BlockGap?
    }

    override func drawBackground(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        guard !hidesText else { return }
        guard let storage = textStorage else {
            super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
            return
        }
        let text = storage.string as NSString
        // Under the selection and the text's own backgrounds, which stay on top.
        drawRevealBand(at: origin)
        var lines: [Line] = []
        // Per fragment, keyed by the paragraph of its first character: hidden (zero-width) markers
        // at a paragraph start are laid out at the end of the previous line's fragment, so the
        // glyph range of a paragraph is not a reliable way to find its fragments.
        enumerateLineFragments(forGlyphRange: glyphsToShow) { rect, used, container, fragmentGlyphs, _ in
            let characters = self.characterRange(forGlyphRange: fragmentGlyphs, actualGlyphRange: nil)
            guard characters.location < text.length else { return }
            // A line of a long hidden stretch has no height and nothing to draw; a big table has one per row.
            guard rect.height > 0 || !ThemedTextView.isHiddenLine(characters, of: storage) else { return }
            let paragraph = self.flow(at: characters.location, storage: storage, text: text)
            let box = NSRect(x: rect.minX + origin.x, y: used.minY + origin.y, width: rect.width, height: used.height)
            let endsParagraph = NSMaxRange(characters) >= NSMaxRange(paragraph)
            let gap = endsParagraph && paragraph.length > 0 ? storage.attribute(.blockGap, at: NSMaxRange(paragraph) - 1, effectiveRange: nil) as? BlockGap : nil
            let padding = container.lineFragmentPadding
            let left = rect.minX + origin.x + padding
            lines.append(Line(rect: rect.offsetBy(dx: origin.x, dy: origin.y), textEnd: used.maxX + origin.x - padding, box: box, column: left...max(left, rect.maxX + origin.x - padding),
                              characters: characters, glyphs: fragmentGlyphs, paragraph: paragraph,
                              startsParagraph: self.startsParagraph(fragmentGlyphs, paragraph: paragraph), endsParagraph: endsParagraph,
                              baseline: self.baseline(of: fragmentGlyphs, characters: characters, box: box, storage: storage, text: text), gap: gap))
        }
        for line in lines {
            guard !NSLocationInRange(line.paragraph.location, revealed) else {
                drawPictureBelow(line, storage: storage)
                continue
            }
            if let decoration = storage.attribute(.blockDecoration, at: line.characters.location, effectiveRange: nil) as? BlockDecoration {
                draw(decoration, behind: line, storage: storage)
            }
        }
        // What is text here (a list's numbers, a callout's default title) is drawn like the text.
        let context = NSGraphicsContext.current?.cgContext
        context?.saveGState()
        if !smoothsFonts { context?.setShouldSmoothFonts(false) }
        for line in lines where !NSLocationInRange(line.paragraph.location, revealed) {
            drawCodeBoxes(in: line, storage: storage)
            drawMarker(of: line, storage: storage)
            drawCalloutTitle(of: line, storage: storage)
            drawTrailingText(of: line, storage: storage)
        }
        for line in lines {
            drawLineNumber(of: line, storage: storage)
        }
        context?.restoreGState()
        super.drawBackground(forGlyphRange: glyphsToShow, at: origin)
    }

    /// The paragraph a character is laid out in: its line of the text and the lines the page joins to
    /// it, whose breaks are blanks (`.spacer`) that break no line.
    private func flow(at index: Int, storage: NSTextStorage, text: NSString) -> NSRange {
        func isJoined(_ lineBreak: Int) -> Bool {
            lineBreak >= 0 && lineBreak < text.length && [0x0A, 0x0D, 0x2028, 0x2029, 0x0085].contains(text.character(at: lineBreak))
                && storage.attribute(.spacer, at: lineBreak, effectiveRange: nil) != nil
        }
        var paragraph = text.paragraphRange(for: NSRange(location: index, length: 0))
        while paragraph.location > 0, isJoined(paragraph.location - 1) {
            paragraph = NSUnionRange(text.paragraphRange(for: NSRange(location: paragraph.location - 1, length: 0)), paragraph)
        }
        while NSMaxRange(paragraph) < text.length, isJoined(NSMaxRange(paragraph) - 1) {
            paragraph = NSUnionRange(paragraph, text.paragraphRange(for: NSRange(location: NSMaxRange(paragraph), length: 0)))
        }
        return paragraph
    }

    /// The baseline of a line on screen: its first glyph's, or for a line that holds only its line
    /// break, whose glyph reports the bottom of the line instead (probed 2026-09-26), the one its
    /// `PageLine` gives.
    private func baseline(of glyphs: NSRange, characters: NSRange, box: NSRect, storage: NSTextStorage, text: NSString) -> CGFloat {
        let first = text.character(at: characters.location)
        if [0x0A, 0x0D, 0x2028, 0x2029, 0x0085].contains(first), let line = storage.attribute(.pageLine, at: characters.location, effectiveRange: nil) as? PageLine {
            return box.minY + line.baseline
        }
        let rect = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let used = lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        return box.minY - (used.minY - rect.minY) + location(forGlyphAt: glyphs.location).y
    }

    /// Whether the fragment is its paragraph's first: the previous fragment starts before the paragraph.
    private func startsParagraph(_ fragmentGlyphs: NSRange, paragraph: NSRange) -> Bool {
        guard fragmentGlyphs.location > 0 else { return true }
        var previousGlyphs = NSRange()
        _ = lineFragmentRect(forGlyphAt: fragmentGlyphs.location - 1, effectiveRange: &previousGlyphs)
        return characterRange(forGlyphRange: previousGlyphs, actualGlyphRange: nil).location < paragraph.location
    }

    private func decoration(before paragraph: NSRange, in storage: NSTextStorage) -> BlockDecoration? {
        guard paragraph.location > 0, !NSLocationInRange(paragraph.location - 1, revealed) else { return nil }
        return storage.attribute(.blockDecoration, at: paragraph.location - 1, effectiveRange: nil) as? BlockDecoration
    }

    private func decoration(after paragraph: NSRange, in storage: NSTextStorage) -> BlockDecoration? {
        guard NSMaxRange(paragraph) < storage.length, !NSLocationInRange(NSMaxRange(paragraph), revealed) else { return nil }
        return storage.attribute(.blockDecoration, at: NSMaxRange(paragraph), effectiveRange: nil) as? BlockDecoration
    }

    /// The quotes' bars and the callouts' boxes around a line, then the line's own box. A level is
    /// painted from the line's top through its block's own room and, where the next block is in it
    /// too, through the margin under it.
    private func draw(_ decoration: BlockDecoration, behind line: Line, storage: NSTextStorage) {
        let before = self.decoration(before: line.paragraph, in: storage)
        let after = self.decoration(after: line.paragraph, in: storage)
        // The block's own room under the line: a code block's padding, the room above a divider.
        let inside = line.gap?.reach(of: decoration.levels.count) ?? 0
        let column = line.column
        for (index, level) in decoration.levels.enumerated() {
            let continues = index < (line.gap?.shared ?? 0)
            let bottom = line.box.maxY + (line.gap?.reach(of: index) ?? 0) + (continues ? line.gap?.outside ?? 0 : 0)
            let top = line.rect.minY
            switch level {
            case .quote(let x):
                style.page.quoteBorder.setFill()
                NSRect(x: column.lowerBound + x, y: top, width: CGFloat(style.typography.quoteBorderWidth) * scale, height: bottom - top).fill()
            case .callout(let type, let x, let right):
                guard let color = calloutColors[Callouts.role(for: type)] else { continue }
                let isFirst = line.startsParagraph && !(before.map { $0.levels.indices.contains(index) && $0.levels[index] == level } ?? false)
                let isLast = line.endsParagraph && !(after.map { $0.levels.indices.contains(index) && $0.levels[index] == level } ?? false)
                let box = NSRect(x: column.lowerBound + x, y: top, width: column.upperBound - right - column.lowerBound - x, height: bottom - top)
                fill(box, with: color.withAlphaComponent(0.1), roundTop: isFirst, roundBottom: isLast)
            }
        }
        switch decoration.box {
        case .none:
            break
        case .code(let x, let right):
            let isFirst = line.startsParagraph && before?.box != decoration.box
            let isLast = line.endsParagraph && after?.box != decoration.box
            let box = NSRect(x: column.lowerBound + x, y: line.rect.minY, width: column.upperBound - right - column.lowerBound - x,
                             height: line.box.maxY + inside - line.rect.minY)
            fill(box, with: style.page.codeBackground, roundTop: isFirst, roundBottom: isLast,
                 border: style.typography.bordersCodeBlocks ? style.page.borderMuted : nil)
        case .rule(let x, let right):
            style.page.border.setFill()
            NSRect(x: column.lowerBound + x, y: snapped(line.box.minY), width: column.upperBound - right - column.lowerBound - x, height: line.box.height).fill()
        case .divider(let x, let right):
            // Under the heading's last line, at the bottom of the room it keeps for it.
            guard line.endsParagraph, inside > 0 else { return }
            style.page.borderMuted.setFill()
            NSRect(x: column.lowerBound + x, y: snapped(line.box.maxY + inside - scale), width: column.upperBound - right - column.lowerBound - x, height: scale).fill()
        case .overline(let x, let right):
            // Over the paragraph's first line, at the top of the room it keeps above it.
            guard line.startsParagraph else { return }
            style.page.border.setFill()
            NSRect(x: column.lowerBound + x, y: snapped(line.rect.minY), width: column.upperBound - right - column.lowerBound - x, height: scale).fill()
        }
    }

    /// `y` on the nearest row of the pixels being drawn into: a hairline between two rows is two
    /// rows of half its color. WebKit snaps its borders the same way.
    private func snapped(_ y: CGFloat) -> CGFloat {
        guard let context = NSGraphicsContext.current?.cgContext else { return y }
        let pixels = max(1, abs(context.ctm.d))
        return (y * pixels).rounded() / pixels
    }

    /// One rounded rectangle per block, painted piecewise: each fragment clips a rectangle that is
    /// extended past the edges that must stay square. The text view's coordinates are flipped, so
    /// "top" is `minY`. A border is stroked inside the box's edge, on the edges that are the block's.
    private func fill(_ box: NSRect, with color: NSColor, roundTop: Bool, roundBottom: Bool, border: NSColor? = nil) {
        guard box.width > 0, box.height > 0 else { return }
        let radius = self.radius
        var extended = box
        if !roundTop {
            extended.origin.y -= radius + 2
            extended.size.height += radius + 2
        }
        if !roundBottom {
            extended.size.height += radius + 2
        }
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: box).addClip()
        color.setFill()
        NSBezierPath(roundedRect: extended, xRadius: radius, yRadius: radius).fill()
        if let border {
            let width = scale
            let inner = max(0, radius - width / 2)
            let path = NSBezierPath(roundedRect: extended.insetBy(dx: width / 2, dy: width / 2), xRadius: inner, yRadius: inner)
            path.lineWidth = width
            border.setStroke()
            path.stroke()
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    /// The page's box behind inline code: from the padding before its first character to the padding
    /// after its last, `.2em` above and below the font's own height, rounded; where the code wraps,
    /// each line's piece is cut square at the break.
    private func drawCodeBoxes(in line: Line, storage: NSTextStorage) {
        guard let container = textContainers.first else { return }
        storage.enumerateAttribute(.codeBox, in: line.characters, options: []) { value, range, _ in
            guard value != nil, range.length > 0 else { return }
            var whole = NSRange()
            _ = storage.attribute(.codeBox, at: range.location, longestEffectiveRange: &whole, in: NSRange(location: 0, length: storage.length))
            let glyphs = glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphs.length > 0, let font = storage.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont else { return }
            let bounds = boundingRect(forGlyphRange: glyphs, in: container)
            guard bounds.width > 0 else { return }
            let vertical = CGFloat(PageTypography.codePaddingVertical) * font.pointSize
            let ascent = CTFontGetAscent(font)
            let box = NSRect(x: line.rect.minX + bounds.minX, y: line.baseline - ascent - vertical, width: bounds.width,
                             height: ascent + CTFontGetDescent(font) + 2 * vertical)
            let radius = self.radius
            var extended = box
            if whole.location < range.location {
                extended.origin.x -= radius + 2
                extended.size.width += radius + 2
            }
            if NSMaxRange(whole) > NSMaxRange(range) {
                extended.size.width += radius + 2
            }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: box).addClip()
            style.page.codeBackground.setFill()
            NSBezierPath(roundedRect: extended, xRadius: radius, yRadius: radius).fill()
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// The marker of the item that starts with this line, where WebKit draws it: a disc, circle or
    /// square a third of the font's ascent wide, 7 px and its own width left of the text; a number
    /// that ends where the text starts; a checkbox at the item's own left edge.
    private func drawMarker(of line: Line, storage: NSTextStorage) {
        guard line.startsParagraph, let marker = storage.attribute(.listMarker, at: line.characters.location, effectiveRange: nil) as? ListMarker else { return }
        let font = marker.scale == 1 ? style.body : style.body.withSize(style.body.pointSize * marker.scale)
        let color = marker.color ?? style.page.foreground
        let x = line.column.lowerBound + marker.x
        let fontAscent = CTFontGetAscent(font)
        switch marker.kind {
        case .disc, .circle, .square:
            // WebKit's `RenderListMarker`, in whole CSS pixels of the font's ascent.
            let ascent = Int(fontAscent / scale)
            let offset = ascent * 2 / 3
            let side = CGFloat((offset + 1) / 2) * scale
            let box = NSRect(x: x - CGFloat(offset + 8) * scale, y: line.baseline - fontAscent + CGFloat(3 * (ascent - offset) / 2) * scale, width: side, height: side)
            color.set()
            switch marker.kind {
            case .disc:
                NSBezierPath(ovalIn: box).fill()
            case .circle:
                let ring = NSBezierPath(ovalIn: box.insetBy(dx: scale / 2, dy: scale / 2))
                ring.lineWidth = scale
                ring.stroke()
            default:
                box.fill()
            }
        case .number(let text):
            // The number ends a space before the text: the marker is "1. " with its space, which a
            // string's size leaves out.
            let string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            let width = CGFloat(CTLineGetTypographicBounds(CTLineCreateWithAttributedString(string), nil, nil, nil))
            draw(string, font: font, at: x - width, baseline: line.baseline)
        case .task(let checked):
            drawTaskBox(checked: checked, in: Self.taskBox(of: marker, columnLeft: line.column.lowerBound, baseline: line.baseline, style: style))
        }
    }

    /// Draws `string`, set in `font`, from `x` with its baseline at `baseline`.
    private func draw(_ string: NSAttributedString, font: NSFont, at x: CGFloat, baseline: CGFloat) {
        let ascent = CTFontGetAscent(font)
        let leading = (string.size().height - ascent - CTFontGetDescent(font)) / 2
        string.draw(at: NSPoint(x: x, y: baseline - ascent - leading))
    }

    /// What the page puts after a paragraph's last word (a footnote's ↩): a space after the last line's
    /// text, on its baseline.
    private func drawTrailingText(of line: Line, storage: NSTextStorage) {
        guard line.endsParagraph, let trailing = storage.attribute(.trailingText, at: line.characters.location, effectiveRange: nil) as? TrailingText else { return }
        let string = NSAttributedString(string: trailing.text, attributes: [.font: trailing.font, .foregroundColor: trailing.color])
        let space = InlineStyle.width(of: " ", in: NSFont.systemFont(ofSize: trailing.font.pointSize))
        var x = line.textEnd + space
        draw(string, font: trailing.font, at: x, baseline: line.baseline)
        guard trailing.repeats > 1 else { return }
        // ↩ ↩² ↩³: the number of every further reference, raised like a footnote's in the text.
        let small = trailing.font.withSize(trailing.font.pointSize * CGFloat(PageTypography.footnoteReferenceScale))
        let shift = style.scriptShift(within: trailing.font)
        for index in 2...trailing.repeats {
            x += string.size().width + space
            draw(string, font: trailing.font, at: x, baseline: line.baseline)
            let number = NSAttributedString(string: String(index), attributes: [.font: small, .foregroundColor: trailing.color])
            draw(number, font: small, at: x + string.size().width, baseline: line.baseline - shift)
            x += number.size().width
        }
    }

    /// The number the page shows for a block in its gutter (`html.line-numbers`): the mono font at 85%
    /// of the body's size, muted, ending 3.5 em of its own from where the page's 4.5 em of padding
    /// start. A block's stands at the block's top in a line of the body's height; a code line's and a
    /// revealed line's stand on their text's baseline. A line without height has none.
    private func drawLineNumber(of line: Line, storage: NSTextStorage) {
        guard line.startsParagraph, line.box.height > 0.5,
              let number = storage.attribute(.lineNumber, at: line.characters.location, effectiveRange: nil) as? LineNumber else { return }
        let font = NSFont.monospacedSystemFont(ofSize: style.body.pointSize * CGFloat(PageTypography.codeScale), weight: number.weight)
        let string = NSAttributedString(string: String(number.number), attributes: [.font: font, .foregroundColor: style.page.muted])
        let gap = (CGFloat(PageTypography.lineNumberGutter) - CGFloat(PageTypography.lineNumberWidth * PageTypography.codeScale)) * style.body.pointSize
        let lineBox = style.pageLine(for: font, lineHeight: style.typography.lineHeight / PageTypography.codeScale)
        let baseline: CGFloat = switch number.place {
        case .baseline: line.baseline
        case .top: line.rect.minY + lineBox.baseline
        case .line: line.box.minY + lineBox.baseline
        }
        draw(string, font: font, at: line.column.lowerBound - gap - string.size().width, baseline: baseline)
    }

    /// Where a task's checkbox stands, as WebKit places the sheet's `input`: at the item's left edge,
    /// 1.5 em left of where its text would start, 12 px a side, its middle with the 2.75 px margin
    /// under it (a quarter of the control's own 11 px em) half an x-height above the baseline
    /// (`vertical-align: middle`).
    static func taskBox(of marker: ListMarker, columnLeft: CGFloat, baseline: CGFloat, style: EditorStyle) -> NSRect {
        let side = InlineStyle.taskBoxSize * style.scale
        let below = InlineStyle.taskBoxMargin * style.scale
        return NSRect(x: columnLeft + marker.x - 1.5 * style.body.pointSize, y: baseline - style.body.xHeight / 2 - (side + below) / 2, width: side, height: side)
    }

    /// The page's checkbox is the system's, disabled (GitHub's task lists are not for clicking): a
    /// rounded square, empty with a gray edge or gray with a darker check.
    private func drawTaskBox(checked: Bool, in box: NSRect) {
        let path = NSBezierPath(roundedRect: box.insetBy(dx: scale / 2, dy: scale / 2), xRadius: 3.5 * scale, yRadius: 3.5 * scale)
        if checked {
            style.page.foreground.withAlphaComponent(style.isDark ? 0.16 : 0.07).setFill()
            path.fill()
            let check = NSBezierPath()
            check.move(to: NSPoint(x: box.minX + box.width * 0.26, y: box.minY + box.height * 0.54))
            check.line(to: NSPoint(x: box.minX + box.width * 0.43, y: box.minY + box.height * 0.72))
            check.line(to: NSPoint(x: box.minX + box.width * 0.76, y: box.minY + box.height * 0.3))
            check.lineWidth = 1.5 * scale
            check.lineCapStyle = .round
            check.lineJoinStyle = .round
            style.page.foreground.withAlphaComponent(0.45).setStroke()
            check.stroke()
        } else {
            style.page.foreground.withAlphaComponent(0.25).setStroke()
            path.lineWidth = scale
            path.stroke()
        }
    }

    /// A callout's icon where its content starts, in the middle of the title's line, and, when the
    /// line names no title, the default title after it.
    private func drawCalloutTitle(of line: Line, storage: NSTextStorage) {
        guard line.startsParagraph, let title = storage.attribute(.calloutTitle, at: line.characters.location, effectiveRange: nil) as? CalloutTitle,
              let color = calloutColors[Callouts.role(for: title.type)] else { return }
        let size = InlineStyle.calloutIconSize * scale
        let x = line.column.lowerBound + title.x
        let iconRect = NSRect(x: x, y: line.box.midY - size / 2, width: size, height: size)
        if let icon = CalloutIcons.image(for: title.type, color: color, size: size) {
            icon.draw(in: iconRect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        let gap = CGFloat(PageTypography.calloutTitleGap) * scale
        var titleEnd = max(line.textEnd, x + size + gap)
        if let defaultTitle = title.defaultTitle {
            let font = style.calloutTitleFont
            let string = NSAttributedString(string: defaultTitle, attributes: [.font: font, .foregroundColor: color])
            draw(string, font: font, at: x + size + gap, baseline: line.baseline)
            titleEnd = x + size + gap + string.size().width
        }
        // A callout that folds has the page's chevron after its title, turned down when it is open.
        if let isOpen = title.isOpen, let chevron = CalloutIcons.fold(color: color, size: size) {
            let box = NSRect(x: titleEnd + gap, y: line.box.midY - size / 2, width: size, height: size)
            NSGraphicsContext.saveGraphicsState()
            if isOpen {
                let turn = NSAffineTransform()
                turn.translateX(by: box.midX, yBy: box.midY)
                turn.rotate(byDegrees: 90)
                turn.translateX(by: -box.midX, yBy: -box.midY)
                turn.concat()
            }
            chevron.draw(in: box, from: .zero, operation: .sourceOver, fraction: 0.7, respectFlipped: true, hints: nil)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// A revealed paragraph's picture sits under its last line, left-aligned with the text. One whose
    /// bitmap is still on its way leaves its room empty.
    private func drawPictureBelow(_ line: Line, storage: NSTextStorage) {
        guard line.endsParagraph, line.paragraph.length > 0,
              let inline = storage.attribute(.inlineImage, at: NSMaxRange(line.paragraph) - 1, effectiveRange: nil) as? InlineImage else { return }
        willDrawPicture?(inline.image)
        guard !inline.image.representations.isEmpty else { return }
        let target = NSRect(x: line.column.lowerBound, y: line.box.maxY + InlineStyle.imageGap / 2, width: inline.size.width, height: inline.size.height)
        inline.image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// A rounded band across the text column behind the revealed lines, `revealPadding` above the
    /// first line's text and as far below the last line's. The text stands in the middle of its line
    /// box (`EditorStyle.revealedLine`), so the band comes from the line boxes, the used rects.
    private func drawRevealBand(at origin: NSPoint) {
        guard revealed.length > 0, revealBackground.alphaComponent > 0, let storage = textStorage, NSMaxRange(revealed) <= storage.length,
              let container = textContainers.first else { return }
        let glyphs = glyphRange(forCharacterRange: revealed, actualCharacterRange: nil)
        guard glyphs.length > 0 else { return }
        let font = style.regular
        let text = CTFontGetAscent(font) + CTFontGetDescent(font)
        let fragment = lineFragmentRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let first = lineFragmentUsedRect(forGlyphAt: glyphs.location, effectiveRange: nil)
        let last = lineFragmentUsedRect(forGlyphAt: NSMaxRange(glyphs) - 1, effectiveRange: nil)
        let top = first.minY + (first.height - text) / 2 - revealPadding
        let bottom = last.maxY - (last.height - text) / 2 + revealPadding
        let padding = container.lineFragmentPadding
        let band = NSRect(x: origin.x + fragment.minX + padding - 6 * scale, y: origin.y + top, width: fragment.width - 2 * padding + 12 * scale, height: bottom - top)
        revealBackground.setFill()
        NSBezierPath(roundedRect: band, xRadius: radius, yRadius: radius).fill()
    }

    // MARK: - With the text

    /// How far each picture seen through a window (`MathPicture.Sideways`: a table too wide for the
    /// column) is scrolled sideways, by its bitmap: a pass makes the picture anew, the bitmap stays for
    /// as long as the table and its room do.
    private let pictureOffsets = NSMapTable<NSImage, NSNumber>.weakToStrongObjects()

    /// How far `image`, the bitmap of a picture seen through a window, is scrolled sideways.
    func offset(of image: NSImage) -> CGFloat {
        CGFloat(pictureOffsets.object(forKey: image)?.doubleValue ?? 0)
    }

    /// Scrolls `picture` sideways by `delta`, no further than its ends; whether that moved it.
    @discardableResult
    func scroll(_ picture: MathPicture, by delta: CGFloat) -> Bool {
        guard let sideways = picture.sideways else { return false }
        let reach = max(0, picture.size.width - sideways.visible)
        let now = min(offset(of: picture.image), reach)
        let next = min(max(now + delta, 0), reach)
        guard next != now else { return false }
        pictureOffsets.setObject(NSNumber(value: Double(next)), forKey: picture.image)
        return true
    }

    /// Leaves `image` where `old` was scrolled to: the same table, drawn anew for another width.
    func keepOffset(of old: NSImage, for image: NSImage) {
        guard old !== image, let offset = pictureOffsets.object(forKey: old) else { return }
        pictureOffsets.setObject(offset, forKey: image)
    }

    /// Where the picture on the anchor glyph `glyph` is drawn, in the container's coordinates, at its
    /// whole size: its baseline on the text's. One that stands past its line (`MathPicture.Breakout`)
    /// begins that far before its anchor.
    private func rect(of picture: MathPicture, atGlyph glyph: Int) -> NSRect {
        let fragment = lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let position = location(forGlyphAt: glyph)
        return NSRect(x: fragment.minX + position.x - (picture.box?.left ?? 0) - (picture.breakout?.lead ?? 0), y: fragment.minY + position.y - picture.baseline,
                      width: picture.size.width, height: picture.size.height)
    }

    /// The picture scrolled sideways whose window holds `point` (the container's coordinates), and
    /// that window; nil where there is none.
    func sidewaysPicture(at point: NSPoint, in container: NSTextContainer) -> (picture: MathPicture, window: NSRect)? {
        guard let storage = textStorage, storage.length > 0, numberOfGlyphs > 0 else { return nil }
        let nearest = glyphIndex(for: point, in: container)
        guard nearest < numberOfGlyphs else { return nil }
        var glyphs = NSRange()
        _ = lineFragmentRect(forGlyphAt: nearest, effectiveRange: &glyphs)
        var found: (picture: MathPicture, window: NSRect)?
        storage.enumerateAttribute(.mathPicture, in: characterRange(forGlyphRange: glyphs, actualGlyphRange: nil), options: []) { value, range, stop in
            guard let picture = value as? MathPicture, let sideways = picture.sideways else { return }
            let anchor = glyphIndexForCharacter(at: range.location)
            guard propertyForGlyph(at: anchor) == .controlCharacter else { return }
            var window = rect(of: picture, atGlyph: anchor)
            window.size.width = sideways.visible
            if window.contains(point) {
                found = (picture, window)
                stop.pointee = true
            }
        }
        return found
    }

    /// A picture seen through a window: the part of it the window shows, and in the room at its foot
    /// the scroll bar's thumb, as long against the window as the window is against the picture, in
    /// the text's color at the opacity the page's bar has.
    private func draw(_ picture: MathPicture, seenThrough sideways: MathPicture.Sideways, at target: NSRect) {
        let window = NSRect(x: target.minX, y: target.minY, width: sideways.visible, height: target.height)
        let reach = max(0, target.width - window.width)
        let offset = min(offset(of: picture.image), reach)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: window).addClip()
        draw(picture.image, in: target.offsetBy(dx: -offset, dy: 0))
        NSGraphicsContext.restoreGraphicsState()
        guard sideways.bar > 0, reach > 0 else { return }
        let thumb = NSRect(x: window.minX + offset / target.width * window.width, y: window.maxY - sideways.bar,
                           width: window.width / target.width * window.width, height: sideways.bar)
        style.foreground.withAlphaComponent(CGFloat(PageTypography.tableScrollbarOpacity)).setFill()
        NSBezierPath(roundedRect: thumb, xRadius: sideways.bar / 2, yRadius: sideways.bar / 2).fill()
    }

    /// A picture this tall or wide, in points, is drawn by the part that is asked for.
    private static let largePicture: CGFloat = 2048

    /// Draws `image` in `target`. Of a large picture (a table of thousands of points) only the part
    /// within what is being drawn, with a few points around it: handed whole, a bitmap of 27 million
    /// pixels took 11 to 22 ms for every strip a scroll uncovered, twice a frame at 120 Hz. The part
    /// is cut on the bitmap's own pixels and lands where it does in the whole, so strips drawn at
    /// different times meet without a seam.
    ///
    /// A picture kept in bands (`PictureBands`: a table too large for one bitmap) is drawn band by
    /// band, each from its own sharp bitmap when that is here and from the coarse whole until then;
    /// the bands that show are asked for, and the text is drawn again when one lands. Never both in
    /// one place: the pictures are transparent between their letters.
    private func draw(_ image: NSImage, in target: NSRect) {
        guard max(target.width, target.height) > Self.largePicture, image.size.width > 0, image.size.height > 0,
              let clip = NSGraphicsContext.current?.cgContext.boundingBoxOfClipPath, !clip.isNull, !clip.isInfinite else {
            image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            return
        }
        let wanted = target.intersection(clip.insetBy(dx: -8, dy: -8))
        guard !wanted.isEmpty else { return }
        guard let bands = PictureBands.of(image), bands.size.height > 0 else {
            draw(image, in: target, within: wanted)
            return
        }
        // The picture's points for one of the target's: a picture is drawn at its own size, or fitted to less.
        let down = bands.size.height / target.height
        let seen = textContainers.first?.textView.map { target.intersection($0.visibleRect) } ?? wanted
        if !seen.isEmpty {
            watch(bands)
            bands.show(bands.bands(from: (seen.minY - target.minY) * down, to: (seen.maxY - target.minY) * down))
        }
        for index in bands.bands(from: (wanted.minY - target.minY) * down, to: (wanted.maxY - target.minY) * down) {
            let part = bands.rect(of: index)
            let place = NSRect(x: target.minX, y: target.minY + part.minY / down, width: target.width, height: part.height / down)
            let within = place.intersection(wanted)
            guard !within.isEmpty else { continue }
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: within).addClip()
            if let band = bands.image(at: index) {
                draw(band, in: place, within: within)
            } else {
                draw(image, in: target, within: within)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    /// The part of `image`, which stands in `target`, that `wanted` holds.
    private func draw(_ image: NSImage, in target: NSRect, within wanted: NSRect) {
        // In the bitmap's pixels, from its top left corner, as the picture stands in the flipped view.
        let pixels = image.representations.first.map { NSSize(width: max($0.pixelsWide, 1), height: max($0.pixelsHigh, 1)) } ?? image.size
        let across = pixels.width / target.width
        let down = pixels.height / target.height
        let left = max(0, ((wanted.minX - target.minX) * across).rounded(.down))
        let right = min(pixels.width, ((wanted.maxX - target.minX) * across).rounded(.up))
        let top = max(0, ((wanted.minY - target.minY) * down).rounded(.down))
        let bottom = min(pixels.height, ((wanted.maxY - target.minY) * down).rounded(.up))
        guard right > left, bottom > top else { return }
        let part = NSRect(x: target.minX + left / across, y: target.minY + top / down, width: (right - left) / across, height: (bottom - top) / down)
        // `from` is in the image's points, counted from its bottom.
        let points = NSSize(width: image.size.width / pixels.width, height: image.size.height / pixels.height)
        let source = NSRect(x: left * points.width, y: (pixels.height - bottom) * points.height, width: (right - left) * points.width, height: (bottom - top) * points.height)
        image.draw(in: part, from: source, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    }

    /// The banded pictures this text has drawn: when a band of one of them lands, what shows of the
    /// text is drawn again.
    private let watched = NSHashTable<PictureBands>.weakObjects()
    private var watchesBands = false

    private func watch(_ bands: PictureBands) {
        watched.add(bands)
        guard !watchesBands else { return }
        watchesBands = true
        NotificationCenter.default.addObserver(self, selector: #selector(bandLanded(_:)), name: PictureBands.landed, object: nil)
    }

    @objc private func bandLanded(_ notification: Notification) {
        guard let bands = notification.object as? PictureBands, watched.contains(bands) else { return }
        for container in textContainers {
            guard let view = container.textView else { continue }
            view.setNeedsDisplay(view.visibleRect)
        }
    }

    /// A picture sits on its anchor glyph, a blank of the picture's size laid out by `ThemedTextView`,
    /// with the picture's baseline on the text's. One whose bitmap is still on its way (a file's,
    /// `LocalPictures`) leaves its room empty.
    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        guard !hidesText else { return }
        if smoothsFonts {
            super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
        } else {
            let context = NSGraphicsContext.current?.cgContext
            context?.saveGState()
            context?.setShouldSmoothFonts(false)
            super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
            context?.restoreGState()
        }
        guard let storage = textStorage else { return }
        let characters = characterRange(forGlyphRange: glyphsToShow, actualGlyphRange: nil)
        storage.enumerateAttribute(.mathPicture, in: characters, options: []) { value, range, _ in
            // A picture that stands past its line is the text view's to draw (`drawBreakouts`).
            guard let picture = value as? MathPicture, picture.breakout == nil else { return }
            draw(picture, onCharacter: range.location, at: origin)
        }
    }

    private func draw(_ picture: MathPicture, onCharacter index: Int, at origin: NSPoint) {
        let glyph = glyphIndexForCharacter(at: index)
        guard propertyForGlyph(at: glyph) == .controlCharacter else { return }
        willDrawPicture?(picture.image)
        guard !picture.image.representations.isEmpty else { return }
        let target = rect(of: picture, atGlyph: glyph).offsetBy(dx: origin.x, dy: origin.y)
        if let sideways = picture.sideways {
            draw(picture, seenThrough: sideways, at: target)
        } else {
            draw(picture.image, in: target)
        }
    }

    /// Draws the pictures that stand past their lines (`MathPicture.Breakout`: a table that takes
    /// the window's width) on the lines `rect` crosses, `rect` in the container's coordinates and
    /// the container at `origin`. `NSTextView` clips what it has the layout manager draw to the text
    /// container, and these reach beyond it: the text view calls this after its own drawing, with
    /// what it was asked to draw. The lines are those at the heights of `rect`, wherever it lies
    /// sideways, and nothing is laid out for it.
    func drawBreakouts(in rect: NSRect, at origin: NSPoint) {
        guard !hidesText, let storage = textStorage, storage.length > 0, storage.editedMask.isEmpty, let container = textContainers.first else { return }
        let band = NSRect(x: 0, y: rect.minY, width: max(container.size.width, 1), height: rect.height)
        let glyphs = glyphRange(forBoundingRectWithoutAdditionalLayout: band, in: container)
        guard glyphs.length > 0 else { return }
        let characters = characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        guard NSMaxRange(characters) <= storage.length else { return }
        storage.enumerateAttribute(.mathPicture, in: characters, options: []) { value, range, _ in
            guard let picture = value as? MathPicture, picture.breakout != nil else { return }
            draw(picture, onCharacter: range.location, at: origin)
        }
    }
}
