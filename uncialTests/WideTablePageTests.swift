import AppKit
import Testing
import UncialCore
import WebKit
@testable import Uncial

/// The page's tables that take the window's width (`html.wide-tables`), laid out by WebKit: what the
/// sheet's rules make of them, and that Live Preview's measures of the same thing
/// (`InlineLayout.wideRoom`, `InlineLayout.lead`) are the page's.
@MainActor
@Suite struct WideTablePageTests {
    private struct Box {
        let x: Double
        let width: Double
        /// How much of what is in the box is out of sight, to be scrolled to sideways.
        let hidden: Double
        /// Where the table's first cell starts.
        let cell: Double

        var right: Double { x + width }
    }

    private struct Page {
        /// The article's column, where its text is, and how far the page itself scrolls sideways.
        let column: Box
        let tables: [Box]
    }

    private static func table(_ columns: Int, cell: (Int) -> String) -> String {
        let cells = (1...columns).map(cell)
        return "| " + cells.joined(separator: " | ") + " |\n|" + String(repeating: "---|", count: columns) + "\n| " + cells.joined(separator: " | ") + " |"
    }

    /// A table that fits the column, one wider than the column that a wide window holds whole, one
    /// that no window holds, and one inside a quote.
    private static let markdown = [
        "| a | b |\n|---|---|\n| 1 | 2 |",
        table(9) { "Heading number \($0)" },
        table(40) { "unbreakable_value_\($0)" },
        "> | c | d |\n> |---|---|\n> | 3 | 4 |",
    ].joined(separator: "\n\n") + "\n"

    /// The column and the four tables of the page in a window `width` px wide. The view is tall
    /// enough for the page not to scroll: a scroll bar that takes room (System Settings ▸ Appearance ▸
    /// Show scroll bars) would narrow the page on the Macs that have it.
    private func page(width: CGFloat, theme: Theme = .macOS, lineNumbers: Bool = false, wideTables: Bool = true) async throws -> Page {
        let body = MarkdownRenderer().renderBody(Self.markdown, sourcePositions: lineNumbers)
        let html = HTMLDocument.wrap(body: body, title: "t", theme: theme, lineNumbers: lineNumbers, wideTables: wideTables)
        let measured = try await withWebPage(html, size: NSSize(width: width, height: 1200)) { webView in
            try await webView.evaluateJavaScript("""
            (() => {
              const article = document.querySelector('.markdown-body'), style = getComputedStyle(article), box = article.getBoundingClientRect();
              const left = parseFloat(style.paddingLeft), right = parseFloat(style.paddingRight);
              const tables = [...document.querySelectorAll('table')].map((table) => {
                const r = table.getBoundingClientRect();
                return [r.left, r.width, table.scrollWidth - table.clientWidth, table.querySelector('th').getBoundingClientRect().left];
              });
              const root = document.documentElement;
              return [box.left + left, box.width - left - right, root.scrollWidth - root.clientWidth, 0, ...tables.flat()];
            })()
            """) as? [Double]
        }
        let numbers = try #require(measured)
        try #require(numbers.count == 4 * 5, "the page measured as \(numbers)")
        let boxes = stride(from: 0, to: numbers.count, by: 4).map { Box(x: numbers[$0], width: numbers[$0 + 1], hidden: numbers[$0 + 2], cell: numbers[$0 + 3]) }
        return Page(column: boxes[0], tables: Array(boxes.dropFirst()))
    }

    private func isClose(_ a: Double, _ b: CGFloat) -> Bool { abs(a - Double(b)) < 0.02 }

