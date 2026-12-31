import AppKit
import Testing
import UncialCore
@testable import Uncial

/// A text too long to be styled (`EditorLimits`) is plain, and the editor works nothing out for it.
@MainActor
@Suite struct ThemedTextViewLimitsTests {
    /// Markdown of some hundred characters, with a heading first: in Live Preview its marker hides.
    private static let note = "# A heading\n\nA paragraph with **bold**, `code` and a [link](https://example.com).\n\n- an item\n- another\n\n> a quote\n\nThe end of the note.\n"

    private func editor(presentation: EditorPresentation = .source, limits: EditorLimits) -> EditorWindow {
        EditorWindow(Self.note, presentation: presentation) { view in
            view.isContinuousSpellCheckingEnabled = false
            view.limits = limits
        }
    }

    /// How many stretches of one look the text is in: one for a plain text.
    private func looks(in view: ThemedTextView) -> Int {
        var count = 0
        let storage = view.textStorage!
        storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length), options: []) { _, _, _ in count += 1 }
        return count
    }

    private func type(_ text: String, into view: ThemedTextView) {
        for character in text {
            view.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
        }
    }

    /// Typing into a text that is too long to style runs no pass, on the main thread or aside, and
    /// what is typed has the plain look: every keystroke ran a whole pass that found nothing to
    /// change, 62 ms each at five million characters, slower than a text that is styled.
    @Test(arguments: [EditorPresentation.source, .inline])
    func aTextTooLongToStyleGetsNoPassAtAKeystroke(presentation: EditorPresentation) {
        let editor = editor(presentation: presentation, limits: EditorLimits(livePreview: 50, coloring: 50))
        defer { editor.close() }
        let view = editor.textView
        #expect(looks(in: view) == 1 && view.markers == .empty && !view.hidesText)
        #expect(view.textStorage!.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == view.style.baseAttributes[.font] as? NSFont)
        let passes = view.passes
        editor.moveCaret(to: (Self.note as NSString).range(of: "paragraph").location)
        type("some **more** text", into: view)
        view.insertNewline(nil)
        type("- [ ] and a line", into: view)
        for _ in 1...4 { view.deleteBackward(nil) }
        #expect(view.passes == passes, "\(view.passes - passes) passes ran for the keystrokes")
        #expect(view.asidePasses == 0 && !view.isStyledAside)
        #expect(looks(in: view) == 1, "what was typed is not in the plain look")
        // The lines are counted when they are asked for.
        #expect(view.lineIndex.count == view.string.split(separator: "\n", omittingEmptySubsequences: false).count)
    }

    /// Another text put in the place of a styled one is plain at once when it is too long: nothing
    /// of the look or of the knowledge of the text before, whose first character is a hidden marker.
    @Test func aTextTooLongToStyleIsPlainFromTheMomentItIsPutIn() {
        let long = String(repeating: Self.note, count: 4)
        let editor = editor(presentation: .inline, limits: EditorLimits(livePreview: (Self.note as NSString).length, coloring: 10_000))
        defer { editor.close() }
        let view = editor.textView
        editor.moveCaret(to: (Self.note as NSString).range(of: "The end").location)
        #expect(looks(in: view) > 1 && view.textStorage!.attribute(.hiddenMarker, at: 0, effectiveRange: nil) != nil && view.revealed.length > 0)
        view.replaceText(with: long)
        #expect(looks(in: view) == 1 && view.textStorage!.attribute(.hiddenMarker, at: 0, effectiveRange: nil) == nil)
        #expect(view.markers == .empty && view.revealed.length == 0 && !view.isStyledAside && !view.hidesText)
        // And a new style is the plain text's too.
        view.fontSize = 17
        #expect(looks(in: view) == 1)
        #expect((view.textStorage!.attribute(.font, at: 10, effectiveRange: nil) as? NSFont)?.pointSize == (view.style.baseAttributes[.font] as? NSFont)?.pointSize)
    }

    /// A text that grows past the length is plain from that keystroke on, and styled again from the
    /// one that takes it back under it.
    @Test func aTextIsStyledAgainWhenItIsShortEnough() {
        let length = (Self.note as NSString).length
        let editor = editor(limits: EditorLimits(livePreview: length + 2, coloring: length + 2))
        defer { editor.close() }
        let view = editor.textView
        #expect(looks(in: view) > 1)
        editor.moveCaret(to: length)
        type("abc", into: view)
        #expect(looks(in: view) == 1, "the text is past its length and not plain")
        view.deleteBackward(nil)
        #expect(looks(in: view) > 1, "the text is short enough again and not styled")
    }

    /// The source look is colored for a text that is too long for Live Preview: each look has its
    /// own length.
    @Test func theSourceLookIsColoredWhereLivePreviewIsNotRendered() {
        let editor = editor(presentation: .inline, limits: EditorLimits(livePreview: 50, coloring: 10_000))
        defer { editor.close() }
        let view = editor.textView
        #expect(looks(in: view) == 1)
        view.presentation = .source
        #expect(looks(in: view) > 1)
        view.presentation = .inline
        #expect(looks(in: view) == 1 && view.markers == .empty)
    }
}
