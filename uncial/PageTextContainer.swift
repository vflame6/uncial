import AppKit

/// The editor's text container: a rectangle whose lines may start further right than its left edge and
/// end short of its right one. `NSTextView` keeps the same inset on both sides of its container and
/// draws nothing outside it, and the page with line numbers has more room on its left (the numbers'
/// gutter) than on its right: the container then starts where the page's gutter starts, Live Preview's
/// lines are laid out `leading` points into it and end `trailing` points before its right edge, and
/// `InlineLayoutManager` draws the numbers in the room before them.
final class PageTextContainer: NSTextContainer {
    var leading: CGFloat = 0 {
        didSet {
            if leading != oldValue { layoutManager?.textContainerChangedGeometry(self) }
        }
    }

    var trailing: CGFloat = 0 {
        didSet {
            if trailing != oldValue { layoutManager?.textContainerChangedGeometry(self) }
        }
    }

    /// Only a plain rectangle is laid out without asking for every line's rect.
    override var isSimpleRectangularTextContainer: Bool { leading == 0 && trailing == 0 }

    override func lineFragmentRect(forProposedRect proposedRect: NSRect, at characterIndex: Int, writingDirection baseWritingDirection: NSWritingDirection,
                                   remaining remainingRect: UnsafeMutablePointer<NSRect>?) -> NSRect {
        var rect = super.lineFragmentRect(forProposedRect: proposedRect, at: characterIndex, writingDirection: baseWritingDirection, remaining: remainingRect)
        guard leading > 0 || trailing > 0 else { return rect }
        let shift = min(leading, rect.width)
        rect.origin.x += shift
        rect.size.width = max(0, rect.width - shift - trailing)
        return rect
    }
}
