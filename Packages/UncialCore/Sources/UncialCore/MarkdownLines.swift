import Foundation
import cmark_gfm
import cmark_gfm_extensions

/// What cmark makes of every line of a Markdown body, for an editor that lays the text out as the
/// page does: the block a line belongs to, the quotes and lists around it, the item it starts,
/// whether the page joins it to the next line, and which of the page's margins meet under its block.
/// Lines are the 0-based lines of the text given (`MarkdownBlocks.lines(of:)`); front matter, which
/// the page takes off first, is the caller's to leave out.
public struct MarkdownLines: Sendable, Equatable {
    public enum Leaf: Sendable, Equatable {
        /// Nothing, or only the markers of the quotes around it.
        case blank
        /// A line of a paragraph, also of a list item's text.
        case paragraph
        /// An ATX heading, or a text line of a setext heading.
        case heading(level: Int)
        case setextUnderline
        case fenceOpening
        case fencedCode
        case fenceClosing
        case indentedCode
        case html
        case rule
        case tableHeader
        case tableDelimiter
        case tableRow
        /// A line no block covers, which the page does not show: a link reference definition, a
        /// footnote definition nothing refers to.
        case other
    }

    /// What holds a line, outermost first.
    public enum Container: Sendable, Equatable {
        case quote
        /// One level of a list: the line is in one of its items.
        case list
    }

    /// The page's margins that meet between a block and the one after it. Margins that touch collapse:
    /// the room between the two blocks is the largest of them.
    public struct Margins: Sendable, Equatable {
        /// The base sheet's 16 px under a paragraph, list, quote, code block or table and under a heading.
        public var block = false
        /// The margin above a heading of this level (24 px; the theme may give an h2 more).
        public var headingLevel: Int?
        /// The 24 px around a thematic break.
        public var rule = false
        /// The quarter em between two items of a list.
        public var item = false
        /// The 32 px above the footnotes, where a footnote definition follows other text.
        public var footnotes = false

        public init(block: Bool = false, headingLevel: Int? = nil, rule: Bool = false, item: Bool = false, footnotes: Bool = false) {
            self.block = block
            self.headingLevel = headingLevel
            self.rule = rule
            self.item = item
            self.footnotes = footnotes
        }

        /// The room in CSS pixels at the theme's sizes.
        public func height(_ typography: PageTypography) -> Double {
            var height = 0.0
            if block { height = max(height, PageTypography.blockMargin) }
            if let headingLevel { height = max(height, headingLevel == 2 ? typography.secondHeadingMarginTop : PageTypography.headingMarginTop) }
            if rule { height = max(height, PageTypography.ruleMargin) }
            if item { height = max(height, PageTypography.listItemGap * typography.bodySize) }
            if footnotes { height = max(height, PageTypography.footnotesMarginTop) }
            return height
        }

        fileprivate mutating func join(_ other: Margins) {
            block = block || other.block
            if let level = other.headingLevel {
                // Both are headings' top margins only when a heading follows; one level is ever there.
                headingLevel = level
            }
            rule = rule || other.rule
            item = item || other.item
            footnotes = footnotes || other.footnotes
        }
    }

    /// A list item, on the line that holds its marker.
    public struct Item: Sendable, Equatable {
        /// The number the page shows, counted from the list's start; nil for a bullet.
        public let ordinal: Int?
        /// nil for a plain item, else whether its task is done.
        public let isChecked: Bool?

        public init(ordinal: Int?, isChecked: Bool?) {
            self.ordinal = ordinal
            self.isChecked = isChecked
        }
    }

