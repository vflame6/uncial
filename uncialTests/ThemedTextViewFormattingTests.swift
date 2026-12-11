import AppKit
import Testing
@testable import Uncial

@MainActor
@Suite struct ThemedTextViewFormattingTests {
    /// Counts how often the text's characters changed.
    private final class CharacterEdits: NSObject, NSTextStorageDelegate {
        private(set) var count = 0

        func textStorage(_ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions, range editedRange: NSRange, changeInLength delta: Int) {
            if editedMask.contains(.editedCharacters) { count += 1 }
        }
    }

    /// A private pasteboard holding `string`, so the tests never touch the general one.
    private func pasteboard(_ string: String) -> NSPasteboard {
        let board = NSPasteboard(name: NSPasteboard.Name("uncial-test-\(UUID().uuidString)"))
        board.clearContents()
        board.setString(string, forType: .string)
        return board
    }

    /// An editor on a text every command has something to do in, "one" selected on its middle line.
    private func fixture(for command: FormattingCommands.Command) -> ThemedTextView {
        let text = command == .decreaseHeadingLevel ? "zero\n## one two\nthree" : "zero\n  - [ ] one two\nthree"
        let view = editor(text)
        view.allowsUndo = true
        view.setSelectedRange((text as NSString).range(of: "one"))
        return view
    }

    /// A Format command changes the text once, the way `FormattingCommands` says, and one undo takes all
    /// of it back.
    @Test(arguments: FormattingCommands.Command.allCases)
    func everyCommandIsOneEditAndOneUndoStep(command: FormattingCommands.Command) throws {
        let view = fixture(for: command)
        let before = view.string
        let edit = try #require(FormattingCommands.edit(command, in: before as NSString, selection: view.selectedRange()))
        let edits = CharacterEdits()
        view.textStorage?.delegate = edits
        view.perform(command)
        #expect(edits.count == 1)
        #expect(view.string == (before as NSString).replacingCharacters(in: edit.range, with: edit.replacement))
        #expect(view.selectedRange() == edit.selection)
        view.undoManager?.undo()
        #expect(view.string == before)
    }

    /// A command right after typing is a step of its own: undo takes the command back and leaves what
    /// was typed. The text view counts an insertion next to the last typed character as more typing.
    @Test func undoLeavesWhatWasTypedBeforeTheCommand() throws {
        let view = editor("")
        view.allowsUndo = true
        let undo = try #require(view.undoManager)
        view.insertText("word", replacementRange: NSRange(location: NSNotFound, length: 0))
        // The event that typed ends, and its undo group with it. No turn of the run loop ends an event
        // in the test host, so the test sends the undo manager what the run loop sends it then.
        let endOfEvent = Selector(("_processEndOfEventNotification:"))
        try #require(undo.groupingLevel == 1 && undo.responds(to: endOfEvent))
        undo.perform(endOfEvent, with: nil)
        try #require(undo.groupingLevel == 0)
        view.perform(.bold)
        #expect(view.string == "word****")
        #expect(view.selectedRange() == NSRange(location: 6, length: 0))
        undo.undo()
        #expect(view.string == "word")
    }

    /// A step over a marker moves the caret and leaves the text, and the undo stack, alone.
    @Test func steppingOverAMarkerChangesNothing() {
        let view = editor("**bold**", caret: 6)
        view.allowsUndo = true
        let edits = CharacterEdits()
        view.textStorage?.delegate = edits
        view.perform(.bold)
        #expect(view.selectedRange() == NSRange(location: 8, length: 0))
        #expect(edits.count == 0)
        #expect(view.undoManager?.canUndo == false)
    }

    /// The Format menu reaches the editor through its handle wherever the focus is (the preview, in
    /// Split View): the editor takes the command and the focus. In Live Preview the lines the command
    /// changed are styled again like any edit's.
    @Test func theHandleSendsACommandToTheEditorAndFocusesIt() {
        let text = "# Title\n\n- one **two**\n- three\n"
        let window = EditorWindow(text, presentation: .inline)
        defer { window.close() }
        let handle = EditorHandle()
        handle.textView = window.textView
        window.window.makeFirstResponder(nil)
        window.textView.setSelectedRange((text as NSString).range(of: "three"))
        handle.perform(.bold)
        #expect(window.textView.string == "# Title\n\n- one **two**\n- **three**\n")
        #expect(window.window.firstResponder === window.textView)
        handle.perform(.moveLineUp)
        #expect(window.textView.string == "# Title\n\n- **three**\n- one **two**\n")
        #expect(window.layoutSnapshot() == window.layoutSnapshotMadeAgain())
    }

    @Test func pastingAnAddressOverASelectionMakesALink() {
        let view = editor("see the docs")
        view.allowsUndo = true
        view.setSelectedRange(NSRange(location: 8, length: 4))
        #expect(view.pasteLink(from: pasteboard("https://example.com\n")))
        #expect(view.string == "see the [docs](https://example.com)")
        #expect(view.selectedRange() == NSRange(location: 35, length: 0))
        view.undoManager?.undo()
        #expect(view.string == "see the docs")
    }

    /// Text that is no address, an address with nothing selected, and a copied file (an attachment) are
    /// pasted the ordinary way.
    @Test func otherPastesAreNoLinks() {
        let view = editor("see the docs")
        view.setSelectedRange(NSRange(location: 8, length: 4))
        #expect(!view.pasteLink(from: pasteboard("plain text")))
        let file = pasteboard("https://example.com")
        file.clearContents()
        #expect(file.writeObjects([URL(fileURLWithPath: "/tmp/picture.png") as NSURL, "https://example.com" as NSString]))
        #expect(!view.pasteLink(from: file))
        view.setSelectedRange(NSRange(location: 8, length: 0))
        #expect(!view.pasteLink(from: pasteboard("https://example.com")))
        #expect(view.string == "see the docs")
    }
}
