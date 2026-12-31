import Foundation
import Testing
@testable import Uncial

@MainActor
@Suite struct ScrollSyncControllerTests {
    final class Clock {
        var now = Date(timeIntervalSince1970: 1_000)
        func advance(_ seconds: TimeInterval) { now = now.addingTimeInterval(seconds) }
    }

    private func make() -> (ScrollSyncController, Clock) {
        let clock = Clock()
        let controller = ScrollSyncController(now: { clock.now })
        controller.isEnabled = true
        return (controller, clock)
    }

    @Test func disabledControllerRecordsButDoesNotTarget() {
        let controller = ScrollSyncController()
        controller.editorDidScroll(toLine: 5)
        #expect(controller.previewTarget == nil)
        #expect(controller.lastEditorLine == 5)
        controller.previewDidScroll(toLine: 7)
        #expect(controller.editorTarget == nil)
    }

    @Test func editorDrivesPreviewAndSuppressesEcho() {
        let (controller, clock) = make()
        controller.editorDidScroll(toLine: 5)
        let first = controller.previewTarget
        #expect(first?.line == 5)
        controller.previewDidScroll(toLine: 5.2)
        #expect(controller.editorTarget == nil)
        clock.advance(0.31)
        controller.previewDidScroll(toLine: 7)
        #expect(controller.editorTarget?.line == 7)
        #expect(controller.lastEditorLine == 7)
        controller.editorDidScroll(toLine: 7.1)
        #expect(controller.previewTarget == nil)
        clock.advance(0.31)
        controller.editorDidScroll(toLine: 9)
        #expect(controller.previewTarget?.line == 9)
        #expect((controller.previewTarget?.token ?? 0) > (first?.token ?? 0))
    }

    @Test func resyncReissuesLastEditorLine() {
        let (controller, clock) = make()
        controller.editorDidScroll(toLine: 5)
        let token = controller.previewTarget?.token ?? 0
        clock.advance(1)
        controller.resyncPreview()
        #expect(controller.previewTarget?.line == 5)
        #expect((controller.previewTarget?.token ?? 0) > token)
    }

    /// Once the preview drives, or sync is off (Read Only), the preview has no target left: the web
    /// view re-applies its last target after every body swap and reload, which used to throw the
    /// reader back to where the editor once was.
    @Test func forgetsThePreviewTargetWhenThePreviewDrivesOrSyncStops() {
        let (controller, clock) = make()
        controller.editorDidScroll(toLine: 5)
        #expect(controller.previewTarget?.line == 5)
        clock.advance(0.31)
        controller.previewDidScroll(toLine: 40)
        #expect(controller.previewTarget == nil)
        clock.advance(0.31)
        controller.editorDidScroll(toLine: 8)
        #expect(controller.previewTarget?.line == 8)
        controller.isEnabled = false
        #expect(controller.previewTarget == nil)
    }

    @Test func enablingResyncsFromTheRecordedLine() {
        let controller = ScrollSyncController()
        controller.editorDidScroll(toLine: 12)
        controller.isEnabled = true
        #expect(controller.previewTarget?.line == 12)
    }

    // MARK: Reveal and the outline's mark

    /// An outline click sends both panes to the heading's line, with sync off too (Read Only, Live
    /// Preview), and what the driven panes report back drives nothing. The same line again is a new request.
    @Test(arguments: [false, true])
    func revealSendsBothPanesWhateverTheSyncSetting(isEnabled: Bool) {
        let clock = Clock()
        let controller = ScrollSyncController(now: { clock.now })
        controller.isEnabled = isEnabled
        controller.reveal(line: 40)
        let editor = controller.editorTarget
        let preview = controller.previewTarget
        #expect(editor?.line == 40 && preview?.line == 40)
        controller.previewDidReport(line: 40.2)
        controller.editorDidScroll(toLine: 40.1)
        #expect(controller.editorTarget == editor && controller.previewTarget == preview)
        controller.reveal(line: 40)
        #expect((controller.editorTarget?.token ?? 0) > (editor?.token ?? 0))
        #expect((controller.previewTarget?.token ?? 0) > (preview?.token ?? 0))
    }

    /// The web view applies its target again after every body swap and reload. With sync off nothing
    /// took a revealed target away, so the page would go back to the heading at the next change of the
    /// file: the target goes once the reader scrolls on, and the editor is not driven.
    @Test func aRevealedPreviewTargetGoesOnceTheReaderScrollsOn() {
        let clock = Clock()
        let controller = ScrollSyncController(now: { clock.now })
        controller.reveal(line: 40)
        clock.advance(0.31)
        controller.previewDidReport(line: 90)
        #expect(controller.previewTarget == nil)
        #expect(controller.editorTarget?.line == 40)
    }

    /// The outline marks the heading at `topLine`: the line the reader scrolled a pane to, with sync off
    /// too, or the line revealed, at once. A driven pane's report does not move it: the page cannot bring
    /// a heading of its last screenful to the top, and the mark would jump back to the heading that is.
    @Test func topLineFollowsTheReaderAndReveals() {
        let clock = Clock()
        let controller = ScrollSyncController(now: { clock.now })
        #expect(controller.topLine == 1)
        controller.editorDidScroll(toLine: 12.5)
        #expect(controller.topLine == 12.5)
        controller.previewDidReport(line: 30)
        #expect(controller.topLine == 30)
        controller.reveal(line: 80)
        #expect(controller.topLine == 80)
        controller.previewDidReport(line: 71.4)
        #expect(controller.topLine == 80)
        clock.advance(0.31)
        controller.previewDidReport(line: 60)
        #expect(controller.topLine == 60)
    }

