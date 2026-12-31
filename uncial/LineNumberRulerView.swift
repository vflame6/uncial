import AppKit

/// Gutter with one number per logical line; wrapped continuation rows stay blank. Draws from the
/// text view's layout manager, in the editor's font and palette.
final class LineNumberRulerView: NSRulerView {
    private weak var textView: ThemedTextView?
    private var observers: [NSObjectProtocol] = []

    init(textView: ThemedTextView, scrollView: NSScrollView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        reservedThicknessForMarkers = 0
        reservedThicknessForAccessoryView = 0
        clipsToBounds = true
        textView.postsFrameChangedNotifications = true
        let redraw: (Notification) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.needsDisplay = true }
        }
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSTextView.didChangeSelectionNotification, object: textView, queue: .main, using: redraw),
            center.addObserver(forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main, using: redraw),
            center.addObserver(forName: NSView.frameDidChangeNotification, object: textView, queue: .main, using: redraw),
        ]
        invalidate()
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    deinit {
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override var isFlipped: Bool { true }

    /// Recomputes the width for the current line count and redraws. The text view calls it after every change.
    func invalidate() {
        // Out of sight (Live Preview has the page's numbers, in the text) it asks nothing: the line
        // count is read from the whole text after every keystroke.
        guard let textView, scrollView?.rulersVisible == true else { return }
        let digitWidth = ("8" as NSString).size(withAttributes: [.font: textView.style.regular]).width
        let thickness = GutterMetrics(lineCount: textView.lineIndex.count, digitWidth: digitWidth).thickness
        if thickness != ruleThickness {
            ruleThickness = thickness
            scrollView?.tile()
        }
        needsDisplay = true
    }

    /// The scroll view hands a ruler a dirty rect as wide as itself, and since macOS 14 views do not
    /// clip to their bounds, so painting the whole rect would cover the document.
    override func draw(_ dirtyRect: NSRect) {
        guard let textView else { return }
        let area = dirtyRect.intersection(bounds)
        textView.style.background.setFill()
        area.fill()
        drawHashMarksAndLabels(in: area)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
        let style = textView.style
        let lineIndex = textView.lineIndex
        let inset = NSSize(width: textView.textContainerOrigin.x, height: textView.textContainerOrigin.y)
        let caretLine = lineIndex.line(at: textView.selectedRange().location)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .right
        // A number stands on its line's baseline: Live Preview lines keep room above their text (the
        // page's line height, the band around the caret's lines).
        let baselineOffset = layoutManager.defaultBaselineOffset(for: style.regular)
        func draw(line: Int, fragment: NSRect, baseline: CGFloat) {
            let top = convert(NSPoint(x: 0, y: fragment.minY + baseline - baselineOffset + inset.height), from: textView).y
            let box = NSRect(x: 0, y: top, width: ruleThickness - GutterMetrics.padding, height: fragment.height)
            guard box.intersects(rect) else { return }
            let color = line == caretLine ? style.foreground : style.muted
            (String(line + 1) as NSString).draw(in: box, withAttributes: [.font: style.regular, .foregroundColor: color, .paragraphStyle: paragraph])
        }
        var visible = textView.visibleRect
        visible.origin.x -= inset.width
        visible.origin.y -= inset.height
        let glyphs = layoutManager.glyphRange(forBoundingRect: visible, in: container)
        var glyph = glyphs.location
        var lastLine = -1
        while glyph < NSMaxRange(glyphs) {
            var fragmentGlyphs = NSRange()
            let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &fragmentGlyphs)
            guard fragmentGlyphs.length > 0 else { break }
            let line = lineIndex.line(at: layoutManager.characterIndexForGlyph(at: fragmentGlyphs.location))
            // A line without height (Live Preview's blank lines, the lines hidden under a picture) has
            // no number, as on the page, where only blocks have one.
            if line != lastLine, layoutManager.lineFragmentUsedRect(forGlyphAt: fragmentGlyphs.location, effectiveRange: nil).height > 0.5 {
                draw(line: line, fragment: fragment, baseline: Self.baseline(ofFragment: fragment, at: fragmentGlyphs.location, in: layoutManager))
                lastLine = line
            }
            glyph = NSMaxRange(fragmentGlyphs)
        }
        if layoutManager.extraLineFragmentTextContainer != nil, lastLine != lineIndex.count - 1 {
            draw(line: lineIndex.count - 1, fragment: layoutManager.extraLineFragmentRect, baseline: baselineOffset)
        }
    }

    /// The baseline of a fragment's text from its top: the first glyph's, or for an empty line, whose
    /// line break glyph reports the bottom of the line instead (probed 2026-09-26), the one the line's
    /// look gives it (`PageLine`, in Live Preview) or where its font sits in the used rect.
    static func baseline(ofFragment fragment: NSRect, at glyph: Int, in layoutManager: NSLayoutManager) -> CGFloat {
        guard let storage = layoutManager.textStorage else { return 0 }
        let character = layoutManager.characterIndexForGlyph(at: glyph)
        let text = storage.string as NSString
        guard character < text.length, [0x0A, 0x0D, 0x2028, 0x2029].contains(text.character(at: character)),
              let font = storage.attribute(.font, at: character, effectiveRange: nil) as? NSFont else {
            return layoutManager.location(forGlyphAt: glyph).y
        }
        let used = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
        if let line = storage.attribute(.pageLine, at: character, effectiveRange: nil) as? PageLine {
            return used.minY - fragment.minY + line.baseline
        }
        return used.minY - fragment.minY + layoutManager.defaultBaselineOffset(for: font)
    }
}
