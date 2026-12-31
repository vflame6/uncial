import AppKit
import Testing
import UncialCore
@testable import Uncial

/// A long text is styled away from the main thread after an edit (`ThemedTextView.textChanged()`):
/// what was typed has its line's look at once, and the look a whole pass gives the text a moment later.
/// Reading and styling a text whole was the cost of every keystroke, 47 to 110 ms at 185,000 characters.
@MainActor
@Suite struct ThemedTextViewAsideTests {
    /// A note of every kind of block, short, styled as a long one is.
    private static let note = [
        "# A note", "",
        "A first paragraph with **bold**, *italic*, `code` and a [link](https://example.com), long enough to wrap over",
        "two lines of the source.", "",
        "- an item", "- [ ] a task", "  - a nested item", "",
        "```swift", "let x = 1", "print(x)", "```", "",
        "| Name | Value |", "|------|------:|", "| a | 1 |", "| bb | 22 |", "",
        "> [!note] Mind", "> the body of the callout", "",
        "A second paragraph, with $x^2$ in it.", "",
        "## The end", "",
        "A last paragraph.", "",
    ].joined(separator: "\n")

    /// The picture every table is drawn as.
    private static let table = NSImage.filled(with: .blue, size: NSSize(width: 300, height: 120))

    /// An editor on the note that styles every edit aside, with pictures drawn before the renderers return.
    private func editor(_ text: String? = nil, presentation: EditorPresentation = .inline, configure: (ThemedTextView) -> Void = { _ in }) -> EditorWindow {
        let formula = MathPicture(image: NSImage.filled(with: .green, size: NSSize(width: 40, height: 16)), size: NSSize(width: 40, height: 16), baseline: 12)
        return EditorWindow(text ?? Self.note, presentation: presentation) { view in
            view.isContinuousSpellCheckingEnabled = false
            view.asideMinimum = 0
            view.diagramRenderer = { _, completion in completion(Self.table) }
            view.mathRenderer = { _, completion in completion(formula) }
            configure(view)
        }
    }

    /// Whether the note's table is drawn as its picture: until that lands the table has its room.
    private func showsTheTable(_ view: ThemedTextView) -> Bool {
        let anchor = start(of: "| bb", in: view.string)
        return (view.textStorage!.attribute(.mathPicture, at: anchor, effectiveRange: nil) as? MathPicture)?.image === Self.table
    }

    private func start(of needle: String, in text: String? = nil) -> Int {
        ((text ?? Self.note) as NSString).range(of: needle).location
    }

