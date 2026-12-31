import Foundation
import Testing
import UncialCore
@testable import Uncial

@Suite struct InlineLayoutTests {
    /// The page's `.markdown-body`: at most `--content-width` wide, centered, 40 px of padding at the
    /// sides and 32 above. Live Preview's text starts and ends where the page's does.
    @Test func columnIsThePagesInAWideView() {
        let column = InlineLayout.column(viewWidth: 1000, typography: Theme.macOS.typography, scale: 1)
        #expect(column == InlineLayout.Column(x: 160, width: 680, top: 32, bottom: 64))
        #expect(InlineLayout.column(viewWidth: 1000, typography: Theme.github.typography, scale: 1).width == 780)
    }

    /// Narrower than the content width the article fills the view, and at 640 px and less its padding
    /// is 16 all around, as the sheet's media query has it.
    @Test func columnFillsANarrowView() {
        #expect(InlineLayout.column(viewWidth: 700, typography: Theme.macOS.typography, scale: 1) == InlineLayout.Column(x: 40, width: 620, top: 32, bottom: 64))
        #expect(InlineLayout.column(viewWidth: 600, typography: Theme.macOS.typography, scale: 1) == InlineLayout.Column(x: 16, width: 568, top: 16, bottom: 16))
    }

    /// The page zooms with the text size, so every CSS pixel is `scale` points and the media query
    /// answers for the zoomed width.
    @Test func columnScalesWithTheTextSize() {
        let column = InlineLayout.column(viewWidth: 1000, typography: Theme.macOS.typography, scale: 1.25)
        #expect(column == InlineLayout.Column(x: 75, width: 850, top: 40, bottom: 80))
        #expect(InlineLayout.column(viewWidth: 700, typography: Theme.macOS.typography, scale: 1.25).x == 20)
    }

    /// With line numbers the page's left padding is the 4.5 em gutter.
    @Test func columnLeavesTheGutterForLineNumbers() {
        let column = InlineLayout.column(viewWidth: 1000, typography: Theme.macOS.typography, scale: 1, lineNumbers: true)
        #expect(column.x == 120 + 67.5 && column.width == 760 - 67.5 - 40)
    }

    /// A table too wide for the column may take what the view has beyond the article, half of it on
    /// either side of the column; in a view no wider than the article it has the column and no more.
    /// (`WideTablePageTests` hold these measures to what WebKit makes of the sheet.)
    @Test func aWideTablesRoomIsTheColumnAndWhatTheViewHasBeyondTheArticle() {
        let typography = Theme.macOS.typography
        #expect(InlineLayout.wideRoom(viewWidth: 1726, typography: typography, scale: 1) == InlineLayout.WideRoom(lead: 483, width: 1646))
        #expect(InlineLayout.wideRoom(viewWidth: 700, typography: typography, scale: 1) == InlineLayout.WideRoom(lead: 0, width: 620))
        #expect(InlineLayout.wideRoom(viewWidth: 600, typography: typography, scale: 1) == InlineLayout.WideRoom(lead: 0, width: 568))
        // The page zooms with the text size: at 1.25 the article is 950 points wide.
        #expect(InlineLayout.wideRoom(viewWidth: 1750, typography: typography, scale: 1.25) == InlineLayout.WideRoom(lead: 400, width: 1650))
    }

    /// With line numbers the gutter stands left of the column: such a table keeps the column's left
    /// edge and has the room to the view's right.
    @Test func aWideTablesRoomLeavesTheLineNumbersTheirGutter() {
        let room = InlineLayout.wideRoom(viewWidth: 1726, typography: Theme.macOS.typography, scale: 1, lineNumbers: true)
        #expect(room == InlineLayout.WideRoom(lead: 0, width: 652.5 + 483))
        #expect(InlineLayout.lead(ofTable: 1000, column: 652, in: room, scale: 1) == 0)
    }

    /// A table wider than the column stands on the column's middle, by whole CSS pixels as the sheet
    /// rounds them (half the column rounded down, less half the table rounded down); one that fits
    /// starts where the column does.
    @Test func aWideTableStandsOnTheColumnsMiddle() {
        let room = InlineLayout.wideRoom(viewWidth: 1726, typography: Theme.macOS.typography, scale: 1)
        #expect(InlineLayout.lead(ofTable: 1082.42, column: 680, in: room, scale: 1) == 201)
        #expect(InlineLayout.lead(ofTable: 1646, column: 680, in: room, scale: 1) == 483)
        #expect(InlineLayout.lead(ofTable: 680, column: 680, in: room, scale: 1) == 0 && InlineLayout.lead(ofTable: 300, column: 680, in: room, scale: 1) == 0)
        // At twice the size a CSS pixel is two points: 1,001 px beside 680.
        #expect(InlineLayout.lead(ofTable: 2002, column: 1360, in: InlineLayout.WideRoom(lead: 900, width: 3160), scale: 2) == 320)
    }
}
