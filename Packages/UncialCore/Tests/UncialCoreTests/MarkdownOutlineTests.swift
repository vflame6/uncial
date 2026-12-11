import Foundation
import Testing
@testable import UncialCore

@Suite struct MarkdownOutlineTests {
    typealias Run = MarkdownOutline.Run

    @Test func headingsParagraphsAndInlineStyles() {
        let blocks = MarkdownOutline.blocks(in: "# Title\n\nSome **bold** and *soft*\ntext with `code` and [a link](x) ~~gone~~.\n")
        #expect(blocks.count == 2)
        #expect(blocks[0].kind == .heading(level: 1))
        #expect(blocks[0].text == "Title")
        #expect(blocks[1].kind == .paragraph)
        #expect(blocks[1].text == "Some bold and soft text with code and a link gone.")
        #expect(blocks[1].runs.contains(Run("bold", isStrong: true)))
        #expect(blocks[1].runs.contains(Run("soft", isEmphasis: true)))
        #expect(blocks[1].runs.contains(Run("code", isCode: true)))
        #expect(blocks[1].runs.contains(Run("a link", isLink: true)))
        #expect(blocks[1].runs.contains(Run("gone", isStrikethrough: true)))
    }

    @Test func listsCarryMarkersAndDepth() {
        let blocks = MarkdownOutline.blocks(in: "- one\n- two\n  1. nested\n  2. again\n- [x] done\n- [ ] todo\n\n3. third\n4. fourth\n")
        #expect(blocks.map(\.kind) == [
            .listItem(marker: "•"), .listItem(marker: "•"), .listItem(marker: "1."), .listItem(marker: "2."),
            .listItem(marker: "☑"), .listItem(marker: "☐"), .listItem(marker: "3."), .listItem(marker: "4."),
        ])
        #expect(blocks.map(\.listDepth) == [1, 1, 2, 2, 1, 1, 1, 1])
        #expect(blocks[2].text == "nested")
    }

    @Test func quotesCodeAndRules() {
        let blocks = MarkdownOutline.blocks(in: "> quoted\n>\n> > deeper\n\n```swift\nlet x = 1\n```\n\n---\n")
        #expect(blocks.map(\.kind) == [.paragraph, .paragraph, .code, .rule])
        #expect(blocks.map(\.quoteDepth) == [1, 2, 0, 0])
        #expect(blocks[2].runs == [Run("let x = 1\n", isCode: true)])
    }

    @Test func calloutsShowTheirTitleWithoutTheMarker() {
        let blocks = MarkdownOutline.blocks(in: "> [!tip] Hello **there**\n> body\n> more\n\n> [!NOTE]\n> only\n")
        #expect(blocks.map(\.kind) == [.paragraph, .paragraph, .paragraph, .paragraph])
        #expect(blocks.map(\.quoteDepth) == [1, 1, 1, 1])
        #expect(blocks[0].runs == [Run("Hello ", isStrong: true), Run("there", isStrong: true)])
        #expect(blocks[1].text == "body more")
        #expect(blocks[2].runs == [Run("Note", isStrong: true)])
        #expect(blocks[3].text == "only")
    }

    /// As on the page (`Callouts`): only a blockquote's first paragraph can open a callout.
    @Test func calloutsOpenOnlyWhereTheirQuoteBegins() {
        let blocks = MarkdownOutline.blocks(in: "> text\n>\n> [!note] not a title\n")
        #expect(blocks.map(\.text) == ["text", "[!note] not a title"])
        #expect(blocks[1].runs.allSatisfy { !$0.isStrong })
    }

    /// An item's bullet comes before a code block, rule or heading that starts it, once (BUG-21: the
    /// code block dropped it, the heading got a second, empty one after it).
    @Test func itemsStartingWithABlockKeepOneBullet() {
        #expect(MarkdownOutline.blocks(in: "- ```\n  code\n  ```\n").map(\.kind) == [.listItem(marker: "•"), .code])
        #expect(MarkdownOutline.blocks(in: "- # Heading\n").map(\.kind) == [.listItem(marker: "•"), .heading(level: 1)])
        #expect(MarkdownOutline.blocks(in: "1. ***\n2. b\n").map(\.kind) == [.listItem(marker: "1."), .rule, .listItem(marker: "2.")])
        let table = MarkdownOutline.blocks(in: "- | a |\n  |---|\n  | 1 |\n")
        #expect(table.map(\.kind).first == .listItem(marker: "•") && table.count == 3)
    }

    @Test func tablesBecomeRows() {
        let blocks = MarkdownOutline.blocks(in: "| a | b |\n|---|---|\n| 1 | **2** |\n")
        #expect(blocks.count == 2)
        #expect(blocks[0].kind == .tableRow(cells: [[Run("a")], [Run("b")]], isHeader: true))
        #expect(blocks[1].kind == .tableRow(cells: [[Run("1")], [Run("2", isStrong: true)]], isHeader: false))
    }

    @Test func imagesHtmlAndFrontMatter() {
        let blocks = MarkdownOutline.blocks(in: "---\ntitle: x\n---\n\n<div>raw</div>\n\n![alt text](a.png) ![](b.png)\n")
        #expect(blocks.count == 1)
        #expect(blocks[0].runs == [Run("alt text", isImage: true), Run(" "), Run("Image", isImage: true)])
    }

    @Test func stopsAtTheLimit() {
        let markdown = (1...50).map { "para \($0)" }.joined(separator: "\n\n")
        #expect(MarkdownOutline.blocks(in: markdown, limit: 7).count == 7)
        #expect(MarkdownOutline.blocks(in: "").isEmpty)
    }

    // MARK: Headings

    typealias Heading = MarkdownOutline.Heading

    /// The outline sidebar's rows: every heading, `#` or underlined, with its level and the line of the
    /// document it starts on, which is where a click sends the panes.
    @Test func headingsCarryLevelTextAndLine() {
        let headings = MarkdownOutline.headings(in: "# One\n\ntext\n\nTwo\n===\n\nThree\nmore\n---\n\n### Four ###\n###### Six\n")
        #expect(headings == [
            Heading(level: 1, text: "One", line: 1), Heading(level: 1, text: "Two", line: 5), Heading(level: 2, text: "Three more", line: 8),
            Heading(level: 3, text: "Four", line: 12), Heading(level: 6, text: "Six", line: 13),
        ])
        #expect(MarkdownOutline.headings(in: "").isEmpty)
        #expect(MarkdownOutline.headings(in: "no heading here\n").isEmpty)
    }

    /// Lines count in the whole document, as the editor and the page's `data-sourcepos` count them:
    /// cmark never sees the front matter, so its lines are added.
    @Test(arguments: ["\n", "\r\n"])
    func headingLinesCountTheFrontMatter(lineBreak: String) {
        let markdown = ["---", "title: x", "tags: [a]", "---", "", "# Title", "", "text", "", "## Next"].joined(separator: lineBreak)
        #expect(MarkdownOutline.headings(in: markdown) == [Heading(level: 1, text: "Title", line: 6), Heading(level: 2, text: "Next", line: 10)])
        let plain = ["# Title", "", "## Next"].joined(separator: lineBreak)
        #expect(MarkdownOutline.headings(in: plain).map(\.line) == [1, 3])
    }

    /// A heading's text is what the page shows: no markers, no tags, a code span's text, an image's alt text.
    @Test func headingTextIsWhatThePageShows() {
        let headings = MarkdownOutline.headings(in: "## Some **bold** *soft* `code` [link](x) ![alt](i.png) ~~gone~~ <b>raw</b> &amp; \\*\n")
        #expect(headings == [Heading(level: 2, text: "Some bold soft code link alt gone raw & *", line: 1)])
    }

    /// A formula keeps its TeX, as on the page, where cmark never reads it (`MathSource`); and a `#` line
    /// inside a `$$` block is the formula's, not a heading.
    @Test func headingsLeaveFormulasAlone() {
        #expect(MarkdownOutline.headings(in: "# Area $a*b$ and $c*d$\n") == [Heading(level: 1, text: "Area $a*b$ and $c*d$", line: 1)])
        #expect(MarkdownOutline.headings(in: "$$\nx\n# y\n$$\n\n# Real\n") == [Heading(level: 1, text: "Real", line: 6)])
    }

    /// The outline and the page agree on where every heading is: a click scrolls the page to the block
    /// whose `data-sourcepos` starts on the heading's line.
    @Test func headingLinesAreThePagesSourcePositions() throws {
        let markdown = "---\ntitle: x\n---\n# One\n\n$$\na\n# b\n$$\n\n> ## Two\n\n- item\n\n  ### Three\n\nFour\n====\n\n> [!note] Callout\n> #### Five\n"
        let html = MarkdownRenderer().renderBody(markdown, sourcePositions: true)
        let heading = try NSRegularExpression(pattern: #"<h([1-6])[^>]*\sdata-sourcepos="(\d+):"#)
        let source = html as NSString
        let onPage = heading.matches(in: html, range: NSRange(location: 0, length: source.length)).map { match in
            [Int(source.substring(with: match.range(at: 1))) ?? 0, Int(source.substring(with: match.range(at: 2))) ?? 0]
        }
        let headings = MarkdownOutline.headings(in: markdown)
        #expect(headings.map(\.text) == ["One", "Two", "Three", "Four", "Five"])
        #expect(headings.map { [$0.level, $0.line] } == onPage)
        #expect(headings.map(\.line) == [4, 11, 15, 17, 21])
    }

    /// Headings inside a quote or a list item are headings of the page too; a `#` line in code is code,
    /// and a heading without text has nothing to list.
    @Test func headingsNestAndSkipCodeAndEmptyOnes() {
        let markdown = "> # Quoted\n\n- ## In a list\n\n```\n# code\n```\n\n    # indented code\n\n#\n\n## \n\n# ![](picture.png)\n\n# Last\n"
        #expect(MarkdownOutline.headings(in: markdown) == [
            Heading(level: 1, text: "Quoted", line: 1), Heading(level: 2, text: "In a list", line: 3), Heading(level: 1, text: "Last", line: 17),
        ])
    }
}
