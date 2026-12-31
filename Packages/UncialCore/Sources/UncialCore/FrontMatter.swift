import Foundation

/// YAML front matter: a leading block delimited by `---` lines (closing may be `---` or `...`).
public enum FrontMatter {
    public static func split(_ markdown: String) -> (frontMatter: String?, body: String) {
        var text = Substring(markdown)
        if text.hasPrefix("\u{FEFF}") { text = text.dropFirst() }
        // Nearly every text has none, and says so on its first line.
        guard startsWithDelimiter(text) else { return (nil, String(text)) }
        // "\r\n" is a single Character in Swift, so match both line endings explicitly.
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" })
        guard let first = lines.first, isDelimiter(first, allowDots: false) else {
            return (nil, String(text))
        }
        guard let closing = lines.dropFirst().firstIndex(where: { isDelimiter($0, allowDots: true) }) else {
            return (nil, String(text))
        }
        let frontMatter = lines[1..<closing].joined(separator: "\n")
        lines.removeSubrange(0...closing)
        return (frontMatter, lines.joined(separator: "\n"))
    }

    /// How many leading lines `split` removes: the delimiters plus the block, 0 without front matter.
    public static func bodyLineOffset(of markdown: String) -> Int {
        var text = Substring(markdown)
        if text.hasPrefix("\u{FEFF}") { text = text.dropFirst() }
        guard startsWithDelimiter(text) else { return 0 }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" })
        guard let first = lines.first, isDelimiter(first, allowDots: false),
              let closing = lines.dropFirst().firstIndex(where: { isDelimiter($0, allowDots: true) }) else { return 0 }
        return closing + 1
    }

    /// Whether the text's first line is the delimiter front matter opens with. Asked before the text
    /// is split into its lines: the editor asks at every keystroke, of texts of any length, and a
    /// twentieth of what reading 185,000 characters took went into splitting a text that has none.
    private static func startsWithDelimiter(_ text: Substring) -> Bool {
        let bytes = text.utf8
        let end = bytes.firstIndex(of: 0x0A) ?? bytes.endIndex
        var line = text[..<end]
        if line.utf8.last == 0x0D { line = line.dropLast() }
        return isDelimiter(line, allowDots: false)
    }

    /// The block the page shows ahead of the body: a folded table with one row per top-level key
    /// (`entries(in:)`), or, when the text is no mapping of keys, the text as written in an open block:
    /// what the reader cannot read as metadata is not hidden (a note may start with a rule, a paragraph
    /// and a rule). Nothing for a blank block.
    static func renderBlock(_ frontMatter: String) -> String {
        let trimmed = frontMatter.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        guard let entries = entries(in: frontMatter), !entries.isEmpty else {
            return "<details class=\"front-matter\" open><summary>Front Matter</summary><pre>\(HTMLEscaping.escape(trimmed))</pre></details>\n"
        }
        let opening = "<details class=\"front-matter\"><summary>Front Matter</summary>"
        let rows = entries.map { "<tr><th scope=\"row\">\(HTMLEscaping.escape($0.key))</th><td>\(HTMLEscaping.escape($0.value))</td></tr>\n" }
        return opening + "<table><tbody>\n" + rows.joined() + "</tbody></table></details>\n"
    }

    /// Whether the page folds this front matter into its one-line block (`renderBlock`): a mapping of
    /// keys. Any other text it shows as written, open.
    public static func folds(_ frontMatter: String) -> Bool {
        entries(in: frontMatter)?.isEmpty == false
    }