    public struct Line: Sendable, Equatable {
        public var leaf: Leaf = .blank
        /// The number of the line's block, the same for every line of a paragraph, a code block or a
        /// table; -1 for a line in none.
        public var block = -1
        public var containers: [Container] = []
        /// The item whose marker is on this line.
        public var item: Item?
        /// The line's break is a soft one inside its paragraph: the page sets the two lines as one text.
        public var joinsNext = false
        /// On a block's last line, the margins between it and the next block; nil elsewhere and under
        /// the last block.
        public var marginsAfter: Margins?
        /// The line is in a footnote definition the page shows (one a reference names) and that is
        /// written where the page shows it, at the text's end: the page sets those apart, as a
        /// numbered list under a rule. A definition with other text after it is `other`, like one
        /// nothing refers to: where it is written the page has nothing.
        public var inFootnote = false
        /// The definition starts on this line, with its `[^label]:`.
        public var startsFootnote = false
        /// The last line of a definition that ends with a paragraph: the page puts the link back to
        /// the reference after it.
        public var endsFootnote = false

        public init() {}

        public var quoteDepth: Int { containers.reduce(0) { $1 == .quote ? $0 + 1 : $0 } }
        public var listDepth: Int { containers.reduce(0) { $1 == .list ? $0 + 1 : $0 } }
    }

    public let lines: [Line]
    /// The margins above the text's first block. On a page that starts with that block they are
    /// nothing (`.markdown-body > :first-child { margin-top: 0 }`); they count where the page puts
    /// something before it: the front matter's block.
    public let marginsBefore: Margins

    public subscript(line: Int) -> Line {
        lines.indices.contains(line) ? lines[line] : Line()
    }

    // MARK: Reading the tree

    private enum FrameKind: Equatable {
        case quote
        case list(tight: Bool, nested: Bool)
        case item(hasPrevious: Bool)
        /// A footnote definition: its paragraphs are laid out where they stand.
        case footnote
        /// A container without lines of its own, kept to balance its exit.
        case placeholder
    }

    private struct Frame: Equatable {
        let id: Int
        let kind: FrameKind
    }

    private enum BlockKind: Equatable {
        case paragraph(tight: Bool, inItem: Bool)
        case heading(level: Int)
        case code
        case html(element: String)
        case rule
        case table
    }

    private struct Block {
        let first: Int
        let last: Int
        let kind: BlockKind
        let frames: [Frame]
    }

