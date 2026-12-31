import AppKit

/// Lets menu commands reach the editor's text view directly: in Split View the responder chain may
/// point at the preview, and `performTextFinderAction` only works on the text view itself.
final class EditorHandle {
    weak var textView: ThemedTextView? {
        didSet { placeCaretIfAsked() }
    }

    /// A line the caret was sent to while no editor was there (the mode that shows one is still arriving).
    private var caretLine: Int?

    /// The look the editor has, or had when it last showed: an editor that is kept while Read Only
    /// hides it is not styled for a mode it does not show in.
    var presentation = EditorPresentation.source

    /// The 1-based line at the top of the editor, wherever it is; nil without one.
    var topLine: Double? {
        textView.map { $0.visibleTopLine() + 1 }
    }

    func performFind(_ action: NSTextFinder.Action) {
        guard let textView, let window = textView.window else { return }
        window.makeFirstResponder(textView)
        let item = NSMenuItem()
        item.tag = action.rawValue
        textView.performTextFinderAction(item)
    }

    /// Format ▸ …: the command goes to the editor wherever the focus is, and the focus with it.
    func perform(_ command: FormattingCommands.Command) {
        guard let textView, let window = textView.window else { return }
        window.makeFirstResponder(textView)
        textView.perform(command)
    }

    /// Puts the caret at the start of the 1-based `line` (`uncial --line`), the last line for one past
    /// the text's end; in the editor that is there, or in the next one as soon as it is.
    func placeCaret(atLine line: Int) {
        caretLine = line
        placeCaretIfAsked()
    }

    private func placeCaretIfAsked() {
        guard let textView, let line = caretLine else { return }
        caretLine = nil
        let lines = LineIndex(text: textView.string)
        textView.setSelectedRange(NSRange(location: lines.start(ofLine: min(max(line, 1), lines.count) - 1), length: 0))
    }
}