    /// In Split View with sync on either pane moves the mark, and the other pane's echo does not.
    @Test func topLineFollowsEitherPaneWhileTheySync() {
        let (controller, clock) = make()
        controller.editorDidScroll(toLine: 20)
        controller.previewDidReport(line: 19.6)
        #expect(controller.topLine == 20)
        clock.advance(0.31)
        controller.previewDidReport(line: 50)
        #expect(controller.topLine == 50)
        #expect(controller.editorTarget?.line == 50)
    }

    /// A new pane applies the target it finds. One left for a pane that was not showing would send it,
    /// modes later, to a heading the reader left long ago: a pane that is not showing keeps none.
    @Test func aPaneThatIsNotShowingKeepsNoTarget() {
        let controller = ScrollSyncController()
        controller.reveal(line: 40)
        controller.keepTargets(editor: false, preview: true)
        #expect(controller.editorTarget == nil && controller.previewTarget?.line == 40)
        controller.reveal(line: 60)
        controller.keepTargets(editor: true, preview: false)
        #expect(controller.editorTarget?.line == 60 && controller.previewTarget == nil)
    }

    /// When the mode changes the panes, the mark goes where the reader now looks: a pane that comes is
    /// new and at its top, the editor that stays is where it was. The editor's recorded line starts over
    /// with a new editor, so entering Split View syncs the page to where the editor is, not to where an
    /// earlier one was.
    @Test func aModeChangeMarksWhatShows() {
        let controller = ScrollSyncController()
        // Read Only, scrolled; then Live Preview: a new editor, at its top.
        controller.previewDidReport(line: 90)
        controller.panesDidChange(editor: (was: false, now: true), preview: (was: true, now: false))
        #expect(controller.topLine == 1 && controller.lastEditorLine == 1)
        // Scrolled there; then Split View with sync off, where the reader scrolls the page; then Raw Editor.
        controller.editorDidScroll(toLine: 25)
        controller.panesDidChange(editor: (was: true, now: true), preview: (was: false, now: true))
        #expect(controller.topLine == 25)
        controller.previewDidReport(line: 70)
        #expect(controller.topLine == 70)
        controller.panesDidChange(editor: (was: true, now: true), preview: (was: true, now: false))
        #expect(controller.topLine == 25)
        // Read Only from an editor alone: a new page, at its top.
        controller.panesDidChange(editor: (was: true, now: false), preview: (was: false, now: true))
        #expect(controller.topLine == 1)
        // Read Only from Split View: the page stays where it is.
        controller.panesDidChange(editor: (was: false, now: true), preview: (was: true, now: true))
        controller.editorDidScroll(toLine: 33)
        controller.panesDidChange(editor: (was: true, now: false), preview: (was: true, now: true))
        #expect(controller.topLine == 33)
        // A new editor after one that was scrolled: Split View syncs to the new one's line.
        controller.panesDidChange(editor: (was: false, now: true), preview: (was: true, now: true))
        controller.isEnabled = true
        #expect(controller.previewTarget?.line == 1)
    }

    /// An editor that was kept while Read Only hid it comes back where it stood: the mark goes
    /// there, and Split View syncs the page to that line, not to the top a new editor is at.
    @Test func anEditorThatWasKeptComesBackWhereItStood() {
        let controller = ScrollSyncController()
        controller.editorDidScroll(toLine: 120)
        controller.panesDidChange(editor: (was: true, now: false), preview: (was: false, now: true), editorLine: 120)
        controller.previewDidReport(line: 300)
        #expect(controller.topLine == 300)
        controller.panesDidChange(editor: (was: false, now: true), preview: (was: true, now: true), editorLine: 120)
        #expect(controller.topLine == 120 && controller.lastEditorLine == 120)
        controller.isEnabled = true
        #expect(controller.previewTarget?.line == 120)
        // A line asked for in the same step still wins.
        controller.panesDidChange(editor: (was: true, now: false), preview: (was: true, now: true), editorLine: 120)
        controller.reveal(line: 40)
        controller.panesDidChange(editor: (was: false, now: true), preview: (was: true, now: true), editorLine: 120)
        #expect(controller.lastEditorLine == 40)
    }

    /// A pane that comes with a target set for it in the same step (a mode and a line asked for
    /// together) goes there, and so does the mark; the pane that went keeps none.
    @Test func aNewPaneWithATargetIsMarkedThere() {
        let controller = ScrollSyncController()
        controller.reveal(line: 40)
        controller.panesDidChange(editor: (was: false, now: true), preview: (was: true, now: false))
        #expect(controller.topLine == 40 && controller.lastEditorLine == 40)
        #expect(controller.editorTarget?.line == 40 && controller.previewTarget == nil)
        controller.reveal(line: 55)
        controller.panesDidChange(editor: (was: true, now: false), preview: (was: false, now: true))
        #expect(controller.topLine == 55)
        #expect(controller.editorTarget == nil && controller.previewTarget?.line == 55)
    }
}
