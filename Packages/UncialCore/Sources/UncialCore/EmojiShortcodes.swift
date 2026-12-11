import Foundation

/// GitHub's emoji shortcodes: `:tada:` in a page's text becomes 🎉. The names are gemoji's (`EmojiTable`,
/// built by `scripts/build-emoji.sh`); a name it lacks stays as written. Like GitHub, a shortcode needs
/// nothing around it (`a:x:b` holds one), which is why code, formulas and attributes are left alone.
public enum EmojiShortcodes {
    /// A shortcode found in a text: where it is, colons included, its name and its emoji.
    public struct Match: Equatable, Sendable {
        public let range: NSRange
        public let name: String
        public let emoji: String
    }

    private static let table: [String: String] = {
        var table: [String: String] = [:]
        for line in EmojiTable.entries.split(separator: "\n") {
            guard let space = line.firstIndex(of: " ") else { continue }
            let scalars = line[line.index(after: space)...].split(separator: "-").compactMap { UInt32($0, radix: 16).flatMap(Unicode.Scalar.init) }
            table[String(line[..<space])] = String(String.UnicodeScalarView(scalars))
        }
        return table
    }()

    /// The same table keyed by the names' bytes, for the scan of a page.
    private static let byteTable: [[UInt8]: [UInt8]] = Dictionary(uniqueKeysWithValues: table.map { (Array($0.key.utf8), Array($0.value.utf8)) })

    /// How many shortcodes there are.
    static var count: Int { table.count }

    /// No name is longer; a run of name characters past this is no shortcode.
    private static let longestName = table.keys.map(\.utf8.count).max() ?? 0

    /// The emoji `:name:` stands for, nil for a name GitHub does not know. Names are lowercase.
    public static func emoji(for name: String) -> String? {
        table[name]
    }

    /// Every known shortcode of `text` (in `range`, the whole text by default), left to right. A name
    /// the table lacks is no shortcode, and its closing colon may open the next one: `:no:tada:` holds
    /// `:tada:`.
    public static func matches(in text: NSString, range: NSRange? = nil) -> [Match] {
        let range = range ?? NSRange(location: 0, length: text.length)
        let end = NSMaxRange(range)
        var matches: [Match] = []
        var index = range.location
        while index < end {
            guard text.character(at: index) == 0x3A else { // ":"
                index += 1
                continue
            }
            var close = index + 1
            while close < end, close - index <= longestName, let unit = UInt8(exactly: text.character(at: close)), isNameCharacter(unit) { close += 1 }
            guard close < end, close > index + 1, text.character(at: close) == 0x3A else {
                index = max(close, index + 1)
                continue
            }
            let name = text.substring(with: NSRange(location: index + 1, length: close - index - 1))
            if let emoji = table[name] {
                matches.append(Match(range: NSRange(location: index, length: close + 1 - index), name: name, emoji: emoji))
                index = close + 1
            } else {
                index = close
            }
        }
        return matches
    }

    /// The elements whose text is not prose: code, a formula, a drawing, and the ones a browser reads
    /// as raw text.
    private static let protectedElements: Set<[UInt8]> = Set(["pre", "code", "math", "svg", "script", "style", "textarea"].map { Array($0.utf8) })
    /// Of those, the ones whose content is text up to their closing tag, whatever it looks like.
    private static let rawTextElements: Set<[UInt8]> = Set(["script", "style", "textarea"].map { Array($0.utf8) })

