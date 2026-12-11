import AppKit
import Testing
@testable import Uncial

@MainActor
@Suite struct LineNumberRulerViewTests {
    /// `textView` in a scroll view with its line numbers showing, the gutter 37 points wide.
    private func ruler(for textView: ThemedTextView) -> LineNumberRulerView {
        let scrollView = NSScrollView(frame: textView.frame)
        scrollView.documentView = textView
        scrollView.hasVerticalRuler = true
        let ruler = LineNumberRulerView(textView: textView, scrollView: scrollView)
        scrollView.verticalRulerView = ruler
        scrollView.rulersVisible = true
        ruler.frame = NSRect(x: 0, y: 0, width: 37, height: textView.frame.height)
        return ruler
    }

    /// macOS 14 stopped clipping views to their bounds, and the scroll view hands the ruler a dirty rect
    /// as wide as itself; the gutter must paint only its own strip or it covers the text.
    @Test func paintsOnlyInsideItsBounds() {
        let ruler = ruler(for: editor("one\ntwo\nthree", width: 500, height: 100, tracksWidth: true))
        let rep = bitmap(width: 500, height: 100, background: .red, flipped: false) { _ in
            ruler.draw(NSRect(x: 0, y: 0, width: 500, height: 100))
        }

        func isRed(_ x: Int, _ y: Int) -> Bool { rep.colorAt(x: x, y: y).map { $0.redComponent > 0.9 && $0.greenComponent < 0.1 } ?? false }
        #expect(isRed(200, 50) && isRed(499, 10) && isRed(38, 50))
        #expect(!isRed(5, 50) && !isRed(30, 90))
    }

    /// A number sits on its line's baseline: Live Preview lines have room above their text (the page's
    /// line height), which a number drawn at the line's top misses. A blank line there has no height
    /// and no number, as on the page, where only blocks are numbered; with the caret on it, it has both.
    @Test func numbersSitOnTheirLinesBaseline() {
        // "one\n" 0–3, "two\n" 4–7, "\n" 8, "four" 9–12.
        for caret in [5, 8] {
            let textView = editor("one\ntwo\n\nfour", presentation: .inline, caret: caret, width: 500, tracksWidth: true)
            let ruler = ruler(for: textView)
            let layoutManager = textView.layoutManager!
            layoutManager.ensureLayout(for: textView.textContainer!)

            let rep = ruler.bitmapImageRepForCachingDisplay(in: ruler.bounds)!
            ruler.cacheDisplay(in: ruler.bounds, to: rep)
            let scale = CGFloat(rep.pixelsHigh) / ruler.bounds.height
            let background = rep.colorAt(x: 1, y: 1)
            func inRuler(_ y: CGFloat) -> CGFloat {
                ruler.convert(NSPoint(x: 0, y: y + textView.textContainerOrigin.y), from: textView).y
            }
            func used(_ index: Int) -> NSRect {
                layoutManager.lineFragmentUsedRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: index), effectiveRange: nil)
            }
            /// The lowest inked row inside the line's box: where the number's digits stand.
            func digitsBottom(_ index: Int) -> CGFloat? {
                var lowest: CGFloat?
                for row in Int(inRuler(used(index).minY) * scale)..<Int(inRuler(used(index).maxY) * scale)
                where (0..<rep.pixelsWide).contains(where: { rep.colorAt(x: $0, y: row) != background }) {
                    lowest = CGFloat(row + 1) / scale
                }
                return lowest
            }
            for index in [0, 4, 9] {
                let glyph = layoutManager.glyphIndexForCharacter(at: index)
                let baseline = inRuler(layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + layoutManager.location(forGlyphAt: glyph).y)
                #expect(digitsBottom(index).map { abs($0 - baseline) <= 1.5 } ?? false, "caret \(caret), line at \(index): digits end at \(String(describing: digitsBottom(index))), text baseline \(baseline)")
            }
            if caret == 8 {
                // The caret's empty line: the source font's baseline in its line box.
                let line = try? #require(textView.textStorage?.attribute(.pageLine, at: 8, effectiveRange: nil) as? PageLine)
                let empty = inRuler(used(8).minY + (line?.baseline ?? 0))
                #expect(digitsBottom(8).map { abs($0 - empty) <= 1.5 } ?? false, "empty line: digits end at \(String(describing: digitsBottom(8))), expected \(empty)")
            } else {
                #expect(used(8).height == 0 && digitsBottom(8) == nil)
            }
        }
    }
}
