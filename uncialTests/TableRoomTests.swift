import AppKit
import Testing
import UncialCore
@testable import Uncial

/// The room Live Preview keeps for a table whose picture is on its way (`TableRoom`): the page's own
/// height for a table of one line a row, and more where the cells must wrap.
@Suite struct TableRoomTests {
    private let typography = Theme.github.typography

    private func height(_ source: String, width: CGFloat = 600, scale: CGFloat = 1) -> CGFloat? {
        TableRoom.height(of: source, width: width, typography: typography, scale: scale)
    }

    /// A row is its line of text with the cell's padding and a border, and the table has one border
    /// more: the height grows by a row's with every row, and with the editor's scale.
    @Test func aRowOfOneLineIsThePagesRow() throws {
        let row = typography.bodySize * typography.lineHeight + 2 * PageTypography.cellPaddingVertical + 1
        let two = try #require(height("| a | b |\n|---|---|\n| 1 | 2 |"))
        let three = try #require(height("| a | b |\n|---|---|\n| 1 | 2 |\n| 3 | 4 |"))
        #expect(abs(two - (2 * row + typography.headerRowBorderWidth)) < 0.01)
        #expect(abs(three - two - row) < 0.01)
        let scaled = try #require(height("| a | b |\n|---|---|\n| 1 | 2 |", scale: 2))
        #expect(abs(scaled - 2 * two) < 0.01)
        // A border stays whole pixels between the scales.
        let between = try #require(height("| a | b |\n|---|---|\n| 1 | 2 |", scale: 1.5))
        #expect(abs(between - (1.5 * (two - 2 - typography.headerRowBorderWidth) + 2 + typography.headerRowBorderWidth)) < 0.01)
    }

    /// Cells too long for the width wrap, and the row is as many lines as its longest cell takes; a
    /// `<br>` breaks a line in any width. What does not show takes no room: a link's destination.
    @Test func longCellsWrap() throws {
        let short = try #require(height("| a | b |\n|---|---|\n| 1 | 2 |"))
        let long = try #require(height("| a | b |\n|---|---|\n| " + String(repeating: "word ", count: 80) + "| 2 |"))
        #expect(long > short + 2 * typography.bodySize * typography.lineHeight)
        let narrow = try #require(height("| a | b |\n|---|---|\n| " + String(repeating: "word ", count: 80) + "| 2 |", width: 300))
        #expect(narrow > long)
        let broken = try #require(height("| a | b |\n|---|---|\n| one<br>two<br/>three | 2 |"))
        #expect(abs(broken - short - 2 * typography.bodySize * typography.lineHeight) < 0.01)
        let linked = try #require(height("| a | b |\n|---|---|\n| [text](https://example.com/" + String(repeating: "long/", count: 80) + ") | 2 |"))
        #expect(abs(linked - short) < 0.01)
    }

    /// The front matter is drawn the way tables are and is none: no room is reckoned for it, nor for
    /// a single line.
    @Test func whatIsNoTableHasNoRoom() {
        #expect(height("---\ntitle: A\n---") == nil)
        #expect(height("| a | b |") == nil)
    }
}