    public init(_ markdown: String) {
        let source = MarkdownBlocks.lines(of: markdown)
        var lines = [Line](repeating: Line(), count: source.count)
        var blocks: [Block] = []
        var frames: [Frame] = []
        var nextID = 0
        func containers(of frames: [Frame]) -> [Container] {
            frames.compactMap { frame in
                switch frame.kind {
                case .quote: .quote
                case .list: .list
                case .item, .footnote, .placeholder: nil
                }
            }
        }
        func add(_ kind: BlockKind, _ first: Int, _ last: Int, leaf: (Int) -> Leaf) {
            guard first < lines.count else { return }
            let last = min(last, lines.count - 1)
            for line in first...last {
                lines[line].leaf = leaf(line)
                lines[line].block = blocks.count
                lines[line].containers = containers(of: frames)
                lines[line].inFootnote = frames.contains { $0.kind == .footnote }
            }
            blocks.append(Block(first: first, last: last, kind: kind, frames: frames))
        }
        GFMRenderer.withDocument(markdown, sourcePositions: true) { document, _ in
            guard let iterator = cmark_iter_new(document) else { return }
            defer { cmark_iter_free(iterator) }
            // Inline nodes are not walked: every block is read from its own node.
            while true {
                let event = cmark_iter_next(iterator)
                guard event != CMARK_EVENT_DONE else { return }
                guard let node = cmark_iter_get_node(iterator) else { continue }
                let type = cmark_node_get_type(node)
                let isContainer = type == CMARK_NODE_BLOCK_QUOTE || type == CMARK_NODE_LIST || type == CMARK_NODE_ITEM || type == CMARK_NODE_FOOTNOTE_DEFINITION
                if event == CMARK_EVENT_EXIT {
                    if isContainer, let frame = frames.popLast(), frame.kind == .footnote,
                       let last = blocks.last, last.frames.contains(frame), case .paragraph = last.kind {
                        lines[last.last].endsFootnote = true
                    }
                    continue
                }
                guard event == CMARK_EVENT_ENTER else { continue }
                let first = Int(cmark_node_get_start_line(node)) - 1
                var last = Int(cmark_node_get_end_line(node)) - 1
                guard type.rawValue & UInt32(CMARK_NODE_TYPE_MASK) == UInt32(CMARK_NODE_TYPE_BLOCK), type != CMARK_NODE_DOCUMENT else { continue }
                guard first >= 0, last >= first, first < lines.count else {
                    // A node without lines still has to balance its exit.
                    if isContainer { frames.append(Frame(id: nextID, kind: .placeholder)); nextID += 1 }
                    continue
                }
                last = min(last, lines.count - 1)
                switch type {
                case CMARK_NODE_BLOCK_QUOTE:
                    frames.append(Frame(id: nextID, kind: .quote))
                case CMARK_NODE_LIST:
                    let nested = frames.contains { if case .list = $0.kind { true } else { false } }
                    frames.append(Frame(id: nextID, kind: .list(tight: cmark_node_get_list_tight(node) != 0, nested: nested)))
                case CMARK_NODE_ITEM:
                    let list = cmark_node_parent(node)
                    let isOrdered = list.map { cmark_node_get_list_type($0) == CMARK_ORDERED_LIST } ?? false
                    var index = 0
                    var sibling = cmark_node_previous(node)
                    while sibling != nil {
                        index += 1
                        sibling = cmark_node_previous(sibling)
                    }
                    let isTask = String(cString: cmark_node_get_type_string(node)) == "tasklist"
                    frames.append(Frame(id: nextID, kind: .item(hasPrevious: index > 0)))
                    lines[first].item = Item(ordinal: isOrdered ? Int(list.map { cmark_node_get_list_start($0) } ?? 1) + index : nil,
                                             isChecked: isTask ? cmark_gfm_extensions_get_tasklist_item_checked(node) : nil)
                    lines[first].containers = containers(of: frames)
                    if cmark_node_first_child(node) == nil {
                        // An empty item is still a line of the list.
                        add(.paragraph(tight: true, inItem: true), first, first) { _ in .paragraph }
                    }
                case CMARK_NODE_FOOTNOTE_DEFINITION:
                    frames.append(Frame(id: nextID, kind: .footnote))
                    lines[first].startsFootnote = true
                case CMARK_NODE_PARAGRAPH:
                    var tight = false, inItem = false
                    if let frame = frames.last, case .item = frame.kind {
                        inItem = true
                        if frames.count >= 2, case .list(let isTight, _) = frames[frames.count - 2].kind { tight = isTight }
                    }
                    add(.paragraph(tight: tight, inItem: inItem), first, last) { _ in .paragraph }
                    for line in first..<last where !Self.endsWithHardBreak(source[line]) {
                        lines[line].joinsNext = true
                    }
                case CMARK_NODE_HEADING:
                    let level = Int(cmark_node_get_heading_level(node))
                    // cmark ends a setext heading on the line after its underline when one follows.
                    if last > first, let underline = ((first + 1)...last).first(where: { Self.isSetextUnderline(source[$0]) }) {
                        add(.heading(level: level), first, underline) { $0 == underline ? .setextUnderline : .heading(level: level) }
                        for line in first..<(underline - 1) where !Self.endsWithHardBreak(source[line]) {
                            lines[line].joinsNext = true
                        }
                    } else {
                        add(.heading(level: level), first, first) { _ in .heading(level: level) }
                    }
                case CMARK_NODE_THEMATIC_BREAK:
                    add(.rule, first, first) { _ in .rule }
                case CMARK_NODE_HTML_BLOCK:
                    // cmark's range stops a line short for a block its end condition closed; the literal has every line.
                    let literal = cmark_node_get_literal(node).map { String(cString: $0) } ?? ""
                    let end = max(last, first + MarkdownBlocks.lineCount(of: literal) - 1)
                    add(.html(element: Self.firstElement(of: literal)), first, end) { _ in .html }
                case CMARK_NODE_CODE_BLOCK:
                    var length: Int32 = 0, offset: Int32 = 0
                    var character: CChar = 0
                    if cmark_node_get_fenced(node, &length, &offset, &character) != 0 {
                        let literal = cmark_node_get_literal(node).map { String(cString: $0) } ?? ""
                        // cmark keeps no "closed" flag: a closed block's content is one line short of its span.
                        let isClosed = last > first && last - first - 1 == MarkdownBlocks.lineCount(of: literal)
                        add(.code, first, last) { $0 == first ? .fenceOpening : ($0 == last && isClosed ? .fenceClosing : .fencedCode) }
                    } else {
                        // cmark's range takes in the blank lines after the code.
                        var end = last
                        while end > first, source[end].allSatisfy(\.isWhitespace) { end -= 1 }
                        add(.code, first, end) { _ in .indentedCode }
                    }
                default:
                    if String(cString: cmark_node_get_type_string(node)) == "table" {
                        add(.table, first, last) { $0 == first ? .tableHeader : ($0 == first + 1 ? .tableDelimiter : .tableRow) }
                    } else {
                        continue
                    }
                }
                if isContainer {
                    nextID += 1
                    // The lines of a container that no block covers (a quote's `>` alone) are still in it.
                    for line in first...last where lines[line].block < 0 {
                        lines[line].containers = containers(of: frames)
                    }
                }
            }
        }
        // In the text's order: cmark moves the footnote definitions to the document's end. Those
        // written there are blocks where they stand; one with other text after it is where the page
        // has nothing, and its lines are no block's.
        var all = blocks.sorted { $0.first < $1.first }
        func isFootnote(_ block: Block) -> Bool {
            block.frames.contains { $0.kind == .footnote }
        }
        if let lastText = all.last(where: { !isFootnote($0) })?.first {
            for block in all where isFootnote(block) && block.first < lastText {
                for line in block.first...block.last { lines[line] = Line() }
            }
            all.removeAll { isFootnote($0) && $0.first < lastText }
        }
        // Lines no block took: blank ones (the quotes' markers aside), or text the page does not show
        // where it is written (link reference definitions, footnote definitions nothing refers to or
        // that the page moves). They stand in the margin between the blocks around them like blank lines.
        for index in lines.indices where lines[index].block < 0 {
            let text = source[index].drop { $0 == " " || $0 == "\t" || $0 == ">" }
            lines[index].leaf = text.allSatisfy(\.isWhitespace) ? .blank : .other
        }
        for (block, next) in zip(all, all.dropFirst()) {
            lines[block.last].marginsAfter = Self.margins(between: block, and: next)
        }
        self.lines = lines
        marginsBefore = all.first.map(Self.marginsAbove) ?? Margins()
    }

