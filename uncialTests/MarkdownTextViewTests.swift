import AppKit
import SwiftUI
import Testing
import UncialCore
@testable import Uncial

/// `MarkdownTextView`, the editor as SwiftUI holds it.
@MainActor
@Suite struct MarkdownTextViewTests {
    private static let note = "# A heading\n\nA paragraph with **bold** and `code`.\n\n- an item\n\nThe end of the note.\n"

    private func view(_ text: String, asked: EditorPresentation, limits: EditorLimits, handle: EditorHandle, said: @escaping (EditorTreatment) -> Void) -> MarkdownTextView {
        MarkdownTextView(text: text, theme: .github, fontSize: 13, showsLineNumbers: false, autoPairing: true, continueLists: true, presentation: asked, limits: limits,
                         readableWidth: true, baseURL: nil, loadsRemoteImages: false, attachmentSearch: .direct, attachmentDestination: .attachmentsFolder,
                         scrollTarget: nil, handle: handle, onChange: { _ in }, onScroll: nil, onHoverLink: nil, onTreatment: said)
    }

    /// A text too long for Live Preview is shown in the source look, one too long to color is plain,
    /// and the window is told which, at first and whenever the text's length makes it another:
    /// Live Preview used to show such a text plain, and nothing said why.
    @Test func aTextTooLongForLivePreviewIsShownAsSource() async throws {
        let length = (Self.note as NSString).length
        let limits = EditorLimits(livePreview: length, coloring: 3 * length)
        let handle = EditorHandle()
        var said: [EditorTreatment] = []
        let hosting = NSHostingView(rootView: view(Self.note, asked: .inline, limits: limits, handle: handle) { said.append($0) })
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        window.layoutIfNeeded()
        window.orderFront(nil)
        defer { window.close() }
        await eventually { handle.textView != nil && said == [.full] }
        let textView = try #require(handle.textView)
        #expect(textView.presentation == .inline && said == [.full])
        // Twice as long: the source look, colored.
        hosting.rootView = view(Self.note + Self.note, asked: .inline, limits: limits, handle: handle) { said.append($0) }
        await eventually { textView.presentation == .source && said == [.full, .source] }
        #expect(textView.presentation == .source && said == [.full, .source])
        #expect(textView.textStorage!.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor != textView.style.baseAttributes[.foregroundColor] as? NSColor
                || textView.textStorage!.attribute(.font, at: 2, effectiveRange: nil) as? NSFont != textView.style.baseAttributes[.font] as? NSFont, "the source look is not colored")
        // Four times as long: plain.
        hosting.rootView = view(String(repeating: Self.note, count: 4), asked: .inline, limits: limits, handle: handle) { said.append($0) }
        await eventually { said == [.full, .source, .plain] }
        #expect(textView.presentation == .source && said == [.full, .source, .plain])
        // And as it was: Live Preview again.
        hosting.rootView = view(Self.note, asked: .inline, limits: limits, handle: handle) { said.append($0) }
        await eventually { textView.presentation == .inline && said.last == .full }
        #expect(textView.presentation == .inline && said == [.full, .source, .plain, .full])
        // The source look is asked for: nothing to say of a text that is colored.
        hosting.rootView = view(Self.note + Self.note, asked: .source, limits: limits, handle: handle) { said.append($0) }
        await eventually { textView.presentation == .source }
        try? await Task.sleep(for: .milliseconds(50))
        #expect(said == [.full, .source, .plain, .full])
    }
}
