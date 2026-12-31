import Testing
@testable import Uncial

/// `EditorLimits`: what a text of some length gets of the look its mode asks for.
@Suite struct EditorLimitsTests {
    /// A length, the look asked for, the look shown and what the text gets of the one asked for.
    struct Case: Sendable, CustomTestStringConvertible {
        let asked: EditorPresentation
        let length: Int
        let shown: EditorPresentation
        let treatment: EditorTreatment

        var testDescription: String { "\(asked) at \(length)" }
    }

    private static let limits = EditorLimits(livePreview: 100, coloring: 300)

    /// Live Preview up to its length, the source look for a longer text and no colors past the
    /// coloring length, in either look: the lengths themselves are still what they allow.
    @Test(arguments: [
        Case(asked: .inline, length: 0, shown: .inline, treatment: .full),
        Case(asked: .inline, length: 100, shown: .inline, treatment: .full),
        Case(asked: .inline, length: 101, shown: .source, treatment: .source),
        Case(asked: .inline, length: 300, shown: .source, treatment: .source),
        Case(asked: .inline, length: 301, shown: .source, treatment: .plain),
        Case(asked: .source, length: 101, shown: .source, treatment: .full),
        Case(asked: .source, length: 300, shown: .source, treatment: .full),
        Case(asked: .source, length: 301, shown: .source, treatment: .plain),
    ])
    func aTextGetsTheLookItIsShortEnoughFor(_ one: Case) {
        #expect(Self.limits.presentation(for: one.asked, length: one.length) == one.shown)
        #expect(Self.limits.treatment(of: one.asked, length: one.length) == one.treatment)
        // The look that is shown is styled exactly when the text is not plain.
        #expect((one.length <= Self.limits.styled(in: one.shown)) == (one.treatment != .plain))
    }

    /// Live Preview is never rendered for a text too long to be colored, whatever the two lengths are.
    @Test func livePreviewEndsNoLaterThanColoring() {
        let limits = EditorLimits(livePreview: 500, coloring: 300)
        #expect(limits.styled(in: .inline) == 300 && limits.styled(in: .source) == 300)
        #expect(limits.treatment(of: .inline, length: 400) == .plain)
    }

    /// The status bar says something only of a text that gets less than was asked for, and not the
    /// same of the two ways it does.
    @Test func onlyLessThanWasAskedForIsSaid() throws {
        #expect(EditorTreatment.full.notice == nil && EditorTreatment.full.explanation == nil)
        let source = try #require(EditorTreatment.source.notice)
        let plain = try #require(EditorTreatment.plain.notice)
        #expect(source != plain && EditorTreatment.source.explanation != nil && EditorTreatment.plain.explanation != nil)
    }
}