    /// The top-level keys of a YAML mapping with what each value shows as, in order; nil when the text
    /// is no such mapping (prose, a list, a line in the first column that is no key).
    ///
    /// A reader for what front matter holds, not a YAML parser: a key is `name:` in the first column
    /// (plain or quoted), and the lines up to the next key are its value's. A scalar loses its quotes
    /// and its comment and is folded onto one line; a list, `[a, b]` or one `- item` per line, shows as
    /// `a, b`; a block scalar (`|`, `>`) and anything nested show as written, without their indentation,
    /// line breaks kept. Comment lines and blank lines between keys are skipped.
    static func entries(in frontMatter: String) -> [(key: String, value: String)]? {
        var entries: [(key: String, inline: String, lines: [Substring])] = []
        for line in frontMatter.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" }) {
            let isIndented = line.first == " " || line.first == "\t"
            let isBlank = line.allSatisfy { $0 == " " || $0 == "\t" }
            if isBlank || isIndented {
                // Before the first key there is nothing to continue; blank lines there are skipped.
                guard !entries.isEmpty else {
                    if isBlank { continue }
                    return nil
                }
                entries[entries.count - 1].lines.append(line)
            } else if line.first == "#" {
                continue
            } else if line == "-" || line.hasPrefix("- ") {
                // A list may sit in its key's own column.
                guard let last = entries.last, last.inline.isEmpty else { return nil }
                entries[entries.count - 1].lines.append(line)
            } else if let (key, inline) = keyLine(line) {
                entries.append((key, inline, []))
            } else {
                return nil
            }
        }
        guard !entries.isEmpty else { return nil }
        return entries.map { ($0.key, value(inline: $0.inline, lines: $0.lines)) }
    }

    /// `key: rest` in the first column: the key, plain or quoted, ends at a colon that a space or the
    /// line's end follows (`12:30` and `https://…` hold none).
    private static func keyLine(_ line: Substring) -> (key: String, inline: String)? {
        guard let first = line.first, !"[{?|>&*!%@`,".contains(first) else { return nil }
        let key: String
        var rest: Substring
        if first == "\"" || first == "'" {
            guard let quoted = quotedScalar(line) else { return nil }
            key = quoted.text
            rest = quoted.rest.drop { $0 == " " || $0 == "\t" }
            guard rest.first == ":" else { return nil }
            rest = rest.dropFirst()
            guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        } else {
            var colon: Substring.Index?
            var index = line.startIndex
            while index < line.endIndex {
                let next = line.index(after: index)
                if line[index] == ":", next == line.endIndex || line[next] == " " || line[next] == "\t" {
                    colon = index
                    break
                }
                index = next
            }
            guard let colon else { return nil }
            key = line[..<colon].trimmingCharacters(in: .whitespaces)
            rest = line[line.index(after: colon)...]
        }
        guard !key.isEmpty else { return nil }
        return (key, rest.trimmingCharacters(in: .whitespaces))
    }

    /// What a key's value shows as, from the text after its colon and the lines that follow.
    private static func value(inline: String, lines: [Substring]) -> String {
        // A block scalar: its lines as written, comments and blank lines included.
        if let indicator = inline.split(separator: " ").first, indicator.first == "|" || indicator.first == ">",
           indicator.dropFirst().allSatisfy({ "+-123456789".contains($0) }) {
            return dedented(lines).joined(separator: "\n").trimmingTrailingLineBreaks()
        }
        let content = lines.filter { line in
            let text = line.drop { $0 == " " || $0 == "\t" }
            return !text.isEmpty && text.first != "#"
        }
        if !inline.isEmpty {
            if content.isEmpty, inline.first == "[", let items = flowItems(inline) {
                return items.joined(separator: ", ")
            }
            // A scalar that goes on in the next lines is folded onto one.
            return ([Substring(inline)] + content).map { scalar($0) }.filter { !$0.isEmpty }.joined(separator: " ")
        }
        let nested = dedented(content)
        // One plain item per line is a list; items with keys or lines of their own stay as written.
        let items = nested.compactMap { line -> String? in
            guard line == "-" || line.hasPrefix("- ") else { return nil }
            let item = line.dropFirst().drop { $0 == " " }
            return keyLine(item) == nil ? scalar(item) : nil
        }
        if !nested.isEmpty, items.count == nested.count {
            return items.filter { !$0.isEmpty }.joined(separator: ", ")
        }
        return nested.joined(separator: "\n")
    }

    /// `lines` without the indentation they share (blank ones aside).
    private static func dedented(_ lines: [Substring]) -> [Substring] {
        func indentation(_ line: Substring) -> Int { line.prefix { $0 == " " || $0 == "\t" }.count }
        let shared = lines.filter { !$0.allSatisfy { $0 == " " || $0 == "\t" } }.map(indentation).min() ?? 0
        return lines.map { $0.dropFirst(min(shared, indentation($0))) }
    }

    /// A scalar as it shows: without its quotes, or without the comment after it.
    private static func scalar(_ text: Substring) -> String {
        let trimmed = text.drop { $0 == " " || $0 == "\t" }
        if let quoted = quotedScalar(trimmed) { return quoted.text }
        return withoutComment(trimmed).trimmingCharacters(in: .whitespaces)
    }

    /// The scalar in quotes `text` starts with, unescaped (`''` in single quotes; `\"`, `\\`, `\n` and
    /// `\t` in double ones), and what follows its closing quote; nil when it is not closed.
    private static func quotedScalar(_ text: Substring) -> (text: String, rest: Substring)? {
        guard let quote = text.first, quote == "\"" || quote == "'" else { return nil }
        var result = ""
        var index = text.index(after: text.startIndex)
        while index < text.endIndex {
            let character = text[index]
            let next = text.index(after: index)
            if character == quote {
                if quote == "'", next < text.endIndex, text[next] == "'" {
                    result.append("'")
                    index = text.index(after: next)
                    continue
                }
                return (result, text[next...])
            }
            if quote == "\"", character == "\\", next < text.endIndex {
                switch text[next] {
                case "n": result.append("\n")
                case "t": result.append("\t")
                case "\"", "\\", "/": result.append(text[next])
                default: result.append(contentsOf: text[index...next])
                }
                index = text.index(after: next)
                continue
            }
            result.append(character)
            index = next
        }
        return nil
    }

    /// `text` up to a `#` that follows whitespace, outside quotes: where a comment starts.
    private static func withoutComment(_ text: Substring) -> Substring {
        var quote: Character?
        var previous: Character = "x"
        for index in text.indices {
            let character = text[index]
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "#", previous == " " || previous == "\t" {
                return text[..<index]
            }
            previous = character
        }
        return text
    }

    /// The items of a flow list `[a, "b, c", d]`, each as a scalar shows; nil when it does not close
    /// or more than a list follows the key. A nested list or mapping stays as written.
    private static func flowItems(_ text: String) -> [String]? {
        let list = withoutComment(Substring(text)).trimmingCharacters(in: .whitespaces)
        guard list.hasPrefix("["), list.hasSuffix("]") else { return nil }
        var items: [String] = []
        var current = ""
        var quote: Character?
        var depth = 0
        for character in list.dropFirst().dropLast() {
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "[" || character == "{" {
                depth += 1
            } else if character == "]" || character == "}" {
                depth -= 1
                if depth < 0 { return nil }
            } else if character == ",", depth == 0 {
                items.append(current)
                current = ""
                continue
            }
            current.append(character)
        }
        guard quote == nil, depth == 0 else { return nil }
        items.append(current)
        return items.map { scalar(Substring($0)) }.filter { !$0.isEmpty }
    }

    /// `---` (or `...` to close) in the line's first column, trailing whitespace allowed: an indented
    /// `---` is YAML content, a block scalar's text for one (BUG-17).
    private static func isDelimiter(_ line: Substring, allowDots: Bool) -> Bool {
        var end = line.endIndex
        while end > line.startIndex, line[line.index(before: end)].isWhitespace {
            end = line.index(before: end)
        }
        let content = line[..<end]
        return content == "---" || (allowDots && content == "...")
    }
}

private extension String {
    /// Without the line breaks and blank lines at its end.
    func trimmingTrailingLineBreaks() -> String {
        var end = endIndex
        while end > startIndex, self[index(before: end)].isWhitespace { end = index(before: end) }
        return String(self[..<end])
    }
}
