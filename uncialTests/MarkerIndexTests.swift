import Foundation
import Testing
@testable import Uncial

@Suite struct MarkerIndexTests {
    private func index(_ text: String) -> MarkerIndex {
        MarkerIndex(tokens: MarkdownHighlighter.tokens(in: text))
    }

    /// Markers hide; an image keeps its source until its picture is there, and then hides all of it
    /// but its first character, which the picture rides on (the alt text is not the page's to show).
    @Test func hidesMarkersAndAnImageUnderItsPicture() {
        let text = "## H **b**\n![a](i.png)"
        let markers = index(text)
        #expect(markers.hidden == [NSRange(location: 0, length: 3), NSRange(location: 5, length: 2), NSRange(location: 8, length: 2)])
        #expect(markers.isHidden(0) && markers.isHidden(2) && !markers.isHidden(3) && markers.isHidden(9) && !markers.isHidden(11))
        let resolved = MarkerIndex(tokens: MarkdownHighlighter.tokens(in: text), resolvedImages: [11])
        #expect(!resolved.isHidden(11) && resolved.isHidden(12) && resolved.isHidden(13) && resolved.isHidden(21))
    }

    @Test func hidesResolvedDiagramBlocksButTheirLastNewline() {
        // "intro\n" 0–5, "```mermaid" 6–15, "pie" 17–19, "```" 21–23, "\n" 24, "after" 25–29.
        let text = "intro\n```mermaid\npie\n```\nafter"
        let tokens = MarkdownHighlighter.tokens(in: text)
        let block = NSRange(location: 6, length: 18)
        let plain = MarkerIndex(tokens: tokens)
        #expect(!plain.isHidden(17) && plain.isHidden(6))
        let resolved = MarkerIndex(tokens: tokens, resolvedDiagrams: [6])
        #expect(resolved.hidden == [block])
        #expect(resolved.isHidden(6) && resolved.isHidden(17) && resolved.isHidden(23) && !resolved.isHidden(24) && !resolved.isHidden(25))
        #expect(resolved.revealedRange(for: NSRange(location: 24, length: 0), in: text as NSString) == NSRange(location: 6, length: 19))
        #expect(MarkerIndex.merged([NSRange(location: 5, length: 2), NSRange(location: 0, length: 3), NSRange(location: 6, length: 4)]) == [NSRange(location: 0, length: 3), NSRange(location: 5, length: 5)])
    }

    @Test func hidesPicturedMathButItsAnchor() {
        // "a $x$ b\n" 0–7 (token 2–4), "$$\n" 8–10, "y\n" 11–12, "$$\n" 13–15, "z" 16.
        let text = "a $x$ b\n$$\ny\n$$\nz"
        let tokens = MarkdownHighlighter.tokens(in: text)
        let block = NSRange(location: 8, length: 7)
        let plain = MarkerIndex(tokens: tokens)
        #expect(plain.hidden == [NSRange(location: 2, length: 1), NSRange(location: 4, length: 1), NSRange(location: 8, length: 2), NSRange(location: 13, length: 2)])
        #expect(plain.blocks == [block])
        #expect(plain.revealedRange(for: NSRange(location: 11, length: 0), in: text as NSString) == NSRange(location: 8, length: 8))
        let resolved = MarkerIndex(tokens: tokens, resolvedMath: [2: 2, 8: 13])
        #expect(resolved.hidden == [NSRange(location: 3, length: 2), NSRange(location: 8, length: 5), NSRange(location: 14, length: 1)])
        #expect(!resolved.isHidden(2) && resolved.isHidden(3) && resolved.isHidden(4) && !resolved.isHidden(5) && !resolved.isHidden(13) && resolved.isHidden(14) && !resolved.isHidden(15))
    }

    /// Fenced blocks reveal as a whole, an unclosed one to its last line; what the styling hides beyond
    /// the markers (a list item's indentation and marker) is hidden with them.
    @Test func collectsBlocksAndWhatElseIsHidden() {
        let text = "- a\n1. b\n```\nx\n```\ntext\n~~~\nopen"
        let markers = index(text)
        #expect(markers.blocks == [NSRange(location: 9, length: 9), NSRange(location: 24, length: 8)])
        let hiding = MarkerIndex(tokens: MarkdownHighlighter.tokens(in: text), alsoHidden: [NSRange(location: 0, length: 2), NSRange(location: 4, length: 3)])
        #expect(hiding.isHidden(0) && hiding.isHidden(1) && !hiding.isHidden(2) && hiding.isHidden(5))
    }

    @Test func revealsTheCaretLineOrTheWholeBlock() {
        let text = "# H\n```\nx\n```\nend" as NSString
        let markers = index(text as String)
        #expect(markers.revealedRange(for: NSRange(location: 1, length: 0), in: text) == NSRange(location: 0, length: 4))
        #expect(markers.revealedRange(for: NSRange(location: 8, length: 0), in: text) == NSRange(location: 4, length: 10))
        #expect(markers.revealedRange(for: NSRange(location: 5, length: 0), in: text) == NSRange(location: 4, length: 10))
        #expect(markers.revealedRange(for: NSRange(location: 1, length: 8), in: text) == NSRange(location: 0, length: 14))
        #expect(markers.revealedRange(for: NSRange(location: 17, length: 0), in: text) == NSRange(location: 14, length: 3))
        #expect(MarkerIndex.empty.revealedRange(for: NSRange(location: 0, length: 0), in: "") == NSRange(location: 0, length: 0))
    }

    /// Ranges taken from a longer text (the storage mid-edit, or the text before a reload) never
    /// reach past the text they are applied to.
    @Test func revealsWithinTheTextWhenBlocksAreStale() {
        let stale = index("intro\n```swift\nlet x")
        let text = "intro\n```swift\nlet " as NSString
        #expect(stale.revealedRange(for: NSRange(location: 19, length: 0), in: text) == NSRange(location: 6, length: 13))
        #expect(stale.revealedRange(for: NSRange(location: 25, length: 3), in: text) == NSRange(location: 6, length: 13))
        #expect(stale.revealedRange(for: NSRange(location: 0, length: 0), in: "") == NSRange(location: 0, length: 0))
    }
}
