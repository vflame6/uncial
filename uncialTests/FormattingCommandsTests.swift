import Foundation
import Testing
@testable import Uncial

@Suite struct FormattingCommandsTests {
    private typealias Command = FormattingCommands.Command

    /// A text and its selection from one string: "|" stands at the caret, "«…»" around the selection.
    private func parse(_ marked: String) -> (text: NSString, selection: NSRange) {
        let source = marked as NSString
        let open = source.range(of: "«")
        guard open.location != NSNotFound else {
            let caret = source.range(of: "|")
            return (source.replacingCharacters(in: caret, with: "") as NSString, NSRange(location: caret.location, length: 0))
        }
        let close = source.range(of: "»")
        let text = (source.replacingCharacters(in: close, with: "") as NSString).replacingCharacters(in: open, with: "") as NSString
        return (text, NSRange(location: open.location, length: close.location - open.location - 1))
    }

    private func mark(_ text: NSString, _ selection: NSRange) -> String {
        selection.length == 0 ? text.replacingCharacters(in: selection, with: "|")
            : text.replacingCharacters(in: selection, with: "«\(text.substring(with: selection))»")
    }

    /// What `command` makes of `marked`, in the same notation; nil when it has nothing to do.
    private func run(_ command: FormattingCommands.Command, _ marked: String) -> String? {
        let (text, selection) = parse(marked)
        guard let edit = FormattingCommands.edit(command, in: text, selection: selection) else { return nil }
        return mark(text.replacingCharacters(in: edit.range, with: edit.replacement) as NSString, edit.selection)
    }

    /// What pasting `url` over the selection of `marked` makes; nil for an ordinary paste.
    private func paste(_ url: String, over marked: String) -> String? {
        let (text, selection) = parse(marked)
        guard let edit = FormattingCommands.linkPaste(url, in: text, selection: selection) else { return nil }
        return mark(text.replacingCharacters(in: edit.range, with: edit.replacement) as NSString, edit.selection)
    }

    private static let inlineStyles: [(FormattingCommands.Command, String)] = [(.bold, "**"), (.italic, "*"), (.strikethrough, "~~"), (.inlineCode, "`")]

    // MARK: Inline styles

    @Test(arguments: inlineStyles)
    func wrapsASelectionAndUnwrapsIt(command: FormattingCommands.Command, marker: String) {
        #expect(run(command, "a «word» b") == "a \(marker)«word»\(marker) b")
        #expect(run(command, "a \(marker)«word»\(marker) b") == "a «word» b")
        // The markers selected with the text.
        #expect(run(command, "a «\(marker)word\(marker)» b") == "a «word» b")
        // Emphasis needs text right inside its markers: the spaces at the selection's ends stay outside.
        #expect(run(command, "a« word »b") == "a« \(marker)word\(marker) »b")
        #expect(run(command, "a« \(marker)word\(marker) »b") == "a« word »b")
        #expect(run(command, "a« »b") == nil)
    }

    @Test(arguments: inlineStyles)
    func aCaretInAWordTogglesTheWord(command: FormattingCommands.Command, marker: String) {
        #expect(run(command, "say he|llo now") == "say \(marker)he|llo\(marker) now")
        #expect(run(command, "say \(marker)he|llo\(marker) now") == "say he|llo now")
        // In a longer span the word is no span of its own: the span it is in goes.
        #expect(run(command, "a \(marker)two wo|rds\(marker) b") == "a two wo|rds b")
        #expect(run(command, "a \(marker)two |words\(marker) b") == "a two |words b")
    }

    /// The word processor's way: the command, the text, the command again. The second one steps over
    /// the closing marker instead of taking the style off what was just typed.
    @Test(arguments: inlineStyles)
    func withNothingSelectedItOpensAPairAndStepsOutOfIt(command: FormattingCommands.Command, marker: String) {
        #expect(run(command, "a |") == "a \(marker)|\(marker)")
        #expect(run(command, "a \(marker)|\(marker)") == "a |")
        // At a word's edge the caret is not in the word.
        #expect(run(command, "word|") == "word\(marker)|\(marker)")
        #expect(run(command, "a \(marker)bold|\(marker)") == "a \(marker)bold\(marker)|")
        #expect(run(command, "a \(marker)bold\(marker)|") == "a \(marker)bold|\(marker)")
        #expect(run(command, "a |\(marker)bold\(marker)") == "a \(marker)|bold\(marker)")
        #expect(run(command, "a \(marker)|bold\(marker)") == "a |\(marker)bold\(marker)")
    }

