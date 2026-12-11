import Foundation
import Testing
@testable import UncialCore

/// What the editor reads from cmark to lay text out as the page does: each line's block, the quotes
/// and lists around it, and the page's margins under a block.
@Suite struct MarkdownLinesTests {
    private func lines(_ rows: String...) -> [MarkdownLines.Line] {
        MarkdownLines(rows.joined(separator: "\n")).lines
    }

    private let type = Theme.macOS.typography

    @Test func everyLineHasItsBlock() {
        let all = lines("# One", "", "text", "more", "", "Two", "===", "", "```swift", "let x", "```", "", "    code", "", "---", "", "<div>", "x", "</div>", "", "| a |", "|---|", "| 1 |", "", "[a]: /b")
        #expect(all.map(\.leaf) == [.heading(level: 1), .blank, .paragraph, .paragraph, .blank, .heading(level: 1), .setextUnderline, .blank,
                                    .fenceOpening, .fencedCode, .fenceClosing, .blank, .indentedCode, .blank, .rule, .blank, .html, .html, .html, .blank,
                                    .tableHeader, .tableDelimiter, .tableRow, .blank, .other])
        // The lines of one block share its number; blank lines have none.
        #expect(all[2].block == all[3].block && all[2].block != all[0].block && all[1].block == -1)
        #expect(all[8].block == all[10].block && all[20].block == all[22].block)
    }

    /// A soft break joins a paragraph's lines on the page; two trailing spaces or a backslash do not.
    @Test func softBreaksJoinLines() {
        let all = lines("one", "two  ", "three\\", "four", "", "- item", "  goes on")
        #expect(all.map(\.joinsNext) == [true, false, false, false, false, true, false])
    }

    @Test func containersAndItems() {
        let all = lines("- a", "  - b", "", "1. one", "1. two", "", "> q", "> - in quote", "", "- [ ] todo", "- [x] done")
        #expect(all[0].containers == [.list] && all[1].containers == [.list, .list])
        #expect(all[0].item == MarkdownLines.Item(ordinal: nil, isChecked: nil))
        // The page numbers from the list's start, whatever the source says.
        #expect(all[3].item?.ordinal == 1 && all[4].item?.ordinal == 2)
        #expect(all[6].containers == [.quote] && all[7].containers == [.quote, .list])
        #expect(all[9].item?.isChecked == false && all[10].item?.isChecked == true)
        #expect(all[7].quoteDepth == 1 && all[7].listDepth == 1)
    }

    /// A quote's `>` alone is a blank line inside the quote.
    @Test func blankLinesInsideAQuoteAreInIt() {
        let all = lines("> a", ">", "> b", "", "c")
        #expect(all[1].leaf == .blank && all[1].containers == [.quote])
        #expect(all[3].leaf == .blank && all[3].containers.isEmpty)
    }

    /// Margins that touch collapse to the largest: 16 px under a block, 24 above a heading (the macOS
    /// theme's h2 has 32), 24 around a rule, a quarter em between the items of a tight list.
    @Test func marginsBetweenBlocks() {
        let all = lines("para", "", "## Two", "text", "", "### Three", "", "---", "", "- a", "- b", "  - c", "- d", "", "end")
        func height(_ line: Int) -> Double? { all[line].marginsAfter?.height(type) }
        #expect(height(0) == 32)       // paragraph → h2
        #expect(height(2) == 16)       // heading → text right under it
        #expect(height(3) == 24)       // text → h3
        #expect(height(5) == 24)       // h3 → rule
        #expect(height(7) == 24)       // rule → list
        #expect(height(9) == 3.75)     // item → item
        #expect(height(10) == 0)       // item's text → its nested list
        #expect(height(11) == 3.75)    // nested item → the parent's next item
        #expect(height(12) == 16)      // list → paragraph
        #expect(all[14].marginsAfter == nil)
        #expect(MarkdownLines.Margins(headingLevel: 2).height(Theme.github.typography) == 24)
    }

    /// A loose list's items are paragraphs with their margins; a quote's last child has none of its
    /// own, the quote's counts.
    @Test func marginsInLooseListsAndQuotes() {
        let loose = lines("- a", "", "- b", "", "after")
        #expect(loose[0].marginsAfter?.height(type) == 16 && loose[2].marginsAfter?.height(type) == 16)
        let quote = lines("> a", ">", "> b", "", "after")
        #expect(quote[0].marginsAfter?.height(type) == 16)
        #expect(quote[2].marginsAfter == MarkdownLines.Margins(block: true))
        let nested = lines("> a", "> > b", "", "after")
        #expect(nested[0].marginsAfter?.height(type) == 16 && nested[1].marginsAfter?.height(type) == 16)
    }

    /// Raw HTML takes the margins of the element it opens with: a `<p>` has the paragraph's, a `<div>` none.
    @Test func htmlBlocksTakeTheirElementsMargins() {
        let all = lines("<p align=\"center\">", "x", "</p>", "", "<div>", "y", "</div>", "", "text")
        #expect(all[2].marginsAfter?.height(type) == 16)
        #expect(all[6].marginsAfter?.height(type) == 0)
    }

    /// A link reference definition is no block of the tree and nothing on the page: the blocks around
    /// it meet as if it were a blank line.
    @Test func definitionsStandInTheMarginBetweenBlocks() {
        let all = lines("text", "", "[a]: /b", "[c]: /d", "", "end")
        #expect(all[2].leaf == .other && all[3].leaf == .other)
        #expect(all[0].marginsAfter?.height(type) == 16 && all[2].marginsAfter == nil && all[3].marginsAfter == nil)
    }

    /// A footnote the text refers to, written at the text's end where the page sets the footnotes, is
    /// marked line by line, its first and its last line too, and the footnotes' 32 px stand above the
    /// first one. One nothing refers to is no block: the page drops it.
    @Test func footnoteDefinitions() {
        let all = lines("text[^a] and[^b]", "", "[^a]: one", "    goes on", "", "    second paragraph", "[^b]: two", "[^c]: unused")
        #expect(all.map(\.inFootnote) == [false, false, true, true, false, true, true, false])
        #expect(all.map(\.startsFootnote) == [false, false, true, false, false, false, true, false])
        #expect(all.map(\.endsFootnote) == [false, false, false, false, false, true, true, false])
        #expect(all[7].leaf == .other)
        #expect(all[0].marginsAfter == MarkdownLines.Margins(block: true, footnotes: true) && all[0].marginsAfter?.height(type) == 32)
        #expect(all[3].marginsAfter?.height(type) == 16 && all[5].marginsAfter?.height(type) == 16 && all[6].marginsAfter == nil)
    }

    /// A footnote with other text after it is not where the page shows it: its lines are no block, and
    /// the blocks around it meet as if it were not there.
    @Test func aFootnoteBeforeOtherTextIsNotShownThere() {
        let all = lines("text[^a] and[^b]", "", "[^a]: one", "    goes on", "", "after", "", "[^b]: two")
        #expect(all[2].leaf == .other && all[3].leaf == .other && !all[2].inFootnote && !all[2].startsFootnote && all[2].block == -1)
        #expect(all[0].marginsAfter == MarkdownLines.Margins(block: true) && all[3].marginsAfter == nil)
        #expect(all[7].inFootnote && all[7].startsFootnote && all[5].marginsAfter == MarkdownLines.Margins(block: true, footnotes: true))
    }

    /// The margins above the first block count where the page puts the front matter's block before it.
    @Test func marginsBeforeTheFirstBlock() {
        #expect(MarkdownLines("# Title\n\ntext").marginsBefore == MarkdownLines.Margins(headingLevel: 1))
        #expect(MarkdownLines("\n\n---\n").marginsBefore == MarkdownLines.Margins(rule: true))
        #expect(MarkdownLines("text").marginsBefore == MarkdownLines.Margins() && MarkdownLines("").marginsBefore == MarkdownLines.Margins())
    }
}