    // MARK: Margins

    /// The margins that meet between two blocks that follow each other. Every container between them
    /// ends with the first or starts with the second, and none has padding or a border above or below,
    /// so its margin touches theirs (CSS margin collapsing).
    private static func margins(between above: Block, and below: Block) -> Margins {
        var common = 0
        while common < above.frames.count, common < below.frames.count, above.frames[common] == below.frames[common] { common += 1 }
        var margins = Margins()
        // `blockquote > :first-child { margin-top: 0 }` and `> :last-child { margin-bottom: 0 }`: for a
        // child of a quote that ends with the first block or starts with the second. The quote both
        // blocks are in has other children.
        func isEdgeOfQuote(_ frames: [Frame], parent: Int) -> Bool {
            parent >= common && parent < frames.count && frames[parent].kind == .quote
        }
        // Bottom margins: the block's, then those of every container that ends with it.
        if !isEdgeOfQuote(above.frames, parent: above.frames.count - 1) { margins.join(bottomMargin(of: above.kind)) }
        for index in stride(from: above.frames.count - 1, through: common, by: -1) where !isEdgeOfQuote(above.frames, parent: index - 1) {
            margins.join(bottomMargin(of: above.frames[index].kind))
        }
        // Top margins: the block's, then those of every container that starts with it.
        if !isEdgeOfQuote(below.frames, parent: below.frames.count - 1) { margins.join(topMargin(of: below.kind)) }
        for index in stride(from: below.frames.count - 1, through: common, by: -1) where !isEdgeOfQuote(below.frames, parent: index - 1) {
            margins.join(topMargin(of: below.frames[index].kind))
        }
        // `section.footnotes { margin-top: 32px }`: where the footnotes begin. The page has them in
        // one place, at its end; here every run of definitions is set apart like that.
        if below.frames.contains(where: { $0.kind == .footnote }), !above.frames.contains(where: { $0.kind == .footnote }) {
            margins.footnotes = true
        }
        return margins
    }