    @Test func boldAndItalicShareTheirStars() {
        #expect(run(.bold, "*«x»*") == "***«x»***")
        #expect(run(.bold, "***«x»***") == "*«x»*")
        #expect(run(.italic, "***«x»***") == "**«x»**")
        #expect(run(.italic, "**«x»**") == "***«x»***")
        #expect(run(.bold, "*|*") == "***|***")
        #expect(run(.bold, "***|***") == "*|*")
        #expect(run(.italic, "***|***") == "**|**")
        #expect(run(.italic, "**|**") == "***|***")
    }

    /// In a run of three stars every place is a state: the stars still ahead are the styles still on.
    @Test func steppingThroughThreeStarsTakesOneStyleAtATime() {
        #expect(run(.italic, "***both|***") == "***both*|**")
        #expect(run(.bold, "***both|***") == "***both**|*")
        #expect(run(.bold, "***both*|**") == "***both***|")
        #expect(run(.italic, "***both*|**") == "***both|***")
        #expect(run(.bold, "***both***|") == "***both*|**")
        #expect(run(.italic, "***both***|") == "***both**|*")
        // Two stars close bold alone: italic starts a pair of its own, inside or after.
        #expect(run(.italic, "**bold|**") == "**bold*|***")
        #expect(run(.italic, "**bold**|") == "**bold***|*")
    }

    @Test func underscoreEmphasisTogglesOffToo() {
        #expect(run(.italic, "an _«old»_ way") == "an «old» way")
        #expect(run(.bold, "an __ol|d__ way") == "an ol|d way")
        #expect(run(.italic, "an _old|_ way") == "an _old_| way")
        // Inside a word an underscore is no emphasis.
        #expect(run(.italic, "snake_«case»_name") == "snake_*«case»*_name")
    }

    @Test func worksThroughOtherMarkers() {
        #expect(run(.bold, "**a *b* «c»**") == "a *b* «c»")
        #expect(run(.italic, "**a *«b»* c**") == "**a «b» c**")
        #expect(run(.bold, "**a *«b»* c**") == "a *«b»* c")
        #expect(run(.bold, "~~«x»~~") == "~~**«x»**~~")
        #expect(run(.strikethrough, "**«x»**") == "**~~«x»~~**")
        // An escaped star is text.
        #expect(run(.italic, "\\*«x»\\*") == "\\**«x»*\\*")
    }

    /// What the command put around a selection comes off again even where CommonMark reads no emphasis:
    /// a closing `**` between punctuation and a letter closes nothing.
    @Test func markersThatMakeNoSpanStillComeOff() {
        #expect(run(.bold, "a «word.»b") == "a **«word.»**b")
        #expect(run(.bold, "a **«word.»**b") == "a «word.»b")
        #expect(run(.bold, "a «**word.**»b") == "a «word.»b")
        #expect(run(.italic, "a ***«word.»***b") == "a **«word.»**b")
        #expect(run(.strikethrough, "a ~~«word.»~~b") == "a «word.»b")
        // An escaped star is text, not a marker to take off.
        #expect(run(.italic, "\\*«x»*") == "\\**«x»**")
        // Never the markers of the spans next to it.
        #expect(run(.bold, "**a**«b»**c**") == "**a****«b»****c**")
    }

