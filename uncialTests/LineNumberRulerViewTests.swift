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
}