    /// In a window wider than the article, a table that fits the column stays where it is, one wider
    /// stands at its full width on the column's middle, one wider than the window has the window less
    /// the page's margins and scrolls there, and one inside a quote keeps to the quote. The text's
    /// column is where it was, the page does not scroll sideways, and `InlineLayout` has the same
    /// measures, in every theme. (Tables ended at the column's edge and scrolled sideways there,
    /// their cells wrapped to a word a line, however wide the window was.)
    @Test(arguments: Theme.allCases)
    func aTableTooWideForTheColumnTakesTheWindowsWidth(_ theme: Theme) async throws {
        let width: CGFloat = 1726
        let page = try await page(width: width, theme: theme)
        let plain = try await self.page(width: width, theme: theme, wideTables: false)
        let column = InlineLayout.column(viewWidth: width, typography: theme.typography, scale: 1)
        let room = InlineLayout.wideRoom(viewWidth: width, typography: theme.typography, scale: 1)
        #expect(isClose(page.column.x, column.x) && isClose(page.column.width, column.width) && page.column.hidden == 0, "the column is \(page.column)")
        let (fits, wider, widest, quoted) = (page.tables[0], page.tables[1], page.tables[2], page.tables[3])
        #expect(fits.cell == plain.tables[0].cell && isClose(fits.cell, column.x), "the table that fits starts at \(fits.cell)")
        try #require(wider.width > Double(column.width) + 1 && wider.width < Double(room.width) - 1, "the second table is \(wider.width) wide, not between the column and the room")
        // Within a pixel: WebKit takes half of the table's box as the screen's pixels round it, so
        // the same table starts a pixel apart on screens of one and of two pixels a point.
        let lead = InlineLayout.lead(ofTable: CGFloat(wider.width), column: column.width, in: room, scale: 1)
        #expect(abs(wider.x - Double(column.x - lead)) <= 1 && wider.hidden == 0, "the wider table is \(wider), the column \(column), the room \(room)")
        #expect(abs(wider.x + wider.width / 2 - Double(column.x + column.width / 2)) <= 1, "the wider table is not on the column's middle")
        #expect(wider.x == wider.x.rounded(), "the wider table starts between two pixels, at \(wider.x)")
        #expect(isClose(widest.x, column.x - room.lead) && isClose(widest.width, room.width) && widest.hidden > 0, "the widest table is \(widest)")
        #expect(quoted.x > Double(column.x) && quoted.right <= Double(column.x + column.width) + 0.02, "the quoted table is \(quoted)")
    }

    /// With line numbers the gutter stands left of the column: a wide table keeps the column's left
    /// edge and takes the room to the window's right, as `InlineLayout` has it.
    @Test func withLineNumbersAWideTableKeepsTheColumnsLeftEdge() async throws {
        let width: CGFloat = 1726
        let page = try await page(width: width, lineNumbers: true)
        let column = InlineLayout.column(viewWidth: width, typography: Theme.macOS.typography, scale: 1, lineNumbers: true)
        let room = InlineLayout.wideRoom(viewWidth: width, typography: Theme.macOS.typography, scale: 1, lineNumbers: true)
        #expect(isClose(page.column.x, column.x) && isClose(page.column.width, column.width) && page.column.hidden == 0, "the column is \(page.column)")
        let (wider, widest) = (page.tables[1], page.tables[2])
        #expect(isClose(wider.x, column.x) && wider.width > Double(column.width) + 1 && wider.hidden == 0, "the wider table is \(wider)")
        #expect(isClose(widest.x, column.x) && isClose(widest.width, room.width) && widest.hidden > 0, "the widest table is \(widest)")
    }

    /// A page that is not asked keeps its tables in the column (Quick Look's, an export), and so
    /// does a window no wider than the article, where there is nothing to take.
    @Test func tablesKeepToTheColumnWhereThereIsNoMoreToTake() async throws {
        let plain = try await page(width: 1726, wideTables: false)
        #expect(plain.tables.allSatisfy { $0.x >= plain.column.x - 0.02 && $0.right <= plain.column.right + 0.02 }, "\(plain.tables)")
        for width: CGFloat in [700, 600] {
            let narrow = try await page(width: width)
            let column = InlineLayout.column(viewWidth: width, typography: Theme.macOS.typography, scale: 1)
            #expect(InlineLayout.wideRoom(viewWidth: width, typography: Theme.macOS.typography, scale: 1).width == column.width)
            #expect(isClose(narrow.column.x, column.x) && narrow.column.hidden == 0)
            #expect(narrow.tables.allSatisfy { $0.x >= narrow.column.x - 0.02 && $0.right <= narrow.column.right + 0.02 }, "at \(width): \(narrow.tables)")
        }
    }
}