    @Test func codeTakesItsTextLiterally() {
        #expect(run(.inlineCode, "call «__init__» first") == "call `«__init__»` first")
        #expect(run(.inlineCode, "call `«__init__»` first") == "call «__init__» first")
        // Text with a backtick needs a longer run, and room where it starts or ends with one.
        #expect(run(.inlineCode, "«a`b»") == "``«a`b»``")
        #expect(run(.inlineCode, "``«a`b»``") == "«a`b»")
        #expect(run(.inlineCode, "«`a»") == "`` «`a» ``")
        #expect(run(.inlineCode, "`` «`a» ``") == "«`a»")
        // Inside a code span the span is what a command acts on: its text is no Markdown.
        #expect(run(.inlineCode, "`git st|atus`") == "git st|atus")
        #expect(run(.bold, "`git st|atus`") == "**`git st|atus`**")
        #expect(run(.bold, "**`git st|atus`**") == "`git st|atus`")
        #expect(run(.italic, "`«*args»`") == "*`«*args»`*")
    }

    @Test func aSelectionOverSeveralLinesTogglesEachLine() {
        #expect(run(.bold, "«one\n\ntwo»") == "**«one**\n\n**two»**")
        #expect(run(.bold, "**«one**\n\n**two»**") == "«one\n\ntwo»")
        // Taken off only when every line has it.
        #expect(run(.bold, "«**one**\ntwo»") == "«**one**\n**two»**")
        // What makes a line a list item, a quote or a heading stays outside.
        #expect(run(.italic, "«- one\n> two\n## three\n1. [ ] four»") == "«- *one*\n> *two*\n## *three*\n1. [ ] *four»*")
        #expect(run(.bold, "«- item»\n") == "«- **item»**\n")
    }

    // MARK: Links

    @Test func linksASelectionAndTakesTheLinkOffAgain() {
        #expect(run(.link, "see «the docs» now") == "see [the docs](|) now")
        #expect(run(.link, "see [the docs](|) now") == "see «the docs» now")
        #expect(run(.link, "a |") == "a [|]()")
        #expect(run(.link, "a [|]()") == "a |")
        // A selected address is the destination.
        #expect(run(.link, "«https://example.com/a»") == "[|](https://example.com/a)")
        #expect(run(.link, "[|](https://example.com/a)") == "«https://example.com/a»")
        // A link with a destination leaves its text.
        #expect(run(.link, "see [the d|ocs](https://example.com) now") == "see «the docs» now")
        #expect(run(.link, "see «[the docs](https://example.com \"Title\")» now") == "see «the docs» now")
        #expect(run(.link, "see [the docs](<a b>|) now") == "see «the docs» now")
        // An image is no link, but can go into one.
        #expect(run(.link, "«![badge](b.svg)»") == "[![badge](b.svg)](|)")
        #expect(run(.link, "«one\ntwo»") == nil)
    }

    @Test func pastingAnAddressOverASelectionLinksIt() {
        #expect(paste("https://example.com", over: "see «the docs» now") == "see [the docs](https://example.com)| now")
        #expect(paste(" https://example.com\n", over: "«docs»") == "[docs](https://example.com)|")
        #expect(paste("mailto:me@example.com", over: "a« mail »b") == "a [mail](mailto:me@example.com)| b")
        #expect(paste("HTTPS://EXAMPLE.COM", over: "«docs»") == "[docs](HTTPS://EXAMPLE.COM)|")
        // A parenthesis without its partner would end the destination early.
        #expect(paste("https://example.com/a)", over: "«x»") == "[x](<https://example.com/a)>)|")
        #expect(paste("https://en.wikipedia.org/wiki/A_(b)", over: "«x»") == "[x](https://en.wikipedia.org/wiki/A_(b))|")
    }

    @Test(arguments: [("just text", "«word»"), ("https://example.com and more", "«word»"), ("ftp://example.com", "«word»"), ("https://", "«word»"),
                      ("https://example.com", "wo|rd"), ("https://example.com", "«https://old.example»"), ("https://example.com", "«one\ntwo»"),
                      ("https://example.com", "a« »b")])
    func otherPastesStayOrdinary(url: String, marked: String) {
        #expect(paste(url, over: marked) == nil)
    }

    // MARK: Headings