    /// `html` with the shortcodes in its text replaced: text between tags, outside `<pre>`, `<code>`,
    /// `<math>`, `<svg>`, `<script>`, `<style>` and `<textarea>`. Tags are read as a browser's tokenizer
    /// reads them (a quoted attribute value may hold `>`), so no attribute is touched.
    static func render(_ html: String) -> String {
        guard html.contains(":") else { return html }
        let bytes = Array(html.utf8)
        let colon = UInt8(ascii: ":"), less = UInt8(ascii: "<")
        // Built only once a shortcode is found: most pages hold none, and those come back as they are.
        var output: [UInt8] = []
        var copied = 0
        var protected = 0
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == less, let markup = markup(in: bytes, at: index) {
                index = markup.end
                guard let name = markup.name, protectedElements.contains(name) else { continue }
                if markup.isClosing {
                    protected = max(0, protected - 1)
                } else if rawTextElements.contains(name) {
                    // Its content is no markup: on to its closing tag, or the end.
                    index = closingTag(of: name, in: bytes, from: index)
                } else if !(markup.isSelfClosing && foreignElements.contains(name)) {
                    protected += 1
                }
            } else if byte == colon, protected == 0 {
                var close = index + 1
                while close < bytes.count, close - index <= longestName, isNameCharacter(bytes[close]) { close += 1 }
                if close < bytes.count, close > index + 1, bytes[close] == colon, let emoji = byteTable[Array(bytes[(index + 1)..<close])] {
                    if output.isEmpty { output.reserveCapacity(bytes.count) }
                    output += bytes[copied..<index]
                    output += emoji
                    index = close + 1
                    copied = index
                } else {
                    // An unknown name's closing colon may open the next shortcode.
                    index = max(index + 1, close)
                }
            } else {
                index += 1
            }
        }
        guard copied > 0 else { return html }
        output += bytes[copied...]
        return String(decoding: output, as: UTF8.self)
    }

    /// The protected elements that `/>` closes at once: in HTML only foreign elements have that form.
    private static let foreignElements: Set<[UInt8]> = Set(["math", "svg"].map { Array($0.utf8) })

    private static func isNameCharacter(_ byte: UInt8) -> Bool {
        (byte >= 0x61 && byte <= 0x7A) || (byte >= 0x30 && byte <= 0x39) || byte == 0x5F || byte == 0x2B || byte == 0x2D
    }

    /// The markup that starts at `index` (a `<`): a tag with its lowercased name, a comment or a
    /// declaration (no name), and where it ends; nil when the `<` is text.
    private static func markup(in bytes: [UInt8], at index: Int) -> (name: [UInt8]?, isClosing: Bool, isSelfClosing: Bool, end: Int)? {
        guard index + 1 < bytes.count else { return nil }
        let greater = UInt8(ascii: ">"), slash = UInt8(ascii: "/"), dash = UInt8(ascii: "-")
        var start = index + 1
        if bytes[start] == UInt8(ascii: "!") || bytes[start] == UInt8(ascii: "?") {
            if bytes[start] == UInt8(ascii: "!"), start + 2 < bytes.count, bytes[start + 1] == dash, bytes[start + 2] == dash {
                // A comment: `<!-->` and `<!--->` are whole ones, any other runs to `-->`.
                var end = start + 3
                if end < bytes.count, bytes[end] == greater { return (nil, false, false, end + 1) }
                if end + 1 < bytes.count, bytes[end] == dash, bytes[end + 1] == greater { return (nil, false, false, end + 2) }
                while end + 2 < bytes.count, !(bytes[end] == dash && bytes[end + 1] == dash && bytes[end + 2] == greater) { end += 1 }
                return (nil, false, false, end + 2 < bytes.count ? end + 3 : bytes.count)
            }
            var end = start + 1
            while end < bytes.count, bytes[end] != greater { end += 1 }
            return (nil, false, false, min(end + 1, bytes.count))
        }
        let isClosing = bytes[start] == slash
        if isClosing { start += 1 }
        guard start < bytes.count, isLetter(bytes[start]) else { return nil }
        var nameEnd = start
        while nameEnd < bytes.count, !isTagSpace(bytes[nameEnd]), bytes[nameEnd] != slash, bytes[nameEnd] != greater { nameEnd += 1 }
        let name = bytes[start..<nameEnd].map { $0 >= 0x41 && $0 <= 0x5A ? $0 + 0x20 : $0 }
        let end = RemoteContent.attributeNames(in: bytes, from: nameEnd).end
        let isSelfClosing = end >= 2 && end <= bytes.count && bytes[end - 1] == greater && bytes[end - 2] == slash
        return (name, isClosing, isSelfClosing, end)
    }

    /// Just past the `</name>` that closes a raw-text element opened before `start`, or the end of the text.
    private static func closingTag(of name: [UInt8], in bytes: [UInt8], from start: Int) -> Int {
        var index = start
        while index + 1 < bytes.count {
            if bytes[index] == UInt8(ascii: "<"), bytes[index + 1] == UInt8(ascii: "/"), let markup = markup(in: bytes, at: index), markup.name == name {
                return markup.end
            }
            index += 1
        }
        return bytes.count
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A)
    }

    /// HTML's whitespace in tags (tab, line feed, form feed, carriage return, space).
    private static func isTagSpace(_ byte: UInt8) -> Bool {
        byte == 0x09 || byte == 0x0A || byte == 0x0C || byte == 0x0D || byte == 0x20
    }
}
