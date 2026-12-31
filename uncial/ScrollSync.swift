import Foundation
import Observation

/// One programmatic scroll request. A new `token` means "do it again", even for the same line.
struct ScrollTarget: Equatable {
    let line: Double
    let token: Int
}

/// Keeps the editor and the preview at the same place in Split View.
///
/// Lines are 1-based document lines with a fraction (12.4 = 40 % into line 12), the unit cmark's
/// `data-sourcepos` uses. Whichever pane the user scrolls drives the other; the driven pane's
/// echo is ignored for a short window so the two never ping-pong.
///
/// In every mode it also sends the panes to a line on request (`reveal`: a click in the outline) and
/// knows the line at the top of the pane the reader looks at (`topLine`: the outline's mark).
@Observable
final class ScrollSyncController {
    static let suppression: TimeInterval = 0.3

    /// Off (Read Only, Live Preview, sync turned off in Settings), the preview has no target: the web
    /// view re-applies its last one after every body swap and reload, which would move the reader.
    var isEnabled = false {
        didSet {
            if isEnabled, !oldValue { resyncPreview() }
            if !isEnabled { previewTarget = nil }
        }
    }

    private(set) var editorTarget: ScrollTarget?
    private(set) var previewTarget: ScrollTarget?
    /// Where the editor is, or is sent: a line revealed, or one the preview drove it to, counts too, so
    /// the mark below follows every one of them.
    private(set) var lastEditorLine: Double = 1 {
        didSet { topLine = lastEditorLine }
    }
    /// The line at the top of the pane the reader scrolled last, or the line last revealed: the outline
    /// marks the heading there. Followed whatever `isEnabled` says.
    private(set) var topLine: Double = 1

    private let now: () -> Date
    private var suppressEditorUntil = Date.distantPast
    private var suppressPreviewUntil = Date.distantPast
    private var token = 0

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    /// The preview reports `line` at its top. The outline's mark follows the reader there with sync off
    /// too (Read Only); a driven preview's report does not count, since the page cannot bring a line of
    /// its last screenful to the top and the mark would leave the heading just clicked. Then the panes sync.
    func previewDidReport(line: Double) {
        if now() >= suppressPreviewUntil { topLine = line }
        previewDidScroll(toLine: line)
    }

    /// The mode changed the panes that show. One that went keeps no target, and one that came is new, at
    /// its top unless a target was set for it in the same step: the editor's line starts over with a new
    /// editor (entering Split View then syncs the page to it, not to where an earlier editor was), and
    /// the mark goes where the reader now looks, the editor when there is one. An editor that was kept
    /// while it was hidden comes back where it stood, at `editorLine`.
    func panesDidChange(editor: (was: Bool, now: Bool), preview: (was: Bool, now: Bool), editorLine: Double? = nil) {
        keepTargets(editor: editor.now, preview: preview.now)
        if editor.now, !editor.was {
            lastEditorLine = editorTarget?.line ?? editorLine ?? 1
        } else if editor.now {
            topLine = lastEditorLine
        } else if preview.now, !preview.was {
            topLine = previewTarget?.line ?? 1
        }
    }

    /// Drops the target of a pane that is not showing: a new pane applies the target it finds, and one
    /// left by a reveal would send it, modes later, to a line the reader has long left.
    func keepTargets(editor: Bool, preview: Bool) {
        if !editor { editorTarget = nil }
        if !preview { previewTarget = nil }
    }

    func editorDidScroll(toLine line: Double) {
        lastEditorLine = line
        guard isEnabled, now() >= suppressEditorUntil else { return }
        token += 1
        previewTarget = ScrollTarget(line: line, token: token)
        suppressPreviewUntil = now().addingTimeInterval(Self.suppression)
    }

    func previewDidScroll(toLine line: Double) {
        guard now() >= suppressPreviewUntil else { return }
        // The preview is where the user put it; nothing to re-apply to it.
        previewTarget = nil
        guard isEnabled else { return }
        lastEditorLine = line
        token += 1
        editorTarget = ScrollTarget(line: line, token: token)
        suppressEditorUntil = now().addingTimeInterval(Self.suppression)
    }

    /// Puts the preview back where the editor is, e.g. after the rendered body was replaced.
    func resyncPreview() {
        guard isEnabled else { return }
        token += 1
        previewTarget = ScrollTarget(line: lastEditorLine, token: token)
        suppressPreviewUntil = now().addingTimeInterval(Self.suppression)
    }

    /// Sends both panes to `line` (1-based), whatever the sync setting: an outline click, `uncial --line`.
    /// The panes' echoes are ignored like any driven scroll's.
    func reveal(line: Double) {
        lastEditorLine = line
        token += 1
        editorTarget = ScrollTarget(line: line, token: token)
        token += 1
        previewTarget = ScrollTarget(line: line, token: token)
        suppressEditorUntil = now().addingTimeInterval(Self.suppression)
        suppressPreviewUntil = now().addingTimeInterval(Self.suppression)
    }
}