    @Test func headingLevelsChangeAHashAtATime() {
        #expect(run(.increaseHeadingLevel, "Ti|tle") == "# Ti|tle")
        #expect(run(.increaseHeadingLevel, "# Ti|tle") == "## Ti|tle")
        #expect(run(.increaseHeadingLevel, "###### Ti|tle") == nil)
        #expect(run(.decreaseHeadingLevel, "## Ti|tle") == "# Ti|tle")
        #expect(run(.decreaseHeadingLevel, "# Ti|tle") == "Ti|tle")
        #expect(run(.decreaseHeadingLevel, "Ti|tle") == nil)
        // A caret before the hashes stays before them; one where the text starts stays with the text.
        #expect(run(.increaseHeadingLevel, "|# Title") == "|## Title")
        #expect(run(.increaseHeadingLevel, "|Title") == "# |Title")
        #expect(run(.increaseHeadingLevel, "   ## Ti|tle") == "   ### Ti|tle")
        #expect(run(.increaseHeadingLevel, "#hash|tag") == "# #hash|tag")
        // An empty line becomes a heading to type.
        #expect(run(.increaseHeadingLevel, "a\n|\nb") == "a\n# |\nb")
        #expect(run(.decreaseHeadingLevel, "a\n# |\nb") == "a\n|\nb")
    }

    @Test func headingLevelsChangeOnEverySelectedLine() {
        #expect(run(.increaseHeadingLevel, "«One\n\n## Two\nThree»") == "# «One\n\n### Two\n# Three»")
        #expect(run(.decreaseHeadingLevel, "# «One\n\n### Two\n# Three»") == "«One\n\n## Two\nThree»")
        // A line indented as code is no heading, and six hashes are the most.
        #expect(run(.increaseHeadingLevel, "«    code\n###### six\ntext»") == "«    code\n###### six\n# text»")
    }

    // MARK: Lists

    @Test func listCommandsSwitchALineBetweenStyles() {
        #expect(run(.bulletList, "it|em") == "- it|em")
        #expect(run(.bulletList, "- it|em") == "it|em")
        #expect(run(.numberedList, "it|em") == "1. it|em")
        #expect(run(.numberedList, "1. it|em") == "it|em")
        #expect(run(.taskList, "it|em") == "- [ ] it|em")
        #expect(run(.taskList, "- [ ] it|em") == "it|em")
        // Another style takes the place of the line's own.
        #expect(run(.taskList, "- it|em") == "- [ ] it|em")
        #expect(run(.taskList, "3) it|em") == "- [ ] it|em")
        #expect(run(.bulletList, "1. it|em") == "- it|em")
        #expect(run(.bulletList, "* [x] it|em") == "* it|em")
        #expect(run(.numberedList, "* [x] it|em") == "1. it|em")
        // An empty line starts a list.
        #expect(run(.bulletList, "|") == "- |")
        #expect(run(.bulletList, "- |") == "|")
    }

    @Test func listCommandsKeepIndentationAndQuotes() {
        #expect(run(.bulletList, "  it|em") == "  - it|em")
        #expect(run(.taskList, "> > it|em") == "> > - [ ] it|em")
        #expect(run(.numberedList, ">   - it|em") == ">   1. it|em")
        #expect(run(.bulletList, "> - it|em") == "> it|em")
    }

    @Test func listCommandsTakeEverySelectedLine() {
        #expect(run(.bulletList, "«one\n\ntwo»") == "- «one\n\n- two»")
        #expect(run(.bulletList, "- «one\n\n- two»") == "«one\n\ntwo»")
        #expect(run(.numberedList, "«one\ntwo\nthree»") == "1. «one\n2. two\n3. three»")
        #expect(run(.numberedList, "1. «one\n2. two\n3. three»") == "«one\ntwo\nthree»")
        // Lines in different styles all take the command's; a checked task stays checked.
        #expect(run(.taskList, "«- one\ntwo\n- [x] three»") == "«- [ ] one\n- [ ] two\n- [x] three»")
        // Numbers count on from the item right before the selection, and per level.
        #expect(run(.numberedList, "4. zero\n«one\n- two»") == "4. zero\n5. «one\n6. two»")
        #expect(run(.numberedList, "4. zero\n\n«one»") == "4. zero\n\n1. «one»")
        #expect(run(.numberedList, "«a\n  b\n  c\nd»") == "1. «a\n  1. b\n  2. c\n2. d»")
    }

