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

    /// The room a table too wide for the column may take (Settings ▸ Editor ▸ *Let wide tables use the
    /// window’s width*): how wide it may be in all, and how far of that may lie before the column's
    /// left edge.
    struct WideRoom: Equatable {
        let lead: CGFloat
        let width: CGFloat
    }

    /// That room in a view `viewWidth` points wide, as the sheet's `html.wide-tables` rules give it:
    /// the column and what the view has beyond the article's `--content-width`, half of it on either
    /// side. With `lineNumbers`, whose gutter stands left of the column, the half on the right alone.
    /// In a view no wider than the article it is the column.
    static func wideRoom(viewWidth: CGFloat, typography: PageTypography, scale: CGFloat, lineNumbers: Bool = false) -> WideRoom {
        let scale = max(scale, 0.01)
        let column = column(viewWidth: viewWidth, typography: typography, scale: scale, lineNumbers: lineNumbers)
        let spare = max(0, viewWidth / scale - CGFloat(typography.contentWidth)) * scale
        return lineNumbers ? WideRoom(lead: 0, width: column.width + spare / 2) : WideRoom(lead: spare / 2, width: column.width + spare)
    }

    /// How far before the column's left edge a table `width` points wide starts in `room`, the column
    /// being `column` wide: on the column's middle by whole CSS pixels, as the sheet sets it (half the
    /// column rounded down, less half the table rounded down), so a table as wide as the column
    /// stays where it is; and at the column's edge when the room has nothing before it.
    static func lead(ofTable width: CGFloat, column: CGFloat, in room: WideRoom, scale: CGFloat) -> CGFloat {
        let scale = max(scale, 0.01)
        guard room.lead > 0, width > column else { return 0 }
        return min(room.lead, max(0, (floor(width / scale / 2) - floor(column / scale / 2)) * scale))
    }
}
