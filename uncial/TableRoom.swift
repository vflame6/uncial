import AppKit
import UncialCore

/// The room a table takes on the page, reckoned from its source without laying it out: what Live
/// Preview keeps free for a table whose picture is still on its way (`ThemedTextView.room(for:)`), so
/// that the table's source does not show for that moment and the text below stands nearly where it
/// will. The height is the page's own for a table whose cells fit their lines (one line a row, the
/// cell's padding and border around it); where the cells wrap it is a guess from their lengths, with
/// the columns as wide as their longest cells are long against each other.
nonisolated enum TableRoom {
    /// An average character's width against the font's size, in the body's face.
    private static let advance = 0.5

    /// The height in points of the table `source` is, laid out `width` points wide in `typography` at
    /// `scale`; nil when the source is no table (the front matter, drawn the same way, is not).
    static func height(of source: String, width: CGFloat, typography: PageTypography, scale: CGFloat) -> CGFloat? {
        let lines = source.split(whereSeparator: \.isNewline)
        guard lines.count >= 2, !source.hasPrefix("---") else { return nil }
        // The line under the header says where the columns are, and is no row.
        let rows = ([lines[0]] + lines.dropFirst(2)).map { cells(of: $0) }
        let columns = max(1, rows.map(\.count).max() ?? 1)
        let size = typography.bodySize * Double(scale)
        let glyph = size * advance
        // What a column asks for, its longest stretch of text between two breaks, and the least it
        // takes, its longest word.
        var natural = [Double](repeating: 0, count: columns)
        var least = [Double](repeating: 0, count: columns)
        for row in rows {
            for (index, cell) in row.enumerated() {
                natural[index] = max(natural[index], Double(cell.lines.max() ?? 0) * glyph)
                least[index] = max(least[index], Double(cell.word) * glyph)
            }
        }
        // A border of one pixel on the page is whole pixels at any scale, one at least.
        let border = max(1, Double(scale).rounded(.down))
        let around = 2 * PageTypography.cellPaddingHorizontal * Double(scale) + border
        let room = Double(width) - Double(columns) * around - border
        var widths = natural
        if natural.reduce(0, +) > room {
            // The columns share the room as their longest cells go; one that cannot get as narrow as
            // its share keeps its longest word, and the others share what is left. (All of them at
            // their longest words is the table too wide for its room, which is drawn that wide.)
            var narrow = [Bool](repeating: false, count: columns)
            for _ in 0..<columns {
                let kept = (0..<columns).filter { narrow[$0] }.reduce(0) { $0 + least[$1] }
                let asked = (0..<columns).filter { !narrow[$0] }.reduce(0) { $0 + natural[$1] }
                var changed = false
                for index in 0..<columns where !narrow[index] {
                    widths[index] = asked > 0 ? max(0, room - kept) * natural[index] / asked : 0
                    if widths[index] < least[index] {
                        narrow[index] = true
                        changed = true
                    }
                }
                for index in 0..<columns where narrow[index] { widths[index] = least[index] }
                if !changed { break }
            }
        }
        let line = size * typography.lineHeight
        let padding = 2 * PageTypography.cellPaddingVertical * Double(scale)
        var height = border + (typography.headerRowBorderWidth - 1) * border
        for row in rows {
            var most = 1.0
            for (index, cell) in row.enumerated() {
                let width = max(widths[index], glyph)
                most = max(most, cell.lines.reduce(0) { $0 + max(1, (Double($1) * glyph / width).rounded(.up)) })
            }
            height += most * line + padding + border
        }
        return CGFloat(height)
    }

    /// A cell: the lengths of its lines (a `<br>` breaks one) and of its longest word, in the
    /// characters that show, more or less.
    private struct Cell: Equatable {
        var lines: [Int] = []
        var word = 0
    }

    /// A row's cells. Emphasis marks and a link's destination do not show; a wide character counts twice.
    private static func cells(of line: Substring) -> [Cell] {
        let scalars = Array(line.unicodeScalars)
        var cells: [Cell] = []
        var cell = Cell()
        var count = 0
        var spaces = 0
        var word = 0
        var index = 0
        /// Where the `<br>` that starts at `start` ends, nil when none does.
        func lineBreak(at start: Int) -> Int? {
            guard start + 3 < scalars.count, scalars[start + 1] == "b" || scalars[start + 1] == "B",
                  scalars[start + 2] == "r" || scalars[start + 2] == "R" else { return nil }
            var end = start + 3
            while end < scalars.count, scalars[end] == " " || scalars[end] == "/" { end += 1 }
            return end < scalars.count && scalars[end] == ">" ? end + 1 : nil
        }
        func shows(_ width: Int) {
            count += spaces + width
            spaces = 0
            word += width
            cell.word = max(cell.word, word)
        }
        func endLine() {
            cell.lines.append(count)
            count = 0
            spaces = 0
            word = 0
        }
        while index < scalars.count {
            let scalar = scalars[index]
            let next = index + 1 < scalars.count ? scalars[index + 1] : nil
            switch scalar {
            case "\\" where next == "|":
                shows(1)
                index += 1
            case "|":
                endLine()
                cells.append(cell)
                cell = Cell()
            case "<":
                if let end = lineBreak(at: index) {
                    endLine()
                    index = end - 1
                } else {
                    shows(1)
                }
            case "]" where next == "(":
                // A link's destination does not show.
                var end = index + 2
                while end < scalars.count, scalars[end] != ")", scalars[end] != "|" { end += 1 }
                index = end < scalars.count && scalars[end] == ")" ? end : end - 1
            case "*", "`", "[", "]":
                break
            case " ", "\t":
                if count > 0 { spaces += 1 }
                word = 0
            default:
                // A wide character is two wide and may end its line: a word of its own.
                if scalar.value >= 0x2E80 {
                    word = 0
                    shows(2)
                    word = 0
                } else {
                    shows(1)
                    // A line may break after a hyphen or a slash.
                    if scalar == "-" || scalar == "/" { word = 0 }
                }
            }
            index += 1
        }
        endLine()
        cells.append(cell)
        // The pipes at a row's ends close no cell.
        let empty = Cell(lines: [0], word: 0)
        if cells.first == empty { cells.removeFirst() }
        if cells.last == empty { cells.removeLast() }
        return cells
    }
}
