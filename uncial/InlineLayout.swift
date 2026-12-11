import Foundation
import UncialCore

/// Layout numbers for the inline presentation: where the rendered page puts its text, so that Live
/// Preview puts its own there and a paragraph wraps at the same words in both.
nonisolated enum InlineLayout {
    /// The page's text column in a view: how far its text starts from the view's left and top edges,
    /// how wide it is, and the room under the last line.
    struct Column: Equatable {
        let x: CGFloat
        let width: CGFloat
        let top: CGFloat
        let bottom: CGFloat
    }

    /// The column of the theme's page in a view `viewWidth` points wide at text scale `scale`, as the
    /// base sheet's `.markdown-body` lays it out: at most `--content-width` wide and centered, its text
    /// inside a padding of 40 px at the sides and 32 above (16 all around in a view at most 640 px
    /// wide), CSS pixels being `scale` points. With `lineNumbers` the left padding is the gutter's 4.5 em.
    static func column(viewWidth: CGFloat, typography: PageTypography, scale: CGFloat, lineNumbers: Bool = false) -> Column {
        let scale = max(scale, 0.01)
        let view = viewWidth / scale
        let isNarrow = view <= CGFloat(PageTypography.narrowWidth)
        let padding = CGFloat(isNarrow ? PageTypography.narrowPadding : PageTypography.pagePadding)
        let left = lineNumbers ? CGFloat(PageTypography.lineNumberGutter * typography.bodySize) : padding
        let box = min(CGFloat(typography.contentWidth), view)
        let start = (view - box) / 2
        return Column(x: (start + left) * scale, width: max(0, box - left - padding) * scale,
                      top: CGFloat(isNarrow ? PageTypography.narrowPadding : PageTypography.pagePaddingTop) * scale,
                      bottom: CGFloat(isNarrow ? PageTypography.narrowPadding : PageTypography.pagePaddingBottom) * scale)
    }
}