    @Test func markAsDoneChecksAndUnchecksTaskLines() {
        #expect(run(.toggleTaskDone, "- [ ] on|e") == "- [x] on|e")
        #expect(run(.toggleTaskDone, "- [x] on|e") == "- [ ] on|e")
        #expect(run(.toggleTaskDone, "«- [x] one\ntext\n1. [ ] two»") == "«- [x] one\ntext\n1. [x] two»")
        #expect(run(.toggleTaskDone, "«- [x] one\n- [X] two»") == "«- [ ] one\n- [ ] two»")
        #expect(run(.toggleTaskDone, "- on|e") == nil)
    }

    // MARK: Lines

    @Test func indentsAndOutdentsTheSelectedLines() {
        #expect(run(.indent, "- on|e") == "    - on|e")
        #expect(run(.outdent, "    - on|e") == "- on|e")
        #expect(run(.outdent, "  - on|e") == "- on|e")
        #expect(run(.outdent, "\t\t- on|e") == "\t- on|e")
        #expect(run(.outdent, "- on|e") == nil)
        #expect(run(.indent, "«one\n\ntwo»\nthree") == "    «one\n\n    two»\nthree")
        #expect(run(.outdent, "    «one\n\n    two»\nthree") == "«one\n\ntwo»\nthree")
        // A selection that ends where a line starts does not take that line.
        #expect(run(.indent, "«one\n»two") == "    «one\n»two")
        // Inside a quote the indentation follows the quote's marker.
        #expect(run(.indent, "> - on|e") == ">     - on|e")
        #expect(run(.outdent, ">     - on|e") == "> - on|e")
    }

    @Test func movesTheSelectedLinesUpAndDown() {
        #expect(run(.moveLineDown, "on|e\ntwo\nthree") == "two\non|e\nthree")
        #expect(run(.moveLineUp, "two\non|e\nthree") == "on|e\ntwo\nthree")
        #expect(run(.moveLineUp, "on|e\ntwo") == nil)
        #expect(run(.moveLineDown, "one\ntw|o") == nil)
        #expect(run(.moveLineDown, "one\ntw|o\n") == nil)
        #expect(run(.moveLineUp, "one\n|") == nil)
        #expect(run(.moveLineUp, "zero\no«ne\ntw»o\nthree") == "o«ne\ntw»o\nzero\nthree")
        #expect(run(.moveLineDown, "o«ne\ntw»o\nzero\nthree") == "zero\no«ne\ntw»o\nthree")
        // A selection that ends where a line starts does not take that line along.
        #expect(run(.moveLineDown, "«one\n»two\nthree") == "two\n«one\n»three")
    }

    /// The text's last line has no line break to take along: the lines swap and the break stays between them.
    @Test func movingTheLastLineKeepsTheLineBreaksRight() {
        #expect(run(.moveLineUp, "one\ntw|o") == "tw|o\none")
        #expect(run(.moveLineDown, "tw|o\none") == "one\ntw|o")
        #expect(run(.moveLineUp, "one\r\ntw|o") == "tw|o\r\none")
        #expect(run(.moveLineDown, "zero\n«one\ntwo\n»three") == "zero\nthree\n«one\ntwo»")
        #expect(run(.moveLineUp, "zero\nthree\n«one\ntwo»") == "zero\n«one\ntwo»\nthree")
    }

    // MARK: Twice

    private static let toggles: [(FormattingCommands.Command, [String])] = {
        let plain = ["some «plain» text", "some pl|ain text", "some |", "«one\ntwo»\nthree", "|"]
        let tasks = ["- [ ] ta|sk", "«- [ ] one\n- [ ] two»"]
        return [(.bold, plain + tasks), (.italic, plain + tasks), (.strikethrough, plain + tasks), (.inlineCode, plain + tasks),
                (.link, ["some «plain» text", "some pl|ain text", "some |", "|", "«https://example.com»"]),
                (.bulletList, plain), (.numberedList, plain), (.taskList, plain), (.toggleTaskDone, tasks)]
    }()

