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
}
