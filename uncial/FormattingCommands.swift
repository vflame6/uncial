import Foundation

/// What the Format menu's commands do to the text. Each is one edit (`AutoPairing.Edit`: a range, what
/// replaces it, the selection after), so each is one undo step; nil when there is nothing to do. Pure:
/// the text and the selection in, the edit out.
///
/// *Inline styles* (bold `**`, italic `*`, strikethrough `~~`, code in backticks) are toggles. A
/// selection is wrapped, or unwrapped when a span of the style holds it (bold on the `b` of `**a b c**`
/// takes that bold off); the spaces at its ends stay outside the markers, and so does what makes a
/// line a list item, a quote or a heading. A selection over several lines is toggled line by line, off
/// only when every line has the style. With nothing selected the caret's word is toggled; outside a
/// word the command opens an empty pair (`**` on both sides of the caret, closed again by the same
/// command), and at a span's marker it steps over the marker: bold, the text, bold again leaves the
/// caret after the bold text, as in a word processor. Spans are read the way CommonMark reads them
/// (`scan(_:in:)`), so `_this_` is italic and the underscores of `snake_case` are not; text inside a
/// code span is no Markdown, so there the code span is what a style goes around.
///
/// *Link* wraps the selection as `[text]()` with the caret where the address goes (an address that is
/// selected becomes the destination), and takes a link the caret is in off again. `linkPaste` is the
/// address pasted over a selection.
///
/// The *line* commands work on every line the selection touches (not one that only starts where it
/// ends), blank lines left out unless there is only the caret's line: heading levels a `#` at a time,
/// the list styles (plain, bullet, numbered, task: a line has one, and a command on lines that all
/// have its style makes them plain), a task's box, four spaces of indentation, and moving the lines
/// past the line above or below.
nonisolated enum FormattingCommands {
    enum Command: String, CaseIterable, Sendable {
        case bold, italic, strikethrough, inlineCode, link
        case increaseHeadingLevel, decreaseHeadingLevel
        case bulletList, numberedList, taskList, toggleTaskDone
        case indent, outdent
        case moveLineUp, moveLineDown

        /// The Format menu, group by group.
        static let menuGroups: [[Command]] = [
            [.bold, .italic, .strikethrough, .inlineCode, .link],
            [.increaseHeadingLevel, .decreaseHeadingLevel],
            [.bulletList, .numberedList, .taskList, .toggleTaskDone],
            [.indent, .outdent],
            [.moveLineUp, .moveLineDown],
        ]
    }

    /// The edit `command` makes for `selection` (clipped to the text), nil when it has nothing to do.
    static func edit(_ command: Command, in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        // The editor hands over its storage's own, mutable string: every regex search of that would copy
        // it to bridge it, once per line. One copy here, and an immutable string bridges as it is.
        let text = text.copy() as? NSString ?? text
        let location = min(selection.location, text.length)
        let selection = NSRange(location: location, length: min(selection.length, text.length - location))
        switch command {
        case .bold: return toggle(.bold, in: text, selection: selection)
        case .italic: return toggle(.italic, in: text, selection: selection)
        case .strikethrough: return toggle(.strikethrough, in: text, selection: selection)
        case .inlineCode: return toggle(.code, in: text, selection: selection)
        case .link: return link(in: text, selection: selection)
        case .increaseHeadingLevel: return headingLevel(by: 1, in: text, selection: selection)
        case .decreaseHeadingLevel: return headingLevel(by: -1, in: text, selection: selection)
        case .bulletList: return list(.bullet, in: text, selection: selection)
        case .numberedList: return list(.numbered, in: text, selection: selection)
        case .taskList: return list(.task, in: text, selection: selection)
        case .toggleTaskDone: return taskDone(in: text, selection: selection)
        case .indent: return indent(in: text, selection: selection)
        case .outdent: return outdent(in: text, selection: selection)
        case .moveLineUp: return moveLines(up: true, in: text, selection: selection)
        case .moveLineDown: return moveLines(up: false, in: text, selection: selection)
        }
    }

    /// An address pasted over a selection makes the selection a link to it: `url` one http, https or
    /// mailto address and nothing else, the selection text on one line that is no address itself (that
    /// one the paste replaces). The spaces at the selection's ends stay outside the link; the caret
    /// goes after it. nil for any other paste.
    static func linkPaste(_ url: String, in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        let text = text.copy() as? NSString ?? text
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard selection.length > 0, NSMaxRange(selection) <= text.length, isAddress(address),
              NSMaxRange(selection) <= line(at: selection.location, in: text).contentsEnd else { return nil }
        let target = trimmed(selection, in: text)
        let label = text.substring(with: target)
        guard target.length > 0, !isAddress(label) else { return nil }
        let replacement = "[\(label)](\(destination(for: address)))"
        return AutoPairing.Edit(range: target, replacement: replacement, selection: NSRange(location: target.location + (replacement as NSString).length, length: 0))
    }

    private static let space: unichar = 0x20
    private static let tab: unichar = 0x09
    private static let backslash: unichar = 0x5C
    private static let backtick: unichar = 0x60
    private static let star: unichar = 0x2A
    private static let underscore: unichar = 0x5F
    private static let tilde: unichar = 0x7E

    // MARK: Changes

    /// Replacements at places of the text, apart from each other, that go into it as one edit.
    private struct Changes {
        private var items: [(range: NSRange, replacement: String)] = []

        mutating func replace(_ range: NSRange, with replacement: String) {
            guard range.length > 0 || !replacement.isEmpty else { return }
            items.append((range, replacement))
        }

        mutating func insert(_ string: String, at location: Int) {
            replace(NSRange(location: location, length: 0), with: string)
        }

        mutating func delete(_ range: NSRange) {
            replace(range, with: "")
        }

        private var sorted: [(range: NSRange, replacement: String)] {
            items.sorted { $0.range.location < $1.range.location }
        }

        /// Where the place `index` of the text is once the changes are made. A place inside a replaced
        /// stretch goes as far into the replacement as that reaches; text put in right at `index`
        /// comes before it when `after`.
        func map(_ index: Int, after: Bool) -> Int {
            var mapped = index
            for item in items {
                let length = (item.replacement as NSString).length
                let end = NSMaxRange(item.range)
                if end < index || (end == index && (item.range.length > 0 || after)) {
                    mapped += length - item.range.length
                } else if item.range.location < index, index < end {
                    let offset = index - item.range.location
                    mapped += min(offset, length) - offset
                }
            }
            return mapped
        }

        /// The changes as one edit of `text`: the stretch from the first to the last, with the text
        /// between them as it is. `selection` moves along: its start stays with the text after it, its
        /// end with the text before it, so text put in at either end stays outside.
        func edit(in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
            let sorted = sorted
            guard let first = sorted.first, let last = sorted.last else { return nil }
            let range = NSRange(location: first.range.location, length: NSMaxRange(last.range) - first.range.location)
            var replacement = ""
            var position = range.location
            for item in sorted {
                replacement += text.substring(with: NSRange(location: position, length: item.range.location - position))
                replacement += item.replacement
                position = NSMaxRange(item.range)
            }
            let start = map(selection.location, after: true)
            let end = selection.length == 0 ? start : max(start, map(NSMaxRange(selection), after: false))
            return AutoPairing.Edit(range: range, replacement: replacement, selection: NSRange(location: start, length: end - start))
        }
    }

    // MARK: Lines

    /// A line of the text: where it starts, where its text ends, and where its line break ends.
    private struct Line {
        let start: Int
        let contentsEnd: Int
        let end: Int

        var content: NSRange { NSRange(location: start, length: contentsEnd - start) }
    }

    private static func line(at location: Int, in text: NSString) -> Line {
        var start = 0, end = 0, contentsEnd = 0
        text.getLineStart(&start, end: &end, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
        return Line(start: start, contentsEnd: contentsEnd, end: end)
    }

    /// The lines `selection` touches, in order. A line that only starts where a selection ends is not
    /// one of them: a selection of whole lines ends there.
    private static func lines(of selection: NSRange, in text: NSString) -> [Line] {
        var lines = [line(at: selection.location, in: text)]
        while let last = lines.last, last.end < NSMaxRange(selection), last.end > last.start {
            lines.append(line(at: last.end, in: text))
        }
        return lines
    }

    private static func isBlank(_ line: Line, in text: NSString) -> Bool {
        trimmed(line.content, in: text).length == 0
    }

    /// `range` without the spaces and tabs at its ends.
    private static func trimmed(_ range: NSRange, in text: NSString) -> NSRange {
        var start = range.location
        var end = NSMaxRange(range)
        while start < end, [space, tab].contains(text.character(at: start)) { start += 1 }
        while end > start, [space, tab].contains(text.character(at: end - 1)) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    private static func regex(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: options)
    }

    private static func match(_ regex: NSRegularExpression, _ line: Line, in text: NSString) -> NSTextCheckingResult? {
        regex.firstMatch(in: text as String, range: line.content)
    }

    // MARK: Inline styles

    /// A delimited stretch of a line: `**strong**`, `_emphasis_`, `~~struck~~` or a code span.
    private struct Span {
        enum Kind {
            case strong, emphasis, strikethrough, code
        }

        let kind: Kind
        let open: NSRange
        let close: NSRange

        var range: NSRange { NSRange(location: open.location, length: NSMaxRange(close) - open.location) }
        var content: NSRange { NSRange(location: NSMaxRange(open), length: close.location - NSMaxRange(open)) }

        /// Whether `target` lies in the span, its markers counted in.
        func holds(_ target: NSRange) -> Bool {
            open.location <= target.location && NSMaxRange(target) <= NSMaxRange(close)
        }
    }

    /// An inline style as a command writes it: the kind of span, and the delimiter that makes one.
    private struct Marker {
        let kind: Span.Kind
        let character: unichar
        let length: Int

        static let bold = Marker(kind: .strong, character: star, length: 2)
        static let italic = Marker(kind: .emphasis, character: star, length: 1)
        static let strikethrough = Marker(kind: .strikethrough, character: tilde, length: 2)
        static let code = Marker(kind: .code, character: backtick, length: 1)

        var string: String { String(repeating: String(utf16CodeUnits: [character], count: 1), count: length) }

        /// Whether a span of `kind` is made of the delimiters this style shares: stars and underscores
        /// make bold and italic between them.
        func shares(_ kind: Span.Kind) -> Bool {
            switch self.kind {
            case .strong, .emphasis: kind == .strong || kind == .emphasis
            case .strikethrough, .code: kind == self.kind
            }
        }

        /// Whether `count` delimiters of a run of `total` hold the style: two stars of them are bold, an
        /// odd one is italic; tildes and backticks count as the whole run only.
        func isOn(_ count: Int, of total: Int) -> Bool {
            switch kind {
            case .strong: count >= 2
            case .emphasis: count % 2 == 1
            case .strikethrough, .code: count == total && total > 0
            }
        }

        /// How many delimiters of a run of `total` are this style's.
        func size(in total: Int) -> Int {
            switch kind {
            case .strong, .emphasis: length
            case .strikethrough, .code: total
            }
        }
    }

    private static func toggle(_ marker: Marker, in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        selection.length == 0 ? toggle(marker, in: text, caret: selection.location) : toggle(marker, in: text, selected: selection)
    }

    /// A selection: the selected part of every line, off when all of them have the style, on otherwise
    /// for those that lack it.
    private static func toggle(_ marker: Marker, in text: NSString, selected selection: NSRange) -> AutoPairing.Edit? {
        var parts: [(target: NSRange, span: Span?)] = []
        for line in lines(of: selection, in: text) {
            let part = styled(selection, on: line, in: text)
            guard part.length > 0 else { continue }
            let scan = scan(line, in: text)
            let target = marker.kind == .code ? part : covering(part, in: scan.spans)
            parts.append((target, span(of: marker, holding: target, scan: scan, in: text, line: line)))
        }
        guard !parts.isEmpty else { return nil }
        var changes = Changes()
        if parts.allSatisfy({ $0.span != nil }) {
            for part in parts {
                if let span = part.span { unwrap(span, in: text, changes: &changes) }
            }
        } else {
            for part in parts where part.span == nil {
                wrap(part.target, with: marker, in: text, changes: &changes)
            }
        }
        return changes.edit(in: text, selection: selection)
    }

    /// Nothing selected: the caret's word; or a step over a marker the caret stands at; or the span the
    /// caret is in, off; or an empty pair, opened or closed again.
    private static func toggle(_ marker: Marker, in text: NSString, caret: Int) -> AutoPairing.Edit? {
        let line = line(at: caret, in: text)
        let scan = scan(line, in: text)
        let spans = scan.spans
        let selection = NSRange(location: caret, length: 0)
        var changes = Changes()
        if let word = word(around: caret, in: text, line: line) {
            let target = marker.kind == .code ? word : covering(word, in: spans)
            if let span = span(of: marker, holding: target, scan: scan, in: text, line: line) {
                unwrap(span, in: text, changes: &changes)
            } else {
                wrap(target, with: marker, in: text, changes: &changes)
            }
            return changes.edit(in: text, selection: selection)
        }
        if let stop = step(marker, from: caret, scan: scan, in: text, line: line) {
            return AutoPairing.Edit(range: NSRange(location: stop, length: 0), replacement: "", selection: NSRange(location: stop, length: 0))
        }
        let around = spans.filter { $0.kind == marker.kind && NSMaxRange($0.open) < caret && caret < $0.close.location }
        if let span = around.min(by: { $0.range.length < $1.range.length }) {
            unwrap(span, in: text, changes: &changes)
            return changes.edit(in: text, selection: selection)
        }
        // A pair with nothing in it yet: the style's own delimiters on both sides of the caret, where
        // they delimit no span.
        let depth = min(scan.bare(marker.character, before: caret, in: text, limit: line.start),
                        scan.bare(marker.character, from: caret, in: text, limit: line.contentsEnd))
        if marker.isOn(depth, of: depth) {
            let size = marker.size(in: depth)
            return AutoPairing.Edit(range: NSRange(location: caret - size, length: 2 * size), replacement: "", selection: NSRange(location: caret - size, length: 0))
        }
        return AutoPairing.Edit(range: selection, replacement: marker.string + marker.string, selection: NSRange(location: caret + marker.length, length: 0))
    }

    /// Where the command takes a caret that stands at, or in, a run of delimiters that opens or closes
    /// spans of the style's family. The delimiters of a closing run still ahead of the caret are the
    /// styles still on there (two stars bold, an odd one italic), those of an opening run behind it
    /// likewise; the command moves the caret past its own, out of the style or into it. No place
    /// inside a run of two (one bold marker) or of more than three is a stop. nil when the caret
    /// stands at no such run, or the style has no stop to go to.
    private static func step(_ marker: Marker, from caret: Int, scan: Scan, in text: NSString, line: Line) -> Int? {
        for span in scan.spans where marker.shares(span.kind) {
            for (delimiter, closes) in [(span.close, true), (span.open, false)] {
                let character = text.character(at: delimiter.location)
                var start = delimiter.location
                var end = NSMaxRange(delimiter)
                while start > line.start, text.character(at: start - 1) == character, !scan.literal.contains(start - 1) { start -= 1 }
                while end < line.contentsEnd, text.character(at: end) == character, !scan.literal.contains(end) { end += 1 }
                guard start <= caret, caret <= end else { continue }
                let total = end - start
                let behind = caret - start
                let size = marker.size(in: total)
                let isOn = marker.isOn(closes ? total - behind : behind, of: total)
                let stop = closes == isOn ? behind + size : behind - size
                guard stop >= 0, stop <= total, stop == 0 || stop == total || total == 3 else { continue }
                return start + stop
            }
        }
        return nil
    }

    /// The part of `selection` on `line` that an inline style goes on: without what makes the line a
    /// list item, a quote or a heading, and without the spaces at its ends.
    private static func styled(_ selection: NSRange, on line: Line, in text: NSString) -> NSRange {
        let prefix = match(blockPrefix, line, in: text).map { NSMaxRange($0.range) } ?? line.start
        let start = max(selection.location, prefix)
        let end = min(NSMaxRange(selection), line.contentsEnd)
        return end > start ? trimmed(NSRange(location: start, length: end - start), in: text) : NSRange(location: start, length: 0)
    }

    /// Quote markers, indentation, then a list marker with a task's box, or a heading's hashes.
    private static let blockPrefix = regex(#"^(?:[ \t]{0,3}>[ \t]?)*[ \t]*(?:(?:[-+*]|\d{1,9}[.)])[ \t]+(?:\[[ xX]\][ \t]+)?|#{1,6}[ \t]+)?"#)

    /// `range` grown over the code spans it reaches into: what is inside one is no Markdown, so a
    /// style goes around the span.
    private static func covering(_ range: NSRange, in spans: [Span]) -> NSRange {
        var covered = range
        for span in spans where span.kind == .code && NSIntersectionRange(span.range, range).length > 0 {
            covered = NSUnionRange(covered, span.range)
        }
        return covered
    }

    /// The span of the style that `target` lies in, the innermost one. Failing that, the style's own
    /// delimiters right outside `target` or at its two ends, where they delimit no span: what the
    /// command put around a selection may be no emphasis as CommonMark reads it (the closing marker of
    /// `**word.**b` closes nothing), and comes off again all the same.
    private static func span(of marker: Marker, holding target: NSRange, scan: Scan, in text: NSString, line: Line) -> Span? {
        if let span = scan.spans.filter({ $0.kind == marker.kind && $0.holds(target) }).min(by: { $0.range.length < $1.range.length }) {
            return span
        }
        func markers(_ before: Int, _ after: Int, open: Int, close: Int) -> Span? {
            let depth = min(before, after)
            guard marker.isOn(depth, of: max(before, after)) else { return nil }
            let size = marker.size(in: depth)
            return Span(kind: marker.kind, open: NSRange(location: open - size, length: size), close: NSRange(location: close, length: size))
        }
        let end = NSMaxRange(target)
        if let outside = markers(scan.bare(marker.character, before: target.location, in: text, limit: line.start),
                                 scan.bare(marker.character, from: end, in: text, limit: line.contentsEnd), open: target.location, close: end) {
            return outside
        }
        let leading = scan.bare(marker.character, from: target.location, in: text, limit: end)
        let trailing = scan.bare(marker.character, before: end, in: text, limit: target.location)
        guard leading + trailing < target.length else { return nil }
        return markers(leading, trailing, open: target.location + leading, close: end - trailing)
    }

    /// Takes the span's markers out; with a code span's, the spaces that keep a backtick of the code
    /// apart from them.
    private static func unwrap(_ span: Span, in text: NSString, changes: inout Changes) {
        var open = span.open
        var close = span.close
        let content = span.content
        if span.kind == .code, content.length >= 3, text.character(at: content.location) == space, text.character(at: NSMaxRange(content) - 1) == space,
           text.character(at: content.location + 1) == backtick || text.character(at: NSMaxRange(content) - 2) == backtick {
            open.length += 1
            close = NSRange(location: close.location - 1, length: close.length + 1)
        }
        changes.delete(open)
        changes.delete(close)
    }

    /// Puts the style's markers around `target`. Code that holds backticks gets a longer run of them,
    /// and a space on each side when it starts or ends with one (CommonMark takes those off again).
    private static func wrap(_ target: NSRange, with marker: Marker, in text: NSString, changes: inout Changes) {
        var opener = marker.string
        var closer = marker.string
        if marker.kind == .code {
            var longest = 0
            var run = 0
            for index in target.location..<NSMaxRange(target) {
                run = text.character(at: index) == backtick ? run + 1 : 0
                longest = max(longest, run)
            }
            let ticks = String(repeating: "`", count: longest + 1)
            let padding = text.character(at: target.location) == backtick || text.character(at: NSMaxRange(target) - 1) == backtick ? " " : ""
            opener = ticks + padding
            closer = padding + ticks
        }
        changes.insert(opener, at: target.location)
        changes.insert(closer, at: NSMaxRange(target))
    }

    /// The word the caret is in, with letters or digits on both sides of the caret. Underscores and
    /// apostrophes inside it belong to it (`snake_case`, `don't`), at its ends they do not (`_this_`).
    private static func word(around caret: Int, in text: NSString, line: Line) -> NSRange? {
        func isLetter(_ unit: unichar) -> Bool {
            UnicodeScalar(unit).map(CharacterSet.alphanumerics.contains) ?? false
        }
        func isInWord(_ unit: unichar) -> Bool {
            isLetter(unit) || unit == underscore || unit == 0x27 || unit == 0x2019
        }
        var start = caret
        var end = caret
        while start > line.start, isInWord(text.character(at: start - 1)) { start -= 1 }
        while end < line.contentsEnd, isInWord(text.character(at: end)) { end += 1 }
        while start < end, !isLetter(text.character(at: start)) { start += 1 }
        while end > start, !isLetter(text.character(at: end - 1)) { end -= 1 }
        return start < caret && caret < end ? NSRange(location: start, length: end - start) : nil
    }

    // MARK: Spans

    /// What a line holds for the inline styles: its spans, and the characters that are text whatever
    /// they are (inside a code span, or escaped with a backslash).
    private struct Scan {
        let spans: [Span]
        let literal: IndexSet

        /// How many of `character` stand from `index` on, up to `limit`, and delimit no span: a marker
        /// put there that makes none, or half of an empty pair.
        func bare(_ character: unichar, from index: Int, in text: NSString, limit: Int) -> Int {
            var count = 0
            while index + count < limit, text.character(at: index + count) == character, !literal.contains(index + count) { count += 1 }
            return delimits(NSRange(location: index, length: count)) ? 0 : count
        }

        /// The same, back from `index` down to `limit`.
        func bare(_ character: unichar, before index: Int, in text: NSString, limit: Int) -> Int {
            var count = 0
            while index - count > limit, text.character(at: index - count - 1) == character, !literal.contains(index - count - 1) { count += 1 }
            return delimits(NSRange(location: index - count, length: count)) ? 0 : count
        }

        private func delimits(_ run: NSRange) -> Bool {
            spans.contains { NSIntersectionRange($0.open, run).length > 0 || NSIntersectionRange($0.close, run).length > 0 }
        }
    }

    /// A run of `*`, `_` or `~` as CommonMark's inline parser keeps it: whether it can open and close,
    /// and how much of it is still unmatched (a closer is used up from its left, an opener from its right).
    private struct Delimiter {
        let character: unichar
        let location: Int
        let length: Int
        let canOpen: Bool
        let canClose: Bool
        var remaining: Int
        var consumed = 0
        var isActive = true
    }

    /// The spans of a line as the page shows them: code spans first (a run of backticks up to the
    /// next run of the same length; nothing inside is Markdown, and an escaped character delimits
    /// nothing), then emphasis by CommonMark's delimiter algorithm (flanking runs, a closer taking the
    /// nearest opener of its character, two delimiters at a time while both have them, the rule of
    /// three, `_` never inside a word) and GFM's strikethrough (one or two tildes on each side, the
    /// same number). `***x***` is strong inside emphasis, as cmark has it.
    private static func scan(_ line: Line, in text: NSString) -> Scan {
        var spans: [Span] = []
        var literal = IndexSet()
        var index = line.start
        while index < line.contentsEnd {
            let unit = text.character(at: index)
            if unit == backslash, index + 1 < line.contentsEnd, isASCIIPunctuation(text.character(at: index + 1)) {
                literal.insert(index + 1)
                index += 2
            } else if unit == backtick {
                let length = runLength(at: index, in: text, end: line.contentsEnd)
                if let close = closingBackticks(length, from: index + length, in: text, end: line.contentsEnd) {
                    spans.append(Span(kind: .code, open: NSRange(location: index, length: length), close: NSRange(location: close, length: length)))
                    literal.insert(integersIn: index..<(close + length))
                    index = close + length
                } else {
                    index += length
                }
            } else {
                index += 1
            }
        }

        var delimiters: [Delimiter] = []
        index = line.start
        while index < line.contentsEnd {
            let unit = text.character(at: index)
            guard [star, underscore, tilde].contains(unit), !literal.contains(index) else {
                index += 1
                continue
            }
            var length = 1
            while index + length < line.contentsEnd, text.character(at: index + length) == unit, !literal.contains(index + length) { length += 1 }
            let flanks = flanking(NSRange(location: index, length: length), in: text, line: line)
            // Three tildes and more are no strikethrough.
            if unit != tilde || length <= 2 {
                delimiters.append(Delimiter(character: unit, location: index, length: length, canOpen: flanks.canOpen, canClose: flanks.canClose, remaining: length))
            }
            index += length
        }

        index = 0
        while index < delimiters.count {
            let closer = delimiters[index]
            guard closer.isActive, closer.canClose, closer.remaining > 0 else {
                index += 1
                continue
            }
            var found: Int?
            var candidate = index - 1
            while candidate >= 0, found == nil {
                let opener = delimiters[candidate]
                if opener.isActive, opener.canOpen, opener.remaining > 0, opener.character == closer.character {
                    if closer.character == tilde {
                        if opener.length == closer.length { found = candidate }
                    } else if !(closer.canOpen || opener.canClose) || closer.length % 3 == 0 || (opener.length + closer.length) % 3 != 0 {
                        found = candidate
                    }
                }
                candidate -= 1
            }
            guard let found else {
                // A closer that cannot open either will never match.
                if !closer.canOpen { delimiters[index].isActive = false }
                index += 1
                continue
            }
            let opener = delimiters[found]
            let used = closer.character == tilde ? closer.length : (opener.remaining >= 2 && closer.remaining >= 2 ? 2 : 1)
            let kind: Span.Kind = closer.character == tilde ? .strikethrough : (used == 2 ? .strong : .emphasis)
            spans.append(Span(kind: kind, open: NSRange(location: opener.location + opener.remaining - used, length: used),
                              close: NSRange(location: closer.location + closer.consumed, length: used)))
            delimiters[found].remaining -= used
            delimiters[index].remaining -= used
            delimiters[index].consumed += used
            for between in (found + 1)..<index { delimiters[between].isActive = false }
            if delimiters[index].remaining == 0 { index += 1 }
        }
        return Scan(spans: spans, literal: literal)
    }

    /// CommonMark's flanking: a run can open when it is left-flanking (not followed by whitespace, and
    /// not by punctuation unless whitespace or punctuation comes before it), close when right-flanking
    /// (the mirror); a `_` run that is both opens only after punctuation and closes only before it.
    /// The line's start and end count as whitespace.
    private static func flanking(_ run: NSRange, in text: NSString, line: Line) -> (canOpen: Bool, canClose: Bool) {
        let before = run.location > line.start ? text.substring(with: text.rangeOfComposedCharacterSequence(at: run.location - 1)).last : nil
        let after = NSMaxRange(run) < line.contentsEnd ? text.substring(with: text.rangeOfComposedCharacterSequence(at: NSMaxRange(run))).first : nil
        func isPunctuation(_ character: Character) -> Bool {
            character.isPunctuation || character.isSymbol
        }
        let spaceBefore = before?.isWhitespace ?? true
        let spaceAfter = after?.isWhitespace ?? true
        let punctuationBefore = before.map(isPunctuation) ?? false
        let punctuationAfter = after.map(isPunctuation) ?? false
        let left = !spaceAfter && (!punctuationAfter || spaceBefore || punctuationBefore)
        let right = !spaceBefore && (!punctuationBefore || spaceAfter || punctuationAfter)
        guard text.character(at: run.location) == underscore else { return (left, right) }
        return (left && (!right || punctuationBefore), right && (!left || punctuationAfter))
    }

    private static func runLength(at index: Int, in text: NSString, end: Int) -> Int {
        let unit = text.character(at: index)
        var length = 1
        while index + length < end, text.character(at: index + length) == unit { length += 1 }
        return length
    }

    /// Where the next run of exactly `length` backticks starts from `start`: what closes a code span.
    private static func closingBackticks(_ length: Int, from start: Int, in text: NSString, end: Int) -> Int? {
        var index = start
        while index < end {
            guard text.character(at: index) == backtick else {
                index += 1
                continue
            }
            let run = runLength(at: index, in: text, end: end)
            if run == length { return index }
            index += run
        }
        return nil
    }

    private static func isASCIIPunctuation(_ unit: unichar) -> Bool {
        (0x21...0x2F).contains(unit) || (0x3A...0x40).contains(unit) || (0x5B...0x60).contains(unit) || (0x7B...0x7E).contains(unit)
    }

    // MARK: Links

    /// An inline link on one line: its text (bracket pairs allowed inside, an image's), a destination
    /// without spaces or in `<…>`, an optional title. Group 1 is the `!` of an image.
    private static let inlineLink = regex(#"(!?)\[((?:[^\[\]\n]|\[[^\[\]\n]*\])*)\]\((<[^<>\n]*>|[^()\s<>]*)(?:[ \t]+(?:"[^"\n]*"|'[^'\n]*'))?\)"#)
    private static let address = regex(#"^(?:https?://|mailto:)[^\s<>]+$"#, options: .caseInsensitive)

    private static func isAddress(_ string: String) -> Bool {
        address.firstMatch(in: string, range: NSRange(location: 0, length: (string as NSString).length)) != nil
    }

    /// `url` as a link's destination: in `<…>` when a parenthesis in it has no partner, which would
    /// end the destination early.
    private static func destination(for url: String) -> String {
        var depth = 0
        for unit in url.utf16 {
            if unit == 0x28 { depth += 1 }
            if unit == 0x29 { depth -= 1 }
            if depth < 0 { break }
        }
        return depth == 0 ? url : "<\(url)>"
    }

    /// In a link, takes it off: its text stays, selected (its destination when it has no text, so a
    /// link just made of an address gives the address back). Otherwise makes one: `[selection]()` with
    /// the caret between the parentheses, `[](address)` with the caret between the brackets for a
    /// selected address, `[]()` for no selection.
    private static func link(in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        let line = line(at: selection.location, in: text)
        guard NSMaxRange(selection) <= line.contentsEnd else { return nil }
        let target = selection.length > 0 ? styled(selection, on: line, in: text) : selection
        guard selection.length == 0 || target.length > 0 else { return nil }
        let code = scan(line, in: text).spans.filter { $0.kind == .code }
        for match in inlineLink.matches(in: text as String, range: line.content) where match.range(at: 1).length == 0 {
            let range = match.range
            let isAround = selection.length == 0 ? range.location < target.location && target.location < NSMaxRange(range)
                : range.location <= target.location && NSMaxRange(target) <= NSMaxRange(range)
            guard isAround, !code.contains(where: { NSLocationInRange(range.location, $0.range) }) else { continue }
            let label = text.substring(with: match.range(at: 2))
            var destination = text.substring(with: match.range(at: 3))
            if destination.hasPrefix("<"), destination.hasSuffix(">") { destination = String(destination.dropFirst().dropLast()) }
            let kept = label.isEmpty ? destination : label
            return AutoPairing.Edit(range: range, replacement: kept, selection: NSRange(location: range.location, length: (kept as NSString).length))
        }
        guard selection.length > 0 else {
            return AutoPairing.Edit(range: selection, replacement: "[]()", selection: NSRange(location: selection.location + 1, length: 0))
        }
        let label = text.substring(with: target)
        if isAddress(label) {
            return AutoPairing.Edit(range: target, replacement: "[](\(destination(for: label)))", selection: NSRange(location: target.location + 1, length: 0))
        }
        return AutoPairing.Edit(range: target, replacement: "[\(label)]()", selection: NSRange(location: NSMaxRange(target) + 3, length: 0))
    }

    // MARK: Headings

    /// An ATX heading's start: up to three spaces, one to six hashes, then spaces or the line's end.
    private static let heading = regex(#"^( {0,3})(#{1,6})(?:[ \t]+|$)"#)

    /// One `#` more (a line without any becomes `# line`, six are the most) or one fewer (`# line`
    /// becomes the line) on every line. A line indented as code is left alone.
    private static func headingLevel(by step: Int, in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        let lines = lines(of: selection, in: text)
        var changes = Changes()
        for line in lines where lines.count == 1 || !isBlank(line, in: text) {
            if let match = match(heading, line, in: text) {
                let hashes = match.range(at: 2)
                let level = hashes.length + step
                if level == 0 {
                    // The hash and the spaces after it.
                    changes.delete(NSRange(location: hashes.location, length: NSMaxRange(match.range) - hashes.location))
                } else if level <= 6 {
                    changes.replace(hashes, with: String(repeating: "#", count: level))
                }
            } else if step > 0 {
                var start = line.start
                while start < line.contentsEnd, text.character(at: start) == space { start += 1 }
                guard start - line.start <= 3, start == line.contentsEnd || text.character(at: start) != tab else { continue }
                changes.insert("# ", at: start)
            }
        }
        return changes.edit(in: text, selection: selection)
    }

    // MARK: Lists

    private enum ListStyle {
        case bullet, numbered, task
    }

    /// A line as a list reads it: where its text starts after quote markers and indentation (the
    /// `level` its numbers count at), and its marker when it is an item: the bullet or number, the
    /// spaces after it, and a task's box with its spaces.
    private struct ListLine {
        let insertion: Int
        let level: String
        var marker: NSRange?
        var bullet: String?
        var number: Int?
        var delimiter: String?
        var box: NSRange?

        var style: ListStyle? {
            guard marker != nil else { return nil }
            return box != nil ? .task : (bullet != nil ? .bullet : .numbered)
        }
    }

    private static let linePrefix = regex(#"^((?:[ \t]{0,3}>[ \t]?)*)([ \t]*)"#)

    private static func listLine(_ line: Line, in text: NSString) -> ListLine {
        func group(_ match: NSTextCheckingResult, _ index: Int) -> String? {
            match.range(at: index).location == NSNotFound ? nil : text.substring(with: match.range(at: index))
        }
        guard let match = match(ListContinuation.item, line, in: text) else {
            let prefix = self.match(linePrefix, line, in: text)?.range ?? NSRange(location: line.start, length: 0)
            return ListLine(insertion: NSMaxRange(prefix), level: text.substring(with: prefix))
        }
        let start = NSMaxRange(match.range(at: 2))
        let box = match.range(at: 7)
        return ListLine(insertion: start, level: (group(match, 1) ?? "") + (group(match, 2) ?? ""),
                        marker: NSRange(location: start, length: NSMaxRange(match.range) - start), bullet: group(match, 3),
                        number: group(match, 4).flatMap { Int($0) }, delimiter: group(match, 5),
                        box: box.location == NSNotFound ? nil : NSRange(location: box.location, length: 3))
    }

    /// Lines that all have `style` become plain; otherwise every line takes it, in place of its own:
    /// `- ` (a line's own bullet kept), `1. ` counting up per level, on from a numbered item right
    /// before the selection, or `- [ ] ` (a line that is a task already keeps its box as it is).
    private static func list(_ style: ListStyle, in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        let touched = lines(of: selection, in: text)
        let lines = touched.filter { touched.count == 1 || !isBlank($0, in: text) }
        let items = lines.map { listLine($0, in: text) }
        var changes = Changes()
        if !items.isEmpty, items.allSatisfy({ $0.style == style }) {
            for item in items {
                if let marker = item.marker { changes.delete(marker) }
            }
            return changes.edit(in: text, selection: selection)
        }
        var counters: [String: Int] = [:]
        if style == .numbered, let first = lines.first, let level = items.first?.level, first.start > 0 {
            let before = listLine(line(at: first.start - 1, in: text), in: text)
            if let number = before.number, before.level == level { counters[level] = number }
        }
        for item in items {
            let marker: String
            switch style {
            case .bullet:
                marker = (item.bullet ?? "-") + " "
            case .task:
                guard item.style != .task else { continue }
                marker = (item.bullet ?? "-") + " [ ] "
            case .numbered:
                counters = counters.filter { $0.key.count <= item.level.count }
                let number = (counters[item.level] ?? 0) + 1
                counters[item.level] = number
                marker = "\(number)\(item.delimiter ?? ".") "
            }
            if let existing = item.marker {
                if text.substring(with: existing) != marker { changes.replace(existing, with: marker) }
            } else {
                changes.insert(marker, at: item.insertion)
            }
        }
        return changes.edit(in: text, selection: selection)
    }

    /// Checks the task lines' boxes, or unchecks them when all are checked.
    private static func taskDone(in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        let boxes = lines(of: selection, in: text).compactMap { listLine($0, in: text).box }
        func isChecked(_ box: NSRange) -> Bool {
            text.character(at: box.location + 1) != space
        }
        let checks = !boxes.allSatisfy(isChecked)
        var changes = Changes()
        for box in boxes where isChecked(box) != checks {
            changes.replace(NSRange(location: box.location + 1, length: 1), with: checks ? "x" : " ")
        }
        return changes.edit(in: text, selection: selection)
    }

    // MARK: Indentation

    private static let quotePrefix = regex(#"^(?:[ \t]{0,3}>[ \t]?)*"#)

    /// Where a line's indentation starts: after its quote markers.
    private static func indentationStart(of line: Line, in text: NSString) -> Int {
        match(quotePrefix, line, in: text).map { NSMaxRange($0.range) } ?? line.start
    }

    private static func indent(in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        let lines = lines(of: selection, in: text)
        var changes = Changes()
        for line in lines where lines.count == 1 || !isBlank(line, in: text) {
            changes.insert("    ", at: indentationStart(of: line, in: text))
        }
        return changes.edit(in: text, selection: selection)
    }

    /// Takes up to four spaces off each line's indentation, or what there is up to a tab and the tab.
    private static func outdent(in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        var changes = Changes()
        for line in lines(of: selection, in: text) {
            let start = indentationStart(of: line, in: text)
            var length = 0
            while length < 4, start + length < line.contentsEnd {
                let unit = text.character(at: start + length)
                guard unit == space || unit == tab else { break }
                length += 1
                if unit == tab { break }
            }
            changes.delete(NSRange(location: start, length: length))
        }
        return changes.edit(in: text, selection: selection)
    }

    // MARK: Moving lines

    /// Swaps the selected lines with the line above or below; the selection goes with them. The text's
    /// last line has no line break: the lines swap and the break stays between them. nil at the text's
    /// first or last line, and for the empty line after the text's last line break.
    private static func moveLines(up: Bool, in text: NSString, selection: NSRange) -> AutoPairing.Edit? {
        let lines = lines(of: selection, in: text)
        guard let first = lines.first, let last = lines.last, first.start < text.length else { return nil }
        func lineBreak(_ line: Line) -> String {
            text.substring(with: NSRange(location: line.contentsEnd, length: line.end - line.contentsEnd))
        }
        let block = text.substring(with: NSRange(location: first.start, length: last.contentsEnd - first.start))
        let blockBreak = lineBreak(last)
        let range: NSRange
        let replacement: String
        let location: Int
        if up {
            guard first.start > 0 else { return nil }
            let other = line(at: first.start - 1, in: text)
            range = NSRange(location: other.start, length: last.end - other.start)
            replacement = block + (blockBreak.isEmpty ? lineBreak(other) : blockBreak) + text.substring(with: other.content) + (blockBreak.isEmpty ? "" : lineBreak(other))
            location = selection.location - (first.start - other.start)
        } else {
            guard last.end < text.length else { return nil }
            let other = line(at: last.end, in: text)
            let otherBreak = lineBreak(other)
            let lead = text.substring(with: other.content) + (otherBreak.isEmpty ? blockBreak : otherBreak)
            range = NSRange(location: first.start, length: other.end - first.start)
            replacement = lead + block + (otherBreak.isEmpty ? "" : blockBreak)
            location = selection.location + (lead as NSString).length
        }
        // A selection that reached into the lines' last line break ends with the text when that break is gone.
        let limit = range.location + (replacement as NSString).length
        let start = min(location, limit)
        return AutoPairing.Edit(range: range, replacement: replacement, selection: NSRange(location: start, length: min(location + selection.length, limit) - start))
    }
}