    /// A toggle is its own inverse: on plain text it makes something, and on that it makes the plain text
    /// again, selection included.
    @Test(arguments: toggles)
    func aToggleAppliedTwiceRestoresTextAndSelection(command: FormattingCommands.Command, inputs: [String]) throws {
        for marked in inputs {
            let once = try #require(run(command, marked), "\(command) does nothing to “\(marked)”")
            #expect(once != marked)
            #expect(run(command, once) == marked, "\(command) twice on “\(marked)”, by way of “\(once)”")
        }
    }

    /// The commands that come in pairs take each other back.
    @Test(arguments: [(FormattingCommands.Command.increaseHeadingLevel, FormattingCommands.Command.decreaseHeadingLevel), (.indent, .outdent),
                      (.moveLineDown, .moveLineUp)])
    func pairedCommandsTakeEachOtherBack(forward: FormattingCommands.Command, back: FormattingCommands.Command) throws {
        for marked in ["some «plain» text\nmore", "some pl|ain text\nmore", "## he|ad\nmore", "«one\ntwo»\nthree", "- on|e\n- two"] {
            let once = try #require(run(forward, marked), "\(forward) does nothing to “\(marked)”")
            #expect(run(back, once) == marked, "\(forward) then \(back) on “\(marked)”, by way of “\(once)”")
        }
    }

    /// A selection past the text's end (a text that got shorter under a menu command) asks for nothing out of range.
    @Test(arguments: FormattingCommands.Command.allCases)
    func aSelectionPastTheTextIsClipped(command: FormattingCommands.Command) {
        let text = "word" as NSString
        if let edit = FormattingCommands.edit(command, in: text, selection: NSRange(location: 9, length: 4)) {
            #expect(NSMaxRange(edit.range) <= text.length)
        }
    }

    /// The same numbers every run.
    private struct Numbers: RandomNumberGenerator {
        var state: UInt64

        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var mixed = state
            mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
            mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
            return mixed ^ (mixed >> 31)
        }
    }

    /// Whatever the text and the selection (markers without partners, escapes, line breaks of every
    /// kind), a command's edit lies inside the text and its selection inside the result.
    @Test func editsOfAnyTextStayInsideIt() {
        var numbers = Numbers(state: 7)
        let alphabet = ["*", "*", "_", "~", "`", "\\", " ", " ", "a", "b", "[", "]", "(", ")", "-", "#", ">", "1", ".", "\n", "\r\n", "\t", "x", "é", "👍"]
        for _ in 0..<6000 {
            let text = (0..<Int.random(in: 0...24, using: &numbers)).map { _ in alphabet.randomElement(using: &numbers) ?? "" }.joined() as NSString
            let location = Int.random(in: 0...text.length, using: &numbers)
            let selection = NSRange(location: location, length: Int.random(in: 0...(text.length - location), using: &numbers))
            let edits = FormattingCommands.Command.allCases.map { ($0.rawValue, FormattingCommands.edit($0, in: text, selection: selection)) }
                + [("linkPaste", FormattingCommands.linkPaste("https://example.com/(a", in: text, selection: selection))]
            for (name, edit) in edits {
                guard let edit else { continue }
                let fits = NSMaxRange(edit.range) <= text.length
                #expect(fits, "\(name) on \(text.debugDescription) \(selection) replaces \(edit.range)")
                guard fits else { continue }
                let length = text.length - edit.range.length + (edit.replacement as NSString).length
                #expect(NSMaxRange(edit.selection) <= length, "\(name) on \(text.debugDescription) \(selection) selects \(edit.selection) of \(length)")
            }
        }
    }

    /// The Format menu's groups hold every command once, in the order the cases are declared.
    @Test func theMenuHoldsEveryCommandOnce() {
        #expect(FormattingCommands.Command.menuGroups.flatMap { $0 } == FormattingCommands.Command.allCases)
    }
}