    private func type(_ text: String, into view: ThemedTextView) {
        for character in text {
            view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    /// The text has the look and the layout a whole pass gives it.
    private func expectTheLookOfAWholePass(_ editor: EditorWindow, _ when: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let view = editor.textView
        let markers = view.markers
        let pictures = (view.resolvedImages, view.resolvedDiagrams, view.resolvedTables, view.resolvedMath)
        let edits = StorageEdits.during(view.textStorage!) { view.rehighlight() }
        #expect(edits.isEmpty, "\(when): a whole pass restyled \(edits)", sourceLocation: sourceLocation)
        #expect(view.markers == markers, "\(when): a whole pass found other markers", sourceLocation: sourceLocation)
        #expect(pictures == (view.resolvedImages, view.resolvedDiagrams, view.resolvedTables, view.resolvedMath), "\(when): a whole pass found other pictures", sourceLocation: sourceLocation)
        #expect(editor.layoutSnapshot() == editor.layoutSnapshotMadeAgain(), "\(when): the lines on screen are not those of a layout of the whole text", sourceLocation: sourceLocation)
    }

    /// Keystrokes in the caret's paragraph run no pass on the main thread, and when the pass worked
    /// out aside is in, the text is what a whole pass makes of it: at both ends and in the middle of
    /// a paragraph, in a list item, in code, in a table and in a callout, with a Return among them.
    @Test(arguments: ["first paragraph", "A first", "of the source.", "an item", "let x", "| bb", "the body", "A last paragraph."])
    func typingIsStyledAsideToTheLookOfAWholePass(place: String) async {
        let editor = editor()
        defer { editor.close() }
        let view = editor.textView
        editor.moveCaret(to: start(of: place) + (place.hasSuffix(".") ? place.count : 0))
        let passes = view.passes
        type("new **bold** `code`", into: view)
        #expect(view.passes == passes, "\(view.passes - passes) whole passes ran for the keystrokes")
        #expect(view.isStyledAside)
        await eventually(within: 20) { !view.isStyledAside }
        #expect(!view.isStyledAside && view.asidePasses > 0)
        expectTheLookOfAWholePass(editor, "typed at \(place)")
        // A line break is typed like anything else, and the caret's new line is the one revealed.
        view.insertNewline(nil)
        type("more", into: view)
        await eventually(within: 20) { !view.isStyledAside }
        #expect(NSLocationInRange(view.selectedRange().location - 1, view.revealed))
        expectTheLookOfAWholePass(editor, "a line typed at \(place)")
        // And what is deleted.
        for _ in 1...3 { view.deleteBackward(nil) }
        await eventually(within: 20) { !view.isStyledAside }
        expectTheLookOfAWholePass(editor, "deleted at \(place)")
    }

    /// What is typed has its line's box and paragraph style from the keystroke on, and the lines on
    /// screen are those a layout of the whole text has: typed into the start of a line without them,
    /// a character gave the line TextKit's own height and took its paragraph's indent away until the
    /// pass came.
    @Test func whatIsTypedHasItsLinesLookAtOnce() async {
        let editor = editor()
        defer { editor.close() }
        let view = editor.textView
        let storage = view.textStorage!
        for place in ["an item", "A first", "first paragraph"] {
            let location = start(of: place, in: view.string)
            editor.moveCaret(to: location)
            await eventually(within: 20) { !view.isStyledAside }
            let line = storage.attribute(.pageLine, at: location, effectiveRange: nil) as? PageLine
            let paragraph = storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle
            view.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(view.isStyledAside)
            #expect(line != nil && storage.attribute(.pageLine, at: location, effectiveRange: nil) as? PageLine == line, "typed before \(place)")
            #expect(storage.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle == paragraph, "typed before \(place)")
            #expect(editor.layoutSnapshot() == editor.layoutSnapshotMadeAgain(), "typed before \(place)")
            await eventually(within: 20) { !view.isStyledAside }
        }
    }

    /// A caret that leaves the lines an edit was typed into has its new lines revealed at once, by a
    /// whole pass: what the view knows of the text counts in the text before the edit until then.
    @Test func aCaretThatLeavesItsLinesIsRevealedAtOnce() {
        let editor = editor()
        defer { editor.close() }
        let view = editor.textView
        editor.moveCaret(to: start(of: "first paragraph"))
        type("typed ", into: view)
        #expect(view.isStyledAside)
        let passes = view.passes
        let last = start(of: "A last paragraph.", in: view.string)
        view.setSelectedRange(NSRange(location: last + 3, length: 0))
        #expect(!view.isStyledAside && view.passes == passes + 1)
        #expect(NSLocationInRange(last, view.revealed))
        expectTheLookOfAWholePass(editor, "after leaving the typed lines")
    }

    /// An edit outside the revealed lines changes what is rendered and is styled at once: a task's
    /// box that is clicked is checked when the click returns.
    @Test func anEditOutsideTheRevealedLinesIsStyledAtOnce() throws {
        let editor = editor()
        defer { editor.close() }
        let view = editor.textView
        editor.moveCaret(to: start(of: "A last paragraph."))
        let box = start(of: "[ ]")
        let passes = view.passes
        view.toggle(taskBox: NSRange(location: box, length: 3))
        #expect(!view.isStyledAside && view.passes == passes + 1)
        let marker = try #require(view.textStorage!.attribute(.listMarker, at: start(of: "- [x]", in: view.string), effectiveRange: nil) as? ListMarker)
        #expect(marker.kind == .task(checked: true))
    }

    /// The source look is colored the same way, wherever the edit is.
    @Test func theSourceLookIsColoredAside() async {
        let editor = editor(presentation: .source)
        defer { editor.close() }
        let view = editor.textView
        let passes = view.passes
        for place in ["first paragraph", "let x", "A last paragraph."] {
            view.setSelectedRange(NSRange(location: start(of: place, in: view.string), length: 0))
            type("a **b** ", into: view)
            view.deleteBackward(nil)
        }
        #expect(view.passes == passes && view.isStyledAside)
        await eventually(within: 20) { !view.isStyledAside }
        let edits = StorageEdits.during(view.textStorage!) { view.rehighlight() }
        #expect(edits.isEmpty, "a whole pass restyled \(edits)")
    }

    /// A picture that was on its way while an edit was styled aside is set in when it lands: the
    /// pass worked out aside saw the pictures of the moment it was started at.
    @Test func aPictureThatLandsAfterAnEditIsSetIn() async {
        var landings: [() -> Void] = []
        let editor = editor { view in
            view.diagramRenderer = { _, completion in landings.append { completion(Self.table) } }
        }
        defer { editor.close() }
        let view = editor.textView
        #expect(landings.count == 1 && !showsTheTable(view))
        editor.moveCaret(to: start(of: "A last paragraph."))
        type("typed", into: view)
        #expect(view.isStyledAside)
        landings.forEach { $0() }
        await eventually(within: 20) { !view.isStyledAside && showsTheTable(view) }
        #expect(showsTheTable(view) && view.resolvedTables.count == 1)
        expectTheLookOfAWholePass(editor, "after the table landed")
    }

    // MARK: A text too long for a pass on the main thread

    /// An editor on `text` that takes it for a long one: no pass of it runs on the main thread.
    private func longEditor(_ text: String? = nil, presentation: EditorPresentation = .inline, configure: (ThemedTextView) -> Void = { _ in }) -> EditorWindow {
        editor(text, presentation: presentation) { view in
            view.wholePassLimit = 0
            configure(view)
        }
    }

    /// The text has the look and the layout of a pass on the main thread, which a long text never gets
    /// by itself: taken for a short one for the moment, such a pass changes nothing.
    private func expectTheLookOfAShortText(_ editor: EditorWindow, _ when: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let limit = editor.textView.wholePassLimit
        editor.textView.wholePassLimit = 200_000
        defer { editor.textView.wholePassLimit = limit }
        expectTheLookOfAWholePass(editor, when, sourceLocation: sourceLocation)
    }

    /// A long text gets its look aside from the start, in both presentations: until then it is the
    /// plain text, and then what a pass on the main thread makes of it. Above 200,000 characters the
    /// editor used to show the plain text for good.
    @Test(arguments: [EditorPresentation.inline, .source])
    func aLongTextIsStyledAsideFromTheStart(presentation: EditorPresentation) async {
        let editor = longEditor(presentation: presentation)
        defer { editor.close() }
        let view = editor.textView
        #expect(view.passes == 0 || view.isStyledAside, "the text was styled on the main thread")
        #expect(view.isStyledAside)
        let passes = view.passes
        // The pictures the pass found none of are asked for when it is in, and set in a turn later.
        await eventually(within: 20) { !view.isStyledAside && (presentation == .source || showsTheTable(view)) }
        #expect(!view.isStyledAside && view.asidePasses > 0 && view.passes == passes)
        #expect(presentation == .source || showsTheTable(view))
        expectTheLookOfAShortText(editor, "opened")
    }

    /// Another text put in a long one's place is plain until its own look is in: it used to wear the
    /// look of the first character of the text before, a heading's hidden marker, so that nothing of
    /// it showed, and the revealed lines and the pictures' places were those of a text that was gone.
    @Test func aLongTextPutInPlaceOfAnotherIsPlainUntilItIsStyled() async {
        let editor = longEditor()
        defer { editor.close() }
        let view = editor.textView
        await eventually(within: 20) { !view.isStyledAside && showsTheTable(view) }
        editor.moveCaret(to: start(of: "A last paragraph."))
        #expect(view.revealed.length > 0 && view.textStorage!.attribute(.hiddenMarker, at: 0, effectiveRange: nil) != nil)
        let next = "Another text.\n\n## With a heading\n\nAnd `code`.\n"
        view.replaceText(with: next)
        #expect(view.isStyledAside)
        var run = NSRange()
        let look = view.textStorage!.attributes(at: 0, effectiveRange: &run)
        #expect(run == NSRange(location: 0, length: (next as NSString).length), "the text is not in one look")
        #expect(look[.hiddenMarker] == nil && look[.font] as? NSFont == view.style.baseAttributes[.font] as? NSFont)
        #expect(view.revealed.length == 0 && view.resolvedTables.isEmpty && view.markers == .empty)
        await eventually(within: 20) { !view.isStyledAside }
        expectTheLookOfAShortText(editor, "replaced")
    }

    /// In a long text every edit is styled aside, the ones outside the caret's lines too, and none
    /// runs a pass on the main thread: a task's box that is clicked keeps its `x` out of sight, and is
    /// checked when the pass is in.
    @Test func anEditOutsideTheRevealedLinesOfALongTextIsStyledAside() async throws {
        let editor = longEditor()
        defer { editor.close() }
        let view = editor.textView
        await eventually(within: 20) { !view.isStyledAside && showsTheTable(view) }
        editor.moveCaret(to: start(of: "A last paragraph."))
        let box = start(of: "[ ]")
        let passes = view.passes
        view.toggle(taskBox: NSRange(location: box, length: 3))
        #expect(view.isStyledAside && view.passes == passes)
        #expect(view.textStorage!.attribute(.hiddenMarker, at: box + 1, effectiveRange: nil) != nil, "the x of the box shows until the pass is in")
        await eventually(within: 20) { !view.isStyledAside }
        let marker = try #require(view.textStorage!.attribute(.listMarker, at: start(of: "- [x]", in: view.string), effectiveRange: nil) as? ListMarker)
        #expect(marker.kind == .task(checked: true))
        expectTheLookOfAShortText(editor, "a box checked")
    }

    /// Typing and moving the caret in a long text: the caret's new lines are revealed at once when no
    /// pass is on its way, and when that pass is in otherwise.
    @Test func theCaretsLinesAreRevealedInALongText() async {
        let editor = longEditor()
        defer { editor.close() }
        let view = editor.textView
        await eventually(within: 20) { !view.isStyledAside && showsTheTable(view) }
        let passes = view.passes
        let first = start(of: "first paragraph")
        editor.moveCaret(to: first)
        #expect(NSLocationInRange(first, view.revealed) && !view.isStyledAside)
        type("typed **bold** ", into: view)
        #expect(view.isStyledAside)
        let last = start(of: "A last paragraph.", in: view.string)
        view.setSelectedRange(NSRange(location: last + 3, length: 0))
        #expect(view.isStyledAside, "a pass ran on the main thread for the caret")
        await eventually(within: 20) { !view.isStyledAside }
        #expect(NSLocationInRange(last, view.revealed))
        #expect(view.passes == passes)
        expectTheLookOfAShortText(editor, "after typing and leaving the lines")
    }

    /// A long text is laid out a stretch at a time, a turn of the main thread each, and whole in the
    /// end: its height is the one a layout of all of it gives.
    @Test func aLongTextIsLaidOutByStretches() async {
        let text = (1...60).map { "## Heading \($0)\n\nA paragraph of the text, number \($0), with **bold** in it.\n" }.joined(separator: "\n")
        let editor = longEditor(text) { $0.layoutStretch = 1_000 }
        defer { editor.close() }
        let view = editor.textView
        let layoutManager = view.layoutManager!
        let length = view.textStorage!.length
        await eventually(within: 20) { !view.isStyledAside }
        #expect(layoutManager.firstUnlaidCharacterIndex() < length, "the text was laid out whole in one turn")
        // A stretch a turn of the main thread, which every other suite is busy on too.
        await eventually(within: 60) { layoutManager.firstUnlaidCharacterIndex() >= length }
        #expect(layoutManager.firstUnlaidCharacterIndex() >= length)
        let height = layoutManager.usedRect(for: view.textContainer!).height
        #expect(abs(height - editor.heightLaidOutAgain()) < 0.5)
    }

    /// A line the view is scrolled to while a long text is still being laid out is where the view
    /// stands when the layout is done, though the place it was first found at is a guess from the text
    /// above: the text view keeps what it shows in place as the stretches above it are laid out.
    @Test func aLineScrolledToIsKeptWhileALongTextIsLaidOut() async {
        // Tall lines of a few characters first, then long paragraphs: no guess from the one fits the other.
        let headings = (1...60).map { "# Heading \($0)\n" }.joined(separator: "\n")
        let paragraphs = (1...300).map { "A paragraph of the text, number \($0), long enough to wrap over more than one line of the editor at the width it has in this window, with **bold** and `code` in it, and then some more of it.\n" }.joined(separator: "\n")
        let editor = longEditor(headings + "\n" + paragraphs) { $0.layoutStretch = 6_000 }
        defer { editor.close() }
        let view = editor.textView
        let layoutManager = view.layoutManager!
        let length = view.textStorage!.length
        await eventually(within: 20) { !view.isStyledAside }
        #expect(layoutManager.firstUnlaidCharacterIndex() < length)
        let line = 120.0 + 2 * 250
        view.scroll(toLine: line)
        let guessed = editor.scrollOffset
        await eventually(within: 60) { layoutManager.firstUnlaidCharacterIndex() >= length }
        #expect(abs(view.visibleTopLine() - line) < 0.01, "the view stands at line \(view.visibleTopLine())")
        #expect(abs(editor.scrollOffset - guessed) > 1, "the line's place was no guess: the test shows nothing")
    }

    /// In Live Preview a long text is out of sight until its look is in, and no longer than
    /// `longestBlank`: shown plain first, every line of it moved a fraction of a second later. In the
    /// source look, where only the colors are to come, it shows at once.
    @Test func aLongTextInLivePreviewShowsWhenItIsStyled() async {
        let inline = longEditor()
        defer { inline.close() }
        #expect(inline.textView.isStyledAside && inline.textView.hidesText)
        // Nothing of it is drawn.
        let drawn = bitmap(width: 800, height: 200, background: .white) { _ in
            let layoutManager = inline.textView.layoutManager!
            layoutManager.ensureLayout(for: inline.textView.textContainer!)
            layoutManager.drawGlyphs(forGlyphRange: layoutManager.glyphRange(for: inline.textView.textContainer!), at: inline.textView.textContainerOrigin)
        }
        var ink = 0
        for x in stride(from: 0, to: 800, by: 2) {
            for y in stride(from: 0, to: 200, by: 2) where (drawn.colorAt(x: x, y: y)?.brightnessComponent ?? 1) < 0.9 { ink += 1 }
        }
        #expect(ink == 0, "\(ink) pixels of the text were drawn")
        await eventually(within: 20) { !inline.textView.isStyledAside }
        #expect(!inline.textView.hidesText)
        let source = longEditor(presentation: .source)
        defer { source.close() }
        #expect(source.textView.isStyledAside && !source.textView.hidesText)
        // A pass that never comes does not keep the text out of sight.
        let stuck = longEditor { $0.wholePassLimit = 0 }
        defer { stuck.close() }
        stuck.textView.replaceText(with: Self.note + "more")
        #expect(stuck.textView.hidesText)
        await eventually(within: ThemedTextView.longestBlank + 2) { !stuck.textView.hidesText }
        #expect(!stuck.textView.hidesText)
    }

    /// A long text that changes its look has nothing of the other one meanwhile: plain at once for
    /// the source look, out of sight for Live Preview, and then what a pass makes of it. It kept the
    /// attributes of the look it left, under the glyphs of the one it entered, until the pass was in.
    @Test func aLongTextChangesItsLookWhole() async {
        let editor = longEditor()
        defer { editor.close() }
        let view = editor.textView
        await eventually(within: 20) { !view.isStyledAside && showsTheTable(view) }
        let passes = view.passes
        view.presentation = .source
        #expect(view.isStyledAside && !view.hidesText)
        var run = NSRange()
        let look = view.textStorage!.attributes(at: 0, effectiveRange: &run)
        #expect(run.length == view.textStorage!.length && look[.hiddenMarker] == nil, "the text is not plain")
        await eventually(within: 20) { !view.isStyledAside }
        var edits = StorageEdits.during(view.textStorage!) {
            view.wholePassLimit = 200_000
            view.rehighlight()
            view.wholePassLimit = 0
        }
        #expect(edits.isEmpty, "a whole pass restyled \(edits)")
        view.presentation = .inline
        #expect(view.isStyledAside && view.hidesText && view.passes == passes + 1)
        await eventually(within: 20) { !view.isStyledAside && showsTheTable(view) }
        #expect(!view.hidesText)
        edits = []
        expectTheLookOfAShortText(editor, "back in Live Preview")
    }

    /// The pass is worked out away from the main thread, which the keystrokes need.
    @Test func thePassRunsAwayFromTheMainThread() async {
        final class Seen: @unchecked Sendable {
            let lock = NSLock()
            var onMain: [Bool] = []
        }
        let seen = Seen()
        let editor = editor(Self.note + "\n![a](a.png)\n") { view in
            view.baseURL = URL(fileURLWithPath: "/nonexistent/folder/")
        }
        defer { editor.close() }
        let view = editor.textView
        editor.moveCaret(to: start(of: "A last paragraph."))
        let input = ThemedTextView.PassInput(text: view.string, length: view.textStorage!.length, previous: nil, presentation: .inline, style: view.style,
                                             numbersLines: false, codeForeground: .labelColor, selection: view.selectedRange(), textWidth: 600)
        let pictures = ThemedTextView.PictureSource(images: { _ in
            seen.lock.withLock { seen.onMain.append(Thread.isMainThread) }
            return nil
        }, loadedImages: { _ in nil }, diagrams: { _ in nil }, tables: { _, _ in nil }, scrollsSideways: { _ in false }, math: { _, _ in nil })
        let styled = await Task.detached { ThemedTextView.styled(input, pictures: pictures) }.value
        #expect(styled?.target.length == view.textStorage!.length)
        #expect(seen.lock.withLock { seen.onMain } == [false])
    }
}