    /// The margins above a block that nothing of the text stands before: its own and those of every
    /// container that starts with it.
    private static func marginsAbove(_ block: Block) -> Margins {
        var margins = Margins()
        func isEdgeOfQuote(parent: Int) -> Bool {
            parent >= 0 && parent < block.frames.count && block.frames[parent].kind == .quote
        }
        if !isEdgeOfQuote(parent: block.frames.count - 1) { margins.join(topMargin(of: block.kind)) }
        for index in stride(from: block.frames.count - 1, through: 0, by: -1) where !isEdgeOfQuote(parent: index - 1) {
            margins.join(topMargin(of: block.frames[index].kind))
        }
        if block.frames.contains(where: { $0.kind == .footnote }) { margins.footnotes = true }
        return margins
    }

    private static func bottomMargin(of kind: BlockKind) -> Margins {
        switch kind {
        case .paragraph(let tight, _): Margins(block: !tight)
        case .heading, .code, .table: Margins(block: true)
        case .html(let element): htmlMargins(of: element).bottom
        case .rule: Margins(rule: true)
        }
    }

    private static func topMargin(of kind: BlockKind) -> Margins {
        switch kind {
        // `li > p { margin-top: 16px }`: a loose item's paragraphs.
        case .paragraph(let tight, let inItem): Margins(block: inItem && !tight)
        case .heading(let level): Margins(headingLevel: level)
        case .code, .table: Margins()
        case .html(let element): htmlMargins(of: element).top
        case .rule: Margins(rule: true)
        }
    }

    private static func bottomMargin(of kind: FrameKind) -> Margins {
        switch kind {
        case .quote: Margins(block: true)
        // `ul ul, ul ol, ol ol, ol ul { margin-top: 0; margin-bottom: 0 }`.
        case .list(_, let nested): Margins(block: !nested)
        case .item, .footnote, .placeholder: Margins()
        }
    }

    private static func topMargin(of kind: FrameKind) -> Margins {
        switch kind {
        // `li + li { margin-top: .25em }`.
        case .item(let hasPrevious): Margins(item: hasPrevious)
        case .quote, .list, .footnote, .placeholder: Margins()
        }
    }

    /// The base sheet's margins of the element a block of raw HTML starts with; an element it does not
    /// style (`div`, `center`, an inline one) has none.
    private static func htmlMargins(of element: String) -> (top: Margins, bottom: Margins) {
        switch element {
        case "p", "blockquote", "ul", "ol", "dl", "table", "pre", "details": (Margins(), Margins(block: true))
        case "h1", "h2", "h3", "h4", "h5", "h6": (Margins(headingLevel: Int(element.dropFirst()) ?? 1), Margins(block: true))
        case "hr": (Margins(rule: true), Margins(rule: true))
        default: (Margins(), Margins())
        }
    }

    /// The name of the element raw HTML opens with, lowercase; empty for a comment or a closing tag.
    static func firstElement(of html: String) -> String {
        let text = html.drop { $0 == " " || $0 == "\t" }
        guard text.first == "<" else { return "" }
        let name = text.dropFirst().prefix { $0.isLetter || $0.isNumber }
        return name.lowercased()
    }

    /// Two spaces or more, or a backslash, before the line's break: CommonMark's hard line break.
    private static func endsWithHardBreak(_ line: String) -> Bool {
        line.hasSuffix("  ") || line.hasSuffix("\\")
    }

    private static func isSetextUnderline(_ line: String) -> Bool {
        let content = line.trimmingCharacters(in: CharacterSet(charactersIn: " \t>"))
        return !content.isEmpty && (content.allSatisfy { $0 == "=" } || content.allSatisfy { $0 == "-" })
    }
}
