import AppKit
import Testing
import UncialCore
@testable import Uncial

/// Stands in for `MarkdownTextView.Coordinator`: the model takes the text, then the view rehighlights.
@MainActor
private final class CoordinatorMirror: NSObject, NSTextViewDelegate {
    var changes = 0
    var model = ""

    func textDidChange(_ notification: Notification) {
        guard let view = notification.object as? ThemedTextView else { return }
        changes += 1
        model = view.string
        view.rehighlight()
    }
}

@MainActor
@Suite struct ThemedTextViewInlineTests {
    /// Lines: `## Heading` 0–10, `Some **bold** text` 11–29, `- item` 30–36, fence 37–40,
    /// `let x = 1` 41–50, fence 51–54.
    private let sample = "## Heading\nSome **bold** text\n- item\n```\nlet x = 1\n```"
    private let directory = TemporaryDirectory()

    private func layout(_ view: ThemedTextView) {
        view.layoutManager?.ensureLayout(for: view.textContainer!)
    }

    /// Used width of a line's fragment, measured from its line break: hidden glyphs at a
    /// paragraph start attach to the previous fragment (probed 2026-09-15).
    private func width(_ view: ThemedTextView, line: Int) -> CGFloat {
        let range = view.lineIndex.range(ofLine: line)
        let index = min(NSMaxRange(range), (view.string as NSString).length - 1)
        let glyph = view.layoutManager!.glyphIndexForCharacter(at: index)
        return view.layoutManager!.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil).width
    }

    /// What `view`'s layout manager paints behind the glyphs, the view's top left at the bitmap's.
    private func background(of view: ThemedTextView, width: Int = 400, height: Int) -> NSBitmapImageRep {
        let layoutManager = view.layoutManager!
        layoutManager.ensureLayout(for: view.textContainer!)
        return bitmap(width: width, height: height) { _ in
            layoutManager.drawBackground(forGlyphRange: layoutManager.glyphRange(for: view.textContainer!), at: view.textContainerOrigin)
        }
    }

    /// A PNG, `width` × `height` pixels of `color`.
    private func png(_ color: NSColor, width: Int, height: Int) -> Data {
        let rep = bitmap(width: width, height: height, background: color, flipped: false) { _ in }
        return rep.representation(using: .png, properties: [:])!
    }

    /// Shortening the text inside a block that ends the document (an unclosed fence, a fence with no
    /// newline after it, a callout, a `$$` block) used to check the reveal against the old block
    /// ranges while the storage was still processing the edit: the edit raised and never reached
    /// the delegate, and the next one crashed the app.
    @Test(arguments: [("intro\n```swift\nlet x", 20), ("intro\n```swift\nlet x\n```", 20), ("intro\n\n> [!note] Hi\n> body", 26), ("intro\n$$\nx^2", 12)])
    func editsAtTheEndOfATrailingBlockReachTheDelegate(_ text: String, _ caret: Int) {
        let view = editor(text, presentation: .inline, caret: caret)
        let mirror = CoordinatorMirror()
        view.delegate = mirror
        view.deleteBackward(nil)
        view.deleteBackward(nil)
        let expected = (text as NSString).replacingCharacters(in: NSRange(location: caret - 2, length: 2), with: "")
        #expect(view.string == expected)
        #expect(mirror.changes == 2)
        #expect(mirror.model == expected)
        #expect(view.textStorage?.editedMask.isEmpty == true)
    }

    /// Reload or a change on disk replaces the text with a shorter one while a block ended the old text.
    @Test func replacingWithShorterTextRevealsWithinIt() {
        let view = editor("intro\n```swift\nlet x = 1\n```", presentation: .inline, caret: 0)
        view.replaceText(with: "intro\n```swift\nlet")
        #expect(view.string == "intro\n```swift\nlet")
        #expect(view.revealed == NSRange(location: 0, length: 6))
        let atEnd = editor("intro\n```swift\nlet x = 1\n```", presentation: .inline, caret: 27)
        atEnd.replaceText(with: "intro\n```swift\nlet")
        #expect(atEnd.revealed == NSRange(location: 6, length: 12))
    }

    /// The caret's line is raw (SF Mono, as in the source presentation) and every other line rendered.
    @Test func hidesMarkersExceptOnTheCaretLine() {
        let source = editor(sample, presentation: .source, caret: 32)
        let inline = editor(sample, presentation: .inline, caret: 32)
        #expect(inline.revealed == NSRange(location: 30, length: 7))
        #expect(abs(width(inline, line: 2) - width(source, line: 2)) < 0.5)
        #expect(inline.markers.isHidden(0) && inline.markers.isHidden(16) && !inline.markers.isHidden(30))
        let renderedHeading = width(inline, line: 0)
        let renderedBold = width(inline, line: 1)
        #expect(abs(renderedBold - width(source, line: 1)) > 0.5)
        #expect(!(inline.textStorage!.attribute(.font, at: 11, effectiveRange: nil) as! NSFont).isFixedPitch)
        #expect((inline.textStorage!.attribute(.font, at: 30, effectiveRange: nil) as! NSFont).isFixedPitch)

        inline.setSelectedRange(NSRange(location: 20, length: 0))
        layout(inline)
        #expect(inline.revealed == NSRange(location: 11, length: 19))
        #expect(abs(width(inline, line: 1) - width(source, line: 1)) < 0.5)
        #expect(abs(width(inline, line: 0) - renderedHeading) < 0.5)
        #expect((inline.textStorage!.attribute(.font, at: 11, effectiveRange: nil) as! NSFont).isFixedPitch)

        inline.setSelectedRange(NSRange(location: 2, length: 0))
        layout(inline)
        #expect(abs(width(inline, line: 0) - width(source, line: 0)) < 0.5)
        #expect(abs(width(inline, line: 1) - renderedBold) < 0.5)

        inline.setSelectedRange(NSRange(location: 43, length: 0))
        layout(inline)
        #expect(inline.revealed == NSRange(location: 37, length: 17))
        #expect(abs(width(inline, line: 3) - width(source, line: 3)) < 0.5)
        #expect(abs(width(inline, line: 0) - renderedHeading) < 0.5)
    }

    /// A list item's own marker hides with its indentation and the page's bullet is drawn in its place;
    /// in the source look they are text again.
    @Test func hidesListMarkersAndSwitchesBack() {
        let inline = editor("- item\n\ntext", presentation: .inline, caret: 9)
        #expect(inline.markers.isHidden(0) && inline.markers.isHidden(1) && !inline.markers.isHidden(2))
        #expect((inline.textStorage!.attribute(.listMarker, at: 2, effectiveRange: nil) as? ListMarker)?.kind == .disc)
        inline.presentation = .source
        layout(inline)
        #expect(inline.markers == .empty && inline.textStorage!.attribute(.listMarker, at: 2, effectiveRange: nil) == nil)
    }

    /// Whether two colors are the same to the eye, in sRGB.
    private func alike(_ color: NSColor?, _ other: NSColor) -> Bool {
        guard let a = color?.usingColorSpace(.sRGB), let b = other.usingColorSpace(.sRGB) else { return false }
        return abs(a.redComponent - b.redComponent) < 0.03 && abs(a.greenComponent - b.greenComponent) < 0.03 && abs(a.blueComponent - b.blueComponent) < 0.03
    }

    /// Hidden glyphs at a paragraph start belong to the previous line's fragment; decorations
    /// must still land on their own lines only: the rule on its line, the code block's box on the
    /// fences and the code between them, one bar per quote level.
    @Test func decorationsStayOnTheirOwnLinesWhenMarkersAreHidden() {
        let text = "- plain\n\n---\n\nafter\n\n```\ncode\n```\n\n> q\n> > n\n\nend"
        let inline = editor(text, presentation: .inline, caret: (text as NSString).length) { $0.theme = .github }
        let layoutManager = inline.layoutManager as! InlineLayoutManager
        let page = inline.style.page
        let rep = background(of: inline, height: 400)
        let left = inline.textContainerOrigin.x + inline.textContainer!.lineFragmentPadding
        // Each line is found from its line break; its box is the used rect.
        func pixel(_ x: CGFloat, _ line: Int) -> NSColor? {
            let newline = NSMaxRange(inline.lineIndex.range(ofLine: line))
            let glyph = layoutManager.glyphIndexForCharacter(at: min(newline, (text as NSString).length - 1))
            let rect = layoutManager.lineFragmentUsedRect(forGlyphAt: glyph, effectiveRange: nil)
            return rep.colorAt(x: Int(left + x), y: Int(inline.textContainerOrigin.y + rect.midY))
        }
        #expect(!alike(pixel(100, 0), page.border) && alike(pixel(100, 2), page.border) && !alike(pixel(100, 4), page.border))
        #expect(alike(pixel(100, 6), page.codeBackground) && alike(pixel(100, 7), page.codeBackground) && alike(pixel(100, 8), page.codeBackground))
        #expect(!alike(pixel(100, 4), page.codeBackground) && !alike(pixel(100, 10), page.codeBackground))
        // GitHub's quote: a border a quarter em wide, then an em of padding before the next level's.
        #expect(alike(pixel(1, 10), page.quoteBorder) && !alike(pixel(21, 10), page.quoteBorder))
        #expect(alike(pixel(1, 11), page.quoteBorder) && alike(pixel(21, 11), page.quoteBorder))
        #expect(!alike(pixel(1, 13), page.quoteBorder))
    }

    /// A revealed rule line (`---`, a setext underline) shows its raw text, not the rule or the divider.
    @Test func revealedRulesAreNotDrawn() {
        let text = "Title\n===\n\n---\n\nend"
        let inline = editor(text, presentation: .inline, caret: (text as NSString).length) { $0.theme = .github }
        let layoutManager = inline.layoutManager as! InlineLayoutManager
        let page = inline.style.page
        func used(_ line: Int) -> NSRect {
            let newline = NSMaxRange(inline.lineIndex.range(ofLine: line))
            return layoutManager.lineFragmentUsedRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: newline), effectiveRange: nil)
        }
        func color(_ y: CGFloat) -> NSColor? {
            background(of: inline, height: 200).colorAt(x: Int(inline.textContainerOrigin.x + 100), y: Int(inline.textContainerOrigin.y + y))
        }
        // The divider is the last pixel of the room the heading keeps under its text; the rule fills its line.
        let room = (inline.textStorage!.attribute(.blockGap, at: 9, effectiveRange: nil) as? BlockGap)?.inside ?? 0
        #expect(room > 5)
        func dividerDrawn() -> Bool { alike(color(used(1).maxY + room - 0.5), page.borderMuted) }
        func ruleDrawn() -> Bool { alike(color(used(3).midY), page.border) }
        #expect(dividerDrawn() && ruleDrawn())
        inline.setSelectedRange(NSRange(location: 6, length: 0))
        layout(inline)
        #expect(!dividerDrawn() && ruleDrawn())
        inline.setSelectedRange(NSRange(location: 11, length: 0))
        layout(inline)
        #expect(dividerDrawn() && !ruleDrawn())
        #expect(inline.revealed == NSRange(location: 11, length: 4))
    }

    /// The caret's lines sit on a tinted band around their text, inside their own line boxes, so the
    /// lines around them stay where they are; the source presentation has none.
    @Test func drawsABandBehindTheCaretLines() {
        // "one\n" 0–3, "\n" 4, "two\n" 5–8, "\n" 9, "## Four" 10–16.
        let inline = editor("one\n\ntwo\n\n## Four", presentation: .inline, caret: 6)
        let layoutManager = inline.layoutManager as! InlineLayoutManager
        layoutManager.revealBackground = .red
        func render() -> NSBitmapImageRep { background(of: inline, height: 200) }
        func used(_ index: Int) -> NSRect {
            layoutManager.lineFragmentUsedRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: index), effectiveRange: nil)
        }
        func isRed(_ rep: NSBitmapImageRep, _ y: CGFloat) -> Bool {
            let color = rep.colorAt(x: Int(inline.textContainerOrigin.x + 100), y: Int(inline.textContainerOrigin.y + y))
            return color.map { $0.redComponent > 0.9 && $0.greenComponent < 0.1 } ?? false
        }
        let rendered = (used(0), used(13))
        var rep = render()
        // The caret's line keeps the body's line box, and the band is inside it.
        #expect(abs(used(5).height - rendered.0.height) < 0.01)
        #expect(isRed(rep, used(5).midY) && isRed(rep, used(5).minY + 2) && isRed(rep, used(5).maxY - 2))
        #expect(!isRed(rep, used(0).midY) && !isRed(rep, used(13).midY))
        // At the start of the text.
        inline.setSelectedRange(NSRange(location: 1, length: 0))
        layout(inline)
        rep = render()
        #expect(isRed(rep, used(0).midY) && !isRed(rep, used(5).midY))
        // A blank line before a heading stands in the margin it is in: nothing under it moves.
        inline.setSelectedRange(NSRange(location: 9, length: 0))
        layout(inline)
        rep = render()
        #expect(used(9).height > 10 && isRed(rep, used(9).midY) && !isRed(rep, used(13).midY) && !isRed(rep, used(5).midY))
        #expect(abs(used(13).minY - rendered.1.minY) < 0.01, "the heading moved from \(rendered.1.minY) to \(used(13).minY)")
        inline.presentation = .source
        layout(inline)
        #expect(inline.revealed.length == 0 && !isRed(render(), used(9).midY))
    }

    /// The caret anywhere in a callout reveals the whole callout, as a fenced block does.
    @Test func revealsAWholeCalloutAroundTheCaret() {
        // Lines: `> [!note] Hi` 0–11, `> body` 13–18, blank 20, `after` 21–25.
        let text = "> [!note] Hi\n> body\n\nafter"
        let inside = editor(text, presentation: .inline, caret: 15)
        #expect(inside.revealed == NSRange(location: 0, length: 20))
        #expect(inside.textStorage?.attribute(.font, at: 10, effectiveRange: nil) as? NSFont == inside.style.regular)
        #expect(inside.layoutManager?.propertyForGlyph(at: inside.layoutManager!.glyphIndexForCharacter(at: 0)) != .null)
        let outside = editor(text, presentation: .inline, caret: 23)
        #expect(outside.revealed == NSRange(location: 21, length: 5))
        #expect(outside.textStorage?.attribute(.font, at: 10, effectiveRange: nil) as? NSFont == outside.style.calloutTitleFont)
        #expect(outside.layoutManager?.propertyForGlyph(at: outside.layoutManager!.glyphIndexForCharacter(at: 2)) == .null)
        #expect((outside.textStorage?.attribute(.blockDecoration, at: 13, effectiveRange: nil) as? BlockDecoration)?.levels == [.callout(type: "note", x: 0, right: 0)])
    }

    /// Remote images load asynchronously through the injected loader and then hide their markers.
    @Test func loadsRemoteImagesAsynchronously() async throws {
        let picture = NSImage.filled(with: .red, size: NSSize(width: 20, height: 10))
        var requested: [URL] = []
        // The loader must be in place before the first render, which is what starts the fetch.
        let inline = editor("![r](https://example.com/a.png)\n\nend", presentation: .inline, caret: 34) { view in
            view.loadsRemoteImages = true
            view.remoteImageLoader = { url, completion in
                requested.append(url)
                DispatchQueue.main.async { completion(url.lastPathComponent == "a.png" ? picture : nil) }
            }
        }
        #expect(inline.resolvedImages.isEmpty && requested.map(\.absoluteString) == ["https://example.com/a.png"])
        await eventually { inline.resolvedImages == [0] }
        #expect(inline.resolvedImages == [0])
        // The picture rides on the image's first character; the rest of its source, the alt text too, is hidden.
        #expect(!inline.markers.isHidden(0) && inline.markers.isHidden(1) && inline.markers.isHidden(2) && inline.markers.isHidden(30))
        #expect((inline.textStorage!.attribute(.mathPicture, at: 0, effectiveRange: nil) as? MathPicture)?.size == NSSize(width: 20, height: 10))
        inline.rehighlight()
        #expect(requested.count == 1)
    }

    /// Restyles like the SwiftUI coordinator: once per text change.
    private final class RestylingDelegate: NSObject, NSTextViewDelegate {
        func textDidChange(_ notification: Notification) {
            (notification.object as? ThemedTextView)?.textChanged()
        }
    }

    /// A Live Preview edit restyles the document once (the pass inside the storage's own edit processing
    /// ran too, PERF-1), and pictures that land together restyle it once (every remote image ran a whole
    /// pass of its own, PERF-2).
    @Test func onePassPerEditAndPerLanding() async throws {
        let picture = NSImage(size: NSSize(width: 10, height: 10))
        let delegate = RestylingDelegate()
        var pending: [(NSImage?) -> Void] = []
        let text = "![a](https://example.com/a.png)\n\n![b](https://example.com/b.png)\n\n![c](https://example.com/c.png)\n\nend"
        let inline = editor(text, presentation: .inline, caret: (text as NSString).length) { view in
            view.delegate = delegate
            view.loadsRemoteImages = true
            view.remoteImageLoader = { _, completion in pending.append(completion) }
        }
        #expect(pending.count == 3)
        let beforeLanding = inline.passes
        for completion in pending { completion(picture) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(inline.passes - beforeLanding == 1)
        #expect(inline.resolvedImages.count == 3)
        let beforeTyping = inline.passes
        inline.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(inline.passes - beforeTyping == 1)
    }

    /// Off by default: no fetch, the image stays source; turning it on fetches.
    @Test func leavesRemoteImagesAloneUnlessAllowed() {
        var requested = 0
        let inline = editor("![r](https://example.com/a.png)\n\nend", presentation: .inline, caret: 34) { view in
            view.remoteImageLoader = { _, _ in requested += 1 }
        }
        #expect(inline.loadsRemoteImages == false)
        #expect(requested == 0 && inline.resolvedImages.isEmpty)
        #expect(!inline.markers.isHidden(1))
        inline.loadsRemoteImages = true
        #expect(requested == 1)
    }

    /// No table or diagram is asked for before the text has a width, and then for that width. SwiftUI
    /// builds the editor at no width and sizes it after: the first pass asked for every table at 40
    /// points, the least there is, and those pictures, a few words wide, stood in the text for as long
    /// as the ones for the real width waited behind them on the stage (seconds, in a report of 16 tables).
    @Test func picturesAreAskedForOnceTheTextHasItsWidth() {
        var requests: [DiagramRequest] = []
        let view = ThemedTextView.standalone()
        view.presentation = .inline
        view.diagramRenderer = { request, _ in requests.append(request) }
        view.replaceText(with: "intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\n```mermaid\ngraph TD\n  A --> B\n```\n\nafter")
        #expect(requests.isEmpty)
        view.setFrameSize(NSSize(width: 900, height: 400))
        #expect(requests.count == 2 && Set(requests.map(\.kind)) == [.diagram, .table])
        #expect(requests.allSatisfy { $0.width > 400 }, "asked for \(requests.map(\.width))")
    }

    /// A picture that lands has its own block styled again, to the look a whole pass gives it, and no
    /// pass runs over the text: every landing ran one (30 ms in a text of 85,000 characters, and a text
    /// of 185,000 with 48 tables kept its window busy for eight seconds after it opened).
    @Test func aLandingStylesItsBlockAlone() async {
        let picture = NSImage.filled(with: .blue, size: NSSize(width: 100, height: 40))
        let formula = MathPicture(image: NSImage.filled(with: .green, size: NSSize(width: 30, height: 12)), size: NSSize(width: 30, height: 12), baseline: 9)
        var landings: [() -> Void] = []
        let text = "intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nmiddle $x^2$ text\n\n```mermaid\ngraph TD\n  A --> B\n```\n\n$$\ny = x\n$$\n\nafter"
        let inline = editor(text, presentation: .inline, caret: (text as NSString).length, width: 600, height: 400) { view in
            view.diagramRenderer = { _, completion in landings.append { completion(picture) } }
            view.mathRenderer = { _, completion in landings.append { completion(formula) } }
        }
        let anchor = (text as NSString).range(of: "| 1 | 2 |").location
        func table() -> NSImage? { (inline.textStorage!.attribute(.mathPicture, at: anchor, effectiveRange: nil) as? MathPicture)?.image }
        // Until they land the table has its room, and the diagram and the formulas their source.
        #expect(landings.count == 4 && table().map(inline.isRoom) == true && inline.resolvedDiagrams.isEmpty && inline.resolvedMath.isEmpty)
        let passes = inline.passes
        landings.forEach { $0() }
        await eventually { table() === picture && inline.resolvedDiagrams.count == 1 && inline.resolvedMath.count == 2 }
        #expect(table() === picture && inline.resolvedTables.count == 1 && inline.resolvedDiagrams.count == 1 && inline.resolvedMath.count == 2)
        #expect(inline.passes == passes, "\(inline.passes - passes) passes ran for the pictures")
        let markers = inline.markers
        let edits = StorageEdits.during(inline.textStorage!) { inline.rehighlight() }
        #expect(edits.isEmpty, "a pass after the pictures landed restyled \(edits)")
        #expect(inline.markers == markers)
    }

    /// A table whose picture is on its way has its room from the pass that asks: its source is
    /// hidden under a picture of nothing as tall as the table is reckoned to be (`TableRoom`), and the
    /// picture takes that place when it lands. The source showed until then, a moment of pipes and
    /// dashes at every table when a window opened, and the text below moved by the difference. A
    /// table that cannot be drawn gives the room up and shows its source.
    @Test func aTableOnItsWayHasItsRoom() async throws {
        let picture = NSImage.filled(with: .blue, size: NSSize(width: 100, height: 40))
        var landings: [(NSImage?) -> Void] = []
        var requests: [DiagramRequest] = []
        let text = "intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nmiddle\n\n| c | d |\n|---|---|\n| 3 | 4 |\n| 5 | 6 |\n\nafter"
        let inline = editor(text, presentation: .inline, caret: 0, width: 600, height: 400) { view in
            view.diagramRenderer = { request, completion in
                requests.append(request)
                landings.append(completion)
            }
        }
        let storage = inline.textStorage!
        let anchors = ["| 1 | 2 |", "| 5 | 6 |"].map { (text as NSString).range(of: $0).location }
        func shown(at anchor: Int) -> MathPicture? { storage.attribute(.mathPicture, at: anchor, effectiveRange: nil) as? MathPicture }
        #expect(requests.count == 2 && inline.resolvedTables.count == 2)
        for (anchor, request) in zip(anchors, requests) {
            let room = try #require(shown(at: anchor))
            #expect(inline.isRoom(room.image) && room.image.representations.isEmpty)
            let height = try #require(TableRoom.height(of: request.source, width: request.width, typography: request.theme.typography, scale: request.scale))
            #expect(abs(room.size.height - height) < 1, "the room is \(room.size.height) high, the table is reckoned \(height)")
        }
        // The tables' source is out of sight, cells and all.
        let cells = ["| a | b |", "| c | d |"].map { (text as NSString).range(of: $0).location + 2 }
        #expect(cells.allSatisfy { storage.attribute(.hiddenMarker, at: $0, effectiveRange: nil) != nil })
        let passes = inline.passes
        landings[0](picture)
        landings[1](nil)
        await eventually { shown(at: anchors[0])?.image === picture && inline.resolvedTables.count == 1 }
        #expect(shown(at: anchors[0])?.image === picture)
        #expect(inline.resolvedTables == [(text as NSString).range(of: "| a | b |").location], "the table that cannot be drawn kept its room")
        #expect(storage.attribute(.hiddenMarker, at: cells[1], effectiveRange: nil) == nil, "the table that cannot be drawn does not show its source")
        #expect(inline.passes == passes)
        let edits = StorageEdits.during(storage) { inline.rehighlight() }
        #expect(edits.isEmpty, "a pass after the pictures landed restyled \(edits)")
    }

    /// A picture kept in bands (a table too large for one bitmap) is drawn from the bands that are
    /// here, the coarse picture of the whole standing in for the others, which are asked for; never
    /// one over the other.
    @Test func aBandedPictureIsDrawnFromItsBands() throws {
        func image(_ color: NSColor, _ size: NSSize, pixels: NSSize) -> NSImage {
            let image = NSImage(size: size)
            image.addRepresentation(bitmap(width: Int(pixels.width), height: Int(pixels.height), background: color, flipped: false) { _ in })
            return image
        }
        let size = NSSize(width: 300, height: 3000)
        let coarse = image(.red, size, pixels: NSSize(width: 30, height: 300))
        let bands = PictureBands(request: DiagramRequest(kind: .table, source: "", theme: .github, dark: false, scale: 1, width: 300), html: "", size: size, height: 1000, pixels: 1)
        bands.attach(to: coarse)
        var asked: [Set<Int>] = []
        bands.draw = { asked.append($0.wanted) }
        bands.keep(image(.blue, NSSize(width: 300, height: 1000), pixels: NSSize(width: 300, height: 1000)), at: 0)
        let text = "| a | b |\n|---|---|\n| 1 | 2 |\n\nafter"
        let inline = editor(text, presentation: .inline, caret: (text as NSString).length, width: 400, height: 3200) { view in
            view.diagramRenderer = { _, completion in completion(coarse) }
        }
        let layoutManager = inline.layoutManager!
        func render() -> NSBitmapImageRep {
            bitmap(width: 400, height: 3200) { _ in
                layoutManager.drawGlyphs(forGlyphRange: layoutManager.glyphRange(for: inline.textContainer!), at: inline.textContainerOrigin)
            }
        }
        let x = Int(inline.textContainerOrigin.x + inline.textContainer!.lineFragmentPadding + 150)
        func color(_ rep: NSBitmapImageRep, _ y: Int) -> NSColor? { rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) }
        func isBlue(_ color: NSColor?) -> Bool { color.map { $0.blueComponent > 0.9 && $0.redComponent < 0.1 } ?? false }
        func isRed(_ color: NSColor?) -> Bool { color.map { $0.redComponent > 0.9 && $0.blueComponent < 0.1 } ?? false }
        func isGreen(_ color: NSColor?) -> Bool { color.map { $0.greenComponent > 0.9 && $0.redComponent < 0.1 && $0.blueComponent < 0.1 } ?? false }
        var drawn = render()
        let top = try #require((0..<3200).first { isBlue(color(drawn, $0)) || isRed(color(drawn, $0)) })
        #expect(isBlue(color(drawn, top + 2)) && isBlue(color(drawn, top + 997)), "the first band is not its own bitmap")
        #expect(isRed(color(drawn, top + 1003)) && isRed(color(drawn, top + 2990)), "the coarse picture does not stand in for the bands to come")
        #expect(asked.last?.isSuperset(of: [1, 2]) == true, "the bands that show were not asked for: \(asked)")
        bands.keep(image(.green, NSSize(width: 300, height: 1000), pixels: NSSize(width: 300, height: 1000)), at: 1)
        drawn = render()
        #expect(isBlue(color(drawn, top + 997)) && isGreen(color(drawn, top + 1003)) && isGreen(color(drawn, top + 1997)) && isRed(color(drawn, top + 2003)))
    }

    /// The renderer is handed a few pictures at a time, and of those that wait the ones whose room
    /// shows go first, from the top: the stage draws in the order it is asked, and in a text of
    /// hundreds of tables one scrolled to waited for every table above it.
    @Test func theTablesThatShowAreDrawnFirst() async throws {
        let picture = NSImage.filled(with: .blue, size: NSSize(width: 100, height: 40))
        var requests: [DiagramRequest] = []
        var landings: [(NSImage?) -> Void] = []
        let tables = (1...12).map { "| table | \($0) |\n|---|---|\n| a | b |\n| c | d |\n| e | f |\n| g | h |\n" }
        let text = "intro\n\n" + tables.joined(separator: "\ntext between\n\n") + "\nafter"
        let window = EditorWindow(text, presentation: .inline, width: 600, height: 300) { view in
            view.picturesAtATime = 1
            view.diagramRenderer = { request, completion in
                requests.append(request)
                landings.append(completion)
            }
        }
        defer { window.close() }
        let view = window.textView
        #expect(requests.count == 1 && requests[0].source.contains("| table | 1 |"))
        // The ninth table is scrolled to: it is next, and the tenth, which shows under it.
        let ninth = (text as NSString).range(of: "| table | 9 |").location
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        view.scroll(toLine: Double(LineIndex(text: text).line(at: ninth)))
        landings[0](picture)
        #expect(requests.count == 2 && requests[1].source.contains("| table | 9 |"), "the second picture asked for is of \(requests.last?.source.prefix(14) ?? "")")
        landings[1](picture)
        #expect(requests.count == 3 && requests[2].source.contains("| table | 10 |"), "the third picture asked for is of \(requests.last?.source.prefix(15) ?? "")")
        // With nothing more in sight the rest come in the text's order.
        view.scroll(toLine: Double(LineIndex(text: text).count - 1))
        var index = 2
        while index < landings.count, index < 40 {
            landings[index](picture)
            index += 1
        }
        await eventually { view.resolvedTables.count == 12 && requests.count == 12 }
        #expect(requests.count == 12 && Set(requests.map(\.source)).count == 12)
    }

    /// Resizing Live Preview asks for a new diagram picture only when the text width reaches another
    /// step, and the picture it has stays on screen meanwhile: every point of width used to queue a
    /// WebKit bitmap on the shared stage and show the diagram's source until it landed.
    @Test func resizingKeepsDiagramPicturesAndAsksForFew() async throws {
        let picture = NSImage.filled(with: .blue, size: NSSize(width: 100, height: 40))
        var requests: [DiagramRequest] = []
        var pending: [(NSImage?) -> Void] = []
        let inline = editor("intro\n```mermaid\ngraph TD\n  A --> B\n```\nafter", presentation: .inline, width: 700, height: 300) { view in
            view.diagramRenderer = { request, completion in
                requests.append(request)
                pending.append(completion)
            }
        }
        func land() async throws {
            let waiting = pending
            pending = []
            waiting.forEach { $0(picture) }
            try await Task.sleep(for: .milliseconds(5))
        }
        try await land()
        #expect(inline.resolvedDiagrams == [6])
        for width in stride(from: 699.0, through: 600.0, by: -1.0) {
            inline.setFrameSize(NSSize(width: width, height: 300))
            #expect(inline.resolvedDiagrams == [6], "no picture at width \(width)")
            try await land()
        }
        #expect(requests.count <= 6, "\(requests.count) pictures for a 100-point resize")
    }

    @Test func drawsDiagramsUnlessTheCaretIsInside() async throws {
        let picture = NSImage.filled(with: .blue, size: NSSize(width: 100, height: 40))
        var requests: [DiagramRequest] = []
        // "intro\n" 0–5, "\n" 6, "```mermaid" 7–16, "pie" 18–20, "  \"a\" : 1" 22–30, "```" 32–34, "\n" 35, "\n" 36, "after" 37–41.
        let inline = editor("intro\n\n```mermaid\npie\n  \"a\" : 1\n```\n\nafter", presentation: .inline, height: 300) { view in
            view.theme = .github
            view.diagramRenderer = { request, completion in
                requests.append(request)
                DispatchQueue.main.async { completion(picture) }
            }
        }
        #expect(inline.resolvedDiagrams.isEmpty)
        #expect(requests.map(\.source) == ["pie\n  \"a\" : 1"] && requests.first?.theme == .github && requests.first?.dark == false)
        await eventually { inline.resolvedDiagrams == [7] }
        #expect(inline.resolvedDiagrams == [7])
        #expect(inline.markers.isHidden(7) && inline.markers.isHidden(34) && !inline.markers.isHidden(35))
        let storage = inline.textStorage!
        // The picture rides on the closing fence, without the code's box, standing on the baseline of a
        // line of the body's as the page's figure does: the line's room under the baseline is under it.
        #expect((storage.attribute(.mathPicture, at: 32, effectiveRange: nil) as? MathPicture)?.size == NSSize(width: 100, height: 40))
        #expect(storage.attribute(.blockDecoration, at: 7, effectiveRange: nil) == nil)
        layout(inline)
        let layoutManager = inline.layoutManager!
        let body = inline.style.pageLine(for: inline.style.body, lineHeight: inline.style.typography.lineHeight)
        let figure = layoutManager.lineFragmentUsedRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: 32), effectiveRange: nil)
        #expect(abs(figure.height - (40 + body.height - body.baseline)) < 0.001)
        // The caret inside the block reveals the source (the raw look, no decoration) and drops the picture.
        inline.setSelectedRange(NSRange(location: 18, length: 0))
        #expect(inline.revealed == NSRange(location: 7, length: 29))
        #expect(storage.attribute(.mathPicture, at: 32, effectiveRange: nil) == nil)
        #expect(storage.attribute(.blockDecoration, at: 7, effectiveRange: nil) == nil)
        #expect((storage.attribute(.font, at: 18, effectiveRange: nil) as? NSFont) == inline.style.regular)
        #expect((storage.attribute(.foregroundColor, at: 18, effectiveRange: nil) as? NSColor) == inline.style.code)
        #expect(inline.resolvedDiagrams.isEmpty && requests.count == 1)
        // Leaving brings the picture back from the cache.
        inline.setSelectedRange(NSRange(location: 39, length: 0))
        #expect(inline.resolvedDiagrams == [7] && requests.count == 1)
        #expect(storage.attribute(.mathPicture, at: 32, effectiveRange: nil) != nil)
    }

    /// Turning the readable column on or off re-fits pictures to the new text width at once: a wide
    /// picture used to keep the old width until the next edit.
    @Test func readableWidthRefitsPictures() throws {
        try directory.file("wide.png", png(.clear, width: 2000, height: 100))
        let view = editor("intro\n\n![w](wide.png)\n\nafter", presentation: .inline, width: 1400, height: 400, tracksWidth: true) { view in
            view.baseURL = directory.url
            view.readableWidth = false
        }
        func fittedWidth() -> CGFloat? {
            (view.textStorage!.attribute(.mathPicture, at: 7, effectiveRange: nil) as? MathPicture)?.size.width
        }
        let wide = try #require(fittedWidth())
        view.readableWidth = true
        let narrow = try #require(fittedWidth())
        #expect(narrow < wide - 100, "fitted \(wide) before, \(narrow) in the readable column")
        #expect(narrow == 680)
    }

    @Test func drawsMathUnlessTheCaretIsOnItsLine() async throws {
        let picture = MathPicture(image: NSImage.filled(with: .blue, size: NSSize(width: 100, height: 40)), size: NSSize(width: 100, height: 40), baseline: 30)
        var requests: [MathRequest] = []
        // "intro\n" 0–5, "\n" 6, "Say $x^2$ now\n" 7–20 (token 11–15), "\n" 21, "$$\n" 22–24, "y\n" 25–26, "$$" 27–28, "\n" 29, "\n" 30, "after" 31–35.
        let inline = editor("intro\n\nSay $x^2$ now\n\n$$\ny\n$$\n\nafter", presentation: .inline, height: 300) { view in
            view.mathRenderer = { request, completion in
                requests.append(request)
                DispatchQueue.main.async { completion(picture) }
            }
        }
        #expect(inline.resolvedMath.isEmpty)
        #expect(requests.map(\.tex) == ["x^2", "y"] && requests.map(\.display) == [false, true] && requests.first?.fontSize == inline.style.body.pointSize)
        await eventually { inline.resolvedMath.count == 2 }
        #expect(inline.resolvedMath == [11: 11, 22: 27])
        #expect(!inline.markers.isHidden(11) && inline.markers.isHidden(12) && inline.markers.isHidden(15) && !inline.markers.isHidden(16))
        #expect(inline.markers.isHidden(22) && inline.markers.isHidden(25) && !inline.markers.isHidden(27) && inline.markers.isHidden(28) && !inline.markers.isHidden(29))
        let storage = inline.textStorage!
        #expect((storage.attribute(.mathPicture, at: 11, effectiveRange: nil) as? MathPicture)?.size == NSSize(width: 100, height: 40))
        #expect((storage.attribute(.paragraphStyle, at: 27, effectiveRange: nil) as? NSParagraphStyle)?.alignment == .center)
        #expect(storage.attribute(.blockDecoration, at: 25, effectiveRange: nil) == nil)
        layout(inline)
        let layoutManager = inline.layoutManager!
        let anchor = layoutManager.glyphIndexForCharacter(at: 11)
        #expect(layoutManager.propertyForGlyph(at: anchor) == .controlCharacter)
        let line = inline.style.pageLine(for: inline.style.body, lineHeight: inline.style.typography.lineHeight)
        // The formula's line box grows to hold 30 pt above the baseline and 10 below, as the page's
        // line holds a formula; a block of display math is as tall as its formula.
        let box = layoutManager.lineFragmentUsedRect(forGlyphAt: anchor, effectiveRange: nil)
        #expect(abs(box.height - (30 + 10)) < 0.01 && box.height > line.height)
        let block = layoutManager.lineFragmentUsedRect(forGlyphAt: layoutManager.glyphIndexForCharacter(at: 27), effectiveRange: nil)
        #expect(abs(block.height - 40) < 0.01, "block line \(block)")
        // The caret on the formula's line shows its TeX and no picture.
        inline.setSelectedRange(NSRange(location: 9, length: 0))
        #expect(inline.resolvedMath == [22: 27])
        #expect(storage.attribute(.mathPicture, at: 11, effectiveRange: nil) == nil)
        // Inside the block the whole block is source again (the raw look), and the other formula a picture.
        inline.setSelectedRange(NSRange(location: 25, length: 0))
        #expect(inline.revealed == NSRange(location: 22, length: 8) && inline.resolvedMath == [11: 11])
        #expect(storage.attribute(.blockDecoration, at: 25, effectiveRange: nil) == nil)
        #expect((storage.attribute(.font, at: 25, effectiveRange: nil) as? NSFont) == inline.style.regular)
        #expect(storage.attribute(.mathPicture, at: 27, effectiveRange: nil) == nil)
        // Leaving brings both back from the cache.
        inline.setSelectedRange(NSRange(location: 33, length: 0))
        #expect(inline.resolvedMath == [11: 11, 22: 27] && requests.count == 2)
    }

    /// The page's checkbox is drawn left of the task's text, where no character is: a click on it
    /// toggles the `[ ]` it stands for, undoably, and a click on the text beside it does not.
    @Test func clickingATaskBoxTogglesIt() throws {
        // "- [ ] task\n" 0–10, "\n" 11, "end" 12–14.
        let inline = editor("- [ ] task\n\nend", presentation: .inline, caret: 13)
        let layoutManager = inline.layoutManager!
        layout(inline)
        let marker = try #require(inline.textStorage!.attribute(.listMarker, at: 6, effectiveRange: nil) as? ListMarker)
        let glyph = layoutManager.glyphIndexForCharacter(at: 6)
        let fragment = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let box = InlineLayoutManager.taskBox(of: marker, columnLeft: fragment.minX + inline.textContainer!.lineFragmentPadding,
                                              baseline: fragment.minY + layoutManager.location(forGlyphAt: glyph).y, style: inline.style)
        let point = NSPoint(x: box.midX + inline.textContainerOrigin.x, y: box.midY + inline.textContainerOrigin.y)
        #expect(inline.taskBox(at: point) == NSRange(location: 2, length: 3))
        #expect(inline.taskBox(at: NSPoint(x: point.x + 40, y: point.y)) == nil)
        inline.toggle(taskBox: NSRange(location: 2, length: 3))
        #expect(inline.string.hasPrefix("- [x] task"))
        #expect(inline.selectedRange() == NSRange(location: 13, length: 0))
        #expect(inline.undoManager?.canUndo == true)
        inline.undoManager?.undo()
        #expect(inline.string.hasPrefix("- [ ] task"))
        inline.setSelectedRange(NSRange(location: 8, length: 0))
        layout(inline)
        #expect(inline.taskBox(at: point) == nil)
    }

    /// An image that is not next to the document is found in the attachments folder once the search is on.
    @Test func findsImagesInTheAttachmentsFolder() throws {
        try directory.file("attachments/file.png", png(.blue, width: 30, height: 10))
        let inline = editor("![a](file.png)\n\nend", presentation: .inline, caret: 18) { view in
            view.baseURL = directory.url
        }
        func picture() -> NSSize? { (inline.textStorage!.attribute(.mathPicture, at: 0, effectiveRange: nil) as? MathPicture)?.size }
        #expect(picture() == nil)
        inline.attachmentSearch = AttachmentSearch(searchesParents: false)
        layout(inline)
        #expect(inline.markers.isHidden(1) && picture() == NSSize(width: 30, height: 10))
        inline.attachmentSearch = .direct
        layout(inline)
        #expect(picture() == nil)
    }

    /// A paragraph's picture stays under it while the caret is on its line, the source above it: it used
    /// to go, and to come back when the caret left, so ↑ and ↓ through a note's screenshots moved
    /// everything below by their height. A file's picture is there even when the pictures are looked up
    /// again with the caret on its line (another attachments folder): reading a file asks nothing of the web.
    @Test func aPictureStaysWhileTheCaretIsOnItsLine() throws {
        try directory.file("shot.png", png(.blue, width: 300, height: 200))
        // "intro" 0–4, the image 7–23 and its line break 24, "after" 26–30.
        let inline = editor("intro\n\n![shot](shot.png)\n\nafter", presentation: .inline, caret: 28, height: 400) { view in
            view.baseURL = directory.url
        }
        let storage = inline.textStorage!
        /// The picture in the text, on the image's first character, or under its revealed source.
        func inText() -> NSSize? { (storage.attribute(.mathPicture, at: 7, effectiveRange: nil) as? MathPicture)?.size }
        func below() -> NSSize? { (storage.attribute(.inlineImage, at: 24, effectiveRange: nil) as? InlineImage)?.size }
        func height() -> CGFloat {
            layout(inline)
            return inline.layoutManager!.usedRect(for: inline.textContainer!).height
        }
        #expect(inText() == NSSize(width: 300, height: 200) && below() == nil)
        let rendered = height()
        inline.setSelectedRange(NSRange(location: 9, length: 0))
        #expect(inline.revealed == NSRange(location: 7, length: 18))
        #expect((storage.attribute(.font, at: 9, effectiveRange: nil) as? NSFont) == inline.style.regular)
        #expect(below() == NSSize(width: 300, height: 200) && inText() == nil)
        // The source's line above the picture is all that comes on top.
        #expect(abs(height() - rendered) < 32, "the text went from \(rendered) to \(height()) points")
        inline.attachmentSearch = AttachmentSearch(searchesParents: false)
        #expect(below() == NSSize(width: 300, height: 200))
        inline.setSelectedRange(NSRange(location: 2, length: 0))
        #expect(inText() == NSSize(width: 300, height: 200) && below() == nil)
        #expect(inline.resolvedImages == [7])
    }

    /// The paragraph the caret is in asks for no picture: a destination being typed is not fetched
    /// letter by letter. The picture it had goes with the destination and the new one comes when the
    /// caret leaves.
    @Test func aDestinationBeingTypedIsNotFetched() async {
        let picture = NSImage.filled(with: .red, size: NSSize(width: 20, height: 10))
        let delegate = RestylingDelegate()
        var requested: [String] = []
        let text = "![r](https://example.com/a.png)\n\nend"
        let inline = editor(text, presentation: .inline, caret: (text as NSString).length) { view in
            view.delegate = delegate
            view.loadsRemoteImages = true
            view.remoteImageLoader = { url, completion in
                requested.append(url.absoluteString)
                DispatchQueue.main.async { completion(picture) }
            }
        }
        await eventually { inline.resolvedImages == [0] }
        #expect(inline.resolvedImages == [0] && requested == ["https://example.com/a.png"])
        inline.setSelectedRange(NSRange(location: 26, length: 0))
        // The caret's paragraph keeps the picture it has, under its source.
        #expect(inline.textStorage!.attribute(.inlineImage, at: 31, effectiveRange: nil) != nil)
        inline.insertText("b", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(inline.textStorage!.attribute(.inlineImage, at: 32, effectiveRange: nil) == nil)
        #expect(inline.resolvedImages.isEmpty && requested.count == 1)
        inline.setSelectedRange(NSRange(location: (inline.string as NSString).length, length: 0))
        #expect(requested == ["https://example.com/a.png", "https://example.com/ab.png"])
        await eventually { inline.resolvedImages == [0] }
        #expect(inline.resolvedImages == [0])
    }

    /// Live Preview's text sits where the theme's page has it: the page's padding in a narrow view, the
    /// page's column centered in a wide one, with the page's room above; the other looks keep 16 points.
    @Test func textSitsInThePagesColumn() {
        let inline = editor(sample, presentation: .inline, caret: 32, tracksWidth: true)
        let padding = inline.textContainer!.lineFragmentPadding
        #expect(inline.textContainerInset == NSSize(width: 16 - padding, height: 16))
        inline.setFrameSize(NSSize(width: 1000, height: 200))
        #expect(inline.textContainerInset == NSSize(width: 160 - padding, height: 32))
        #expect(inline.textContainer!.size.width == 680 + 2 * padding)
        inline.theme = .github
        #expect(inline.textContainerInset.width == 110 - padding)
        inline.readableWidth = false
        #expect(inline.textContainerInset == NSSize(width: 16, height: 16))
        inline.readableWidth = true
        #expect(inline.textContainerInset.width == 110 - padding)
        inline.presentation = .source
        #expect(inline.textContainerInset == NSSize(width: 16, height: 16))
    }

    /// A table is the page's own, drawn by WebKit for the width its text has; the picture stands for
    /// all of its lines, and the caret inside shows them as source.
    @Test func tablesAreDrawnAsPictures() async throws {
        let picture = NSImage.filled(with: .blue, size: NSSize(width: 120, height: 73))
        var requests: [DiagramRequest] = []
        // "intro\n\n" 0–6, "| a | b |\n" 7–16, "|---|---|\n" 17–26, "| 1 | 2 |\n" 27–36, "\n" 37, "end" 38–40.
        let text = "intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nend"
        let inline = editor(text, presentation: .inline, caret: 2) { view in
            view.diagramRenderer = { request, completion in
                requests.append(request)
                completion(picture)
            }
        }
        await eventually { inline.resolvedTables == [7] }
        #expect(inline.resolvedTables == [7])
        #expect(requests.map(\.kind) == [.table] && requests.first?.source == "| a | b |\n|---|---|\n| 1 | 2 |")
        #expect(requests.first?.width == (inline.textContainer!.size.width - 2 * inline.textContainer!.lineFragmentPadding).rounded(.down))
        // The picture rides on the last row's first character; everything else of the table is hidden.
        #expect((inline.textStorage!.attribute(.mathPicture, at: 27, effectiveRange: nil) as? MathPicture)?.size == NSSize(width: 120, height: 73))
        #expect(inline.markers.isHidden(7) && inline.markers.isHidden(16) && inline.markers.isHidden(28) && !inline.markers.isHidden(36))
        layout(inline)
        let anchor = inline.layoutManager!.glyphIndexForCharacter(at: 27)
        #expect(inline.layoutManager!.lineFragmentUsedRect(forGlyphAt: anchor, effectiveRange: nil).height == 73)
        inline.setSelectedRange(NSRange(location: 20, length: 0))
        #expect(inline.revealed == NSRange(location: 7, length: 30) && inline.resolvedTables.isEmpty)
        #expect(inline.textStorage!.attribute(.mathPicture, at: 27, effectiveRange: nil) == nil)
    }

    /// A wheel event at `point` of `view`, its phase and deltas as Quartz has them (began 1, changed 2,
    /// ended 4, fingers at rest 128; nil for a wheel that clicks). An event made this way has no window
    /// and carries screen coordinates, which the view reads as its window's.
    private func wheel(at point: NSPoint, of view: NSView, dx: Int32, dy: Int32, phase: Int64?) throws -> NSEvent {
        let inWindow = view.convert(point, to: nil)
        let quartz = try #require(CGEvent(scrollWheelEvent2Source: nil, units: phase == nil ? .line : .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        quartz.location = CGPoint(x: inWindow.x, y: NSScreen.screens[0].frame.height - inWindow.y)
        if let phase {
            quartz.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            quartz.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        }
        return try #require(NSEvent(cgEvent: quartz))
    }

    /// A table too wide for the column is seen through the column's width at its own size and scrolls
    /// sideways under the pointer, as it does in its box on the page, no further than its ends. A
    /// gesture that starts up or down is the document's, whichever way it turns, and so is one that
    /// starts elsewhere. (The table's picture ended at the column's edge, and nothing moved it.)
    @Test func aTableTooWideForTheColumnScrollsSideways() async throws {
        var drawn: NSImage?
        // "intro\n\n" 0–6, "| a | b |\n" 7–16, "|---|---|\n" 17–26, "| 1 | 2 |\n" 27–36, "\n" 37, "end" 38–40.
        let editor = EditorWindow("intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nend", width: 600, height: 400) { view in
            view.diagramRenderer = { request, completion in
                // As the stage draws a table too wide for its room: whole, here 500 points wider.
                let image = NSImage.filled(with: .blue, size: NSSize(width: request.width + 500, height: 80))
                drawn = image
                completion(image)
            }
        }
        defer { editor.close() }
        let view = editor.textView
        await eventually { view.resolvedTables == [7] }
        let image = try #require(drawn)
        let room = image.size.width - 500
        let picture = try #require(view.textStorage?.attribute(.mathPicture, at: 27, effectiveRange: nil) as? MathPicture)
        #expect(picture.size == image.size && picture.advance == room && picture.sideways?.visible == room)
        let layout = try #require(view.layoutManager as? InlineLayoutManager)
        layout.ensureLayout(for: view.textContainer!)
        let anchor = layout.glyphIndexForCharacter(at: 27)
        let fragment = layout.lineFragmentRect(forGlyphAt: anchor, effectiveRange: nil)
        let over = NSPoint(x: view.textContainerOrigin.x + fragment.minX + layout.location(forGlyphAt: anchor).x + 40, y: view.textContainerOrigin.y + fragment.midY)
        #expect(view.sidewaysPicture(at: over)?.window.width == room)
        // Fingers at rest over the table, then to the left.
        #expect(try view.scrollsTable(with: wheel(at: over, of: view, dx: 0, dy: 0, phase: 128)))
        #expect(try view.scrollsTable(with: wheel(at: over, of: view, dx: -10, dy: 2, phase: 1)))
        #expect(try view.scrollsTable(with: wheel(at: over, of: view, dx: -200, dy: 0, phase: 2)))
        #expect(layout.offset(of: image) == 210)
        #expect(try view.scrollsTable(with: wheel(at: over, of: view, dx: -1000, dy: 0, phase: 2)))
        #expect(layout.offset(of: image) == 500)
        #expect(try view.scrollsTable(with: wheel(at: over, of: view, dx: 0, dy: 0, phase: 4)))
        // Down, and then sideways after all: the document's gesture.
        #expect(try !view.scrollsTable(with: wheel(at: over, of: view, dx: 3, dy: -40, phase: 1)))
        #expect(try !view.scrollsTable(with: wheel(at: over, of: view, dx: 300, dy: 0, phase: 2)))
        // Sideways over a paragraph.
        let elsewhere = NSPoint(x: over.x, y: view.textContainerOrigin.y + layout.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil).midY)
        #expect(try !view.scrollsTable(with: wheel(at: elsewhere, of: view, dx: -50, dy: 0, phase: 1)))
        #expect(layout.offset(of: image) == 500)
        // A wheel that clicks, turned sideways (Shift), goes back by steps.
        #expect(try view.scrollsTable(with: wheel(at: over, of: view, dx: 2, dy: 0, phase: nil)))
        #expect(layout.offset(of: image) < 500 && layout.offset(of: image) > 0)
        #expect(try !view.scrollsTable(with: wheel(at: over, of: view, dx: 0, dy: 2, phase: nil)))
    }

    /// The room a wide table has in `view` and the column its text keeps, as the page has them.
    private func rooms(of view: ThemedTextView) -> (column: InlineLayout.Column, wide: InlineLayout.WideRoom) {
        (InlineLayout.column(viewWidth: view.bounds.width, typography: view.theme.typography, scale: 1),
         InlineLayout.wideRoom(viewWidth: view.bounds.width, typography: view.theme.typography, scale: 1))
    }

    /// Where the picture on the character at `anchor` begins and how wide it shows, in `view`'s coordinates.
    private func extent(ofPictureAt anchor: Int, in view: ThemedTextView) throws -> (x: CGFloat, width: CGFloat, middle: CGFloat) {
        let layout = try #require(view.layoutManager as? InlineLayoutManager)
        layout.ensureLayout(for: view.textContainer!)
        let picture = try #require(view.textStorage?.attribute(.mathPicture, at: anchor, effectiveRange: nil) as? MathPicture)
        let glyph = layout.glyphIndexForCharacter(at: anchor)
        let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let x = view.textContainerOrigin.x + fragment.minX + layout.location(forGlyphAt: glyph).x - (picture.breakout?.lead ?? 0)
        return (x, picture.shownWidth, view.textContainerOrigin.y + fragment.minY + layout.location(forGlyphAt: glyph).y - picture.size.height / 2)
    }

    /// With wide tables taking the window's width, a table that has the column to itself is asked
    /// for at the room the window gives it, and its picture, wider than the column, stands past its
    /// line on the column's middle, where the page sets it: its anchor takes the line and no more, the
    /// text keeps its column, and the picture is drawn where no line reaches, beyond the text
    /// container. (Such a table ended at the column's edge and scrolled sideways there, however wide
    /// the window was.)
    @Test func aTableTooWideForTheColumnTakesTheWindowsWidth() async throws {
        var asked: [CGFloat] = []
        // "intro\n\n" 0–6, "| a | b |\n" 7–16, "|---|---|\n" 17–26, "| 1 | 2 |\n" 27–36, "\n" 37, "end" 38–40.
        let editor = EditorWindow("intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nend", width: 1400, height: 400) { view in
            view.widensTables = true
            view.diagramRenderer = { request, completion in
                asked.append(request.width)
                // As the stage draws a table that fits the room it has: here 1,000 points wide.
                completion(NSImage.filled(with: .blue, size: NSSize(width: 1000, height: 80)))
            }
        }
        defer { editor.close() }
        let view = editor.textView
        await eventually { view.resolvedTables == [7] && !asked.isEmpty }
        let (column, wide) = rooms(of: view)
        try #require(wide.width > 1000 && column.width < 1000, "the view is \(view.bounds.width) wide")
        #expect(asked.last == floor(wide.width), "the table was asked for at \(asked)")
        let picture = try #require(view.textStorage?.attribute(.mathPicture, at: 27, effectiveRange: nil) as? MathPicture)
        let lead = InlineLayout.lead(ofTable: 1000, column: floor(column.width), in: wide, scale: 1)
        #expect(picture.size.width == 1000 && picture.sideways == nil && picture.advance == floor(column.width))
        #expect(picture.breakout == MathPicture.Breakout(room: floor(column.width), lead: lead) && lead > 0)
        // The text is where it was: a paragraph's line starts at the column and is as wide.
        let layout = try #require(view.layoutManager)
        let line = layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: 38), effectiveRange: nil)
        let padding = view.textContainer!.lineFragmentPadding
        #expect(abs(view.textContainerOrigin.x + line.minX + padding - column.x) < 0.01 && abs(line.width - 2 * padding - column.width) < 0.01)
        // And the picture is on the column's middle, drawn on both sides of the column.
        let table = try extent(ofPictureAt: 27, in: view)
        #expect(abs(table.x - (column.x - lead)) < 0.01 && abs(table.x + 500 - (column.x + column.width / 2)) <= 1)
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let pixels = CGFloat(rep.pixelsWide) / view.bounds.width
        // The view's bitmap is in the screen's colors: blue is what is far more blue than red or green.
        func isBlue(at x: CGFloat) -> Bool {
            let color = rep.colorAt(x: Int(x * pixels), y: Int(table.middle * pixels))?.usingColorSpace(.sRGB)
            return color.map { $0.blueComponent > 0.7 && $0.redComponent < 0.45 && $0.greenComponent < 0.45 } ?? false
        }
        #expect(isBlue(at: table.x + 20) && isBlue(at: column.x + 20) && isBlue(at: table.x + 980), "the table is not drawn past the column")
        #expect(!isBlue(at: table.x - 20) && !isBlue(at: table.x + 1020))
    }

    /// A table too wide even for the window is seen through the room the window gives it, from the
    /// window's one margin to the other, and scrolls sideways there, under the pointer wherever it is
    /// over the table, beside the column too.
    @Test func aTableTooWideForTheWindowScrollsInTheWindowsWidth() async throws {
        var drawn: NSImage?
        let editor = EditorWindow("intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nend", width: 1400, height: 400) { view in
            view.widensTables = true
            view.diagramRenderer = { request, completion in
                // As the stage draws a table too wide for its room: whole, here 500 points wider.
                let image = NSImage.filled(with: .blue, size: NSSize(width: request.width + 500, height: 80))
                drawn = image
                completion(image)
            }
        }
        defer { editor.close() }
        let view = editor.textView
        await eventually { view.resolvedTables == [7] && drawn != nil }
        let image = try #require(drawn)
        let (column, wide) = rooms(of: view)
        let picture = try #require(view.textStorage?.attribute(.mathPicture, at: 27, effectiveRange: nil) as? MathPicture)
        #expect(picture.size == image.size && picture.sideways?.visible == floor(wide.width) && picture.advance == floor(column.width))
        #expect(picture.breakout?.lead == wide.lead)
        let table = try extent(ofPictureAt: 27, in: view)
        let beside = NSPoint(x: table.x + 30, y: table.middle)
        try #require(beside.x < column.x)
        let found = try #require(view.sidewaysPicture(at: beside))
        #expect(found.window.width == floor(wide.width) && abs(found.window.minX - (column.x - wide.lead)) < 0.01)
        #expect(try view.scrollsTable(with: wheel(at: beside, of: view, dx: -10, dy: 2, phase: 1)))
        #expect(try view.scrollsTable(with: wheel(at: beside, of: view, dx: -1000, dy: 0, phase: 2)))
        #expect((view.layoutManager as? InlineLayoutManager)?.offset(of: image) == 500)
    }

    /// Only a table that has the column to itself takes more than its line: one inside a quote keeps
    /// to its paragraph, as on the page, and is asked for at that width.
    @Test func aTableInAQuoteKeepsToItsParagraph() async throws {
        var asked: [CGFloat] = []
        let text = "intro\n\n> | a | b |\n> |---|---|\n> | 1 | 2 |\n\nend"
        let editor = EditorWindow(text, width: 1400, height: 400) { view in
            view.widensTables = true
            view.diagramRenderer = { request, completion in
                asked.append(request.width)
                completion(NSImage.filled(with: .blue, size: NSSize(width: request.width, height: 80)))
            }
        }
        defer { editor.close() }
        let view = editor.textView
        await eventually { !view.resolvedTables.isEmpty && !asked.isEmpty }
        let column = rooms(of: view).column
        let width = try #require(asked.last)
        #expect(width < column.width, "the quoted table was asked for at \(width), the column is \(column.width) wide")
        // The picture rides on a character of the table's last line.
        var found: MathPicture?
        view.textStorage?.enumerateAttribute(.mathPicture, in: (text as NSString).range(of: "> | 1 | 2 |"), options: []) { value, _, _ in
            found = found ?? (value as? MathPicture)
        }
        let picture = try #require(found)
        #expect(picture.breakout == nil && picture.advance == width)
    }

    /// A table drawn narrower than the room it was asked for wraps nothing: when the room changes,
    /// as it does with every width of the window once tables take it, its picture stays and nothing
    /// is asked. One that filled its room is drawn for the new one. (Every table of a text would be
    /// drawn again at each width.)
    @Test func aTableThatWrapsNothingKeepsItsPictureAtAnotherWidth() async throws {
        var requests: [DiagramRequest] = []
        let text = "intro\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\nmiddle\n\n| c | d |\n|---|---|\n| 3 | 4 |\n\nafter"
        let editor = EditorWindow(text, width: 1400, height: 400) { view in
            view.widensTables = true
            view.diagramRenderer = { request, completion in
                requests.append(request)
                // The first table is 200 points wide whatever room it has; the second fills its room.
                completion(NSImage.filled(with: .blue, size: NSSize(width: request.source.contains("| a |") ? 200 : request.width, height: 60)))
            }
        }
        defer { editor.close() }
        let view = editor.textView
        let anchors = ["| 1 | 2 |", "| 3 | 4 |"].map { (text as NSString).range(of: $0).location }
        func shown(_ index: Int) -> MathPicture? { view.textStorage?.attribute(.mathPicture, at: anchors[index], effectiveRange: nil) as? MathPicture }
        await eventually { requests.count == 2 && view.resolvedTables.count == 2 }
        let first = try #require(shown(0)?.image)
        let second = try #require(shown(1)?.image)
        try #require(requests.count == 2 && second.size.width > 1000)
        editor.window.setContentSize(NSSize(width: 1200, height: 400))
        await eventually { requests.count > 2 && shown(1)?.image !== second }
        #expect(requests.count == 3 && requests.last?.source.contains("| c |") == true, "asked again for \(requests.dropFirst(2).map(\.source))")
        #expect(shown(0)?.image === first && shown(1)?.image.size.width == requests.last?.width)
    }

    /// A click on a rendered link follows it, as on the page, and leaves the caret where it is; a link
    /// into the document finds its heading, or its footnote.
    @Test func clickingALinkFollowsIt() {
        let inline = editor("[text](https://example.com) after[^n]\n\n## Far heading\n\n[^n]: note", presentation: .inline, caret: 30)
        var opened: [URL] = []
        inline.opensLink = { opened.append($0) }
        inline.clicked(onLink: "https://example.com", at: 3)
        #expect(opened == [URL(string: "https://example.com")!])
        #expect(inline.selectedRange() == NSRange(location: 30, length: 0))
        #expect(inline.line(ofAnchor: "far-heading") == 2 && inline.line(ofAnchor: "fn-n") == 4 && inline.line(ofAnchor: "fnref-n") == 0)
        #expect(inline.line(ofAnchor: "nowhere") == nil)
        inline.clicked(onLink: "#far-heading", at: 3)
        #expect(opened.count == 1)
    }

    /// The pointer over a rendered link says where a click would go, whatever the link's text says: a
    /// click follows a link in Live Preview. Off the link it says nothing, and neither does the caret's
    /// own line, which is source.
    @Test func thePointerOverALinkSaysWhereItLeads() throws {
        let text = "[your bank](https://evil.example/login) and [a note](other.md) and [here](#far) or [apple.com](https://аpple.com/id)\n\nplain text\n"
        let source = text as NSString
        let inline = editor(text, presentation: .inline, caret: source.length, width: 700) {
            $0.baseURL = URL(fileURLWithPath: "/tmp/uncial-notes", isDirectory: true)
        }
        let layoutManager = try #require(inline.layoutManager)
        func point(in word: String, offset: Int = 1) -> NSPoint {
            let glyph = layoutManager.glyphIndexForCharacter(at: source.range(of: word).location + offset)
            let rect = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: inline.textContainer!)
            return NSPoint(x: rect.midX + inline.textContainerOrigin.x, y: rect.midY + inline.textContainerOrigin.y)
        }
        #expect(inline.linkTarget(at: point(in: "your bank")) == "https://evil.example/login")
        #expect(inline.linkTarget(at: point(in: "a note")) == "/tmp/uncial-notes/other.md")
        #expect(inline.linkTarget(at: point(in: "here")) == "#far")
        // A host spelled with a look-alike letter (a Cyrillic а) is named in its ASCII form.
        #expect(inline.linkTarget(at: point(in: "apple.com")) == "https://xn--pple-43d.com/id")
        #expect(inline.linkTarget(at: point(in: " and ", offset: 2)) == nil)
        #expect(inline.linkTarget(at: point(in: "plain")) == nil)
        #expect(inline.linkTarget(at: NSPoint(x: 690, y: 190)) == nil)
        inline.setSelectedRange(NSRange(location: 3, length: 0))
        layoutManager.ensureLayout(for: inline.textContainer!)
        #expect(inline.linkTarget(at: point(in: "your bank")) == nil)
        // The source look has no links to follow.
        let raw = editor(text, presentation: .source, caret: source.length, width: 700)
        #expect(raw.linkTarget(at: NSPoint(x: 60, y: 10)) == nil)
    }

    /// With line numbers Live Preview has no gutter of its own: the numbers stand where the page has
    /// them, in the text's left margin, and the lines start where the page's do, its gutter's 4.5 em in.
    @Test func lineNumbersStandInThePagesMargin() throws {
        let scrollView = MarkdownTextView.makeScrollView()
        scrollView.frame = NSRect(x: 0, y: 0, width: 900, height: 400)
        let view = try #require(scrollView.documentView as? ThemedTextView)
        view.theme = .github
        view.string = "# Title\n\ntext"
        view.setSelectedRange(NSRange(location: 0, length: 0))
        view.showsLineNumbers = true
        scrollView.tile()
        #expect(scrollView.rulersVisible)
        view.presentation = .inline
        scrollView.tile()
        #expect(!scrollView.rulersVisible)
        view.layoutManager?.ensureLayout(for: view.textContainer!)
        let column = InlineLayout.column(viewWidth: view.bounds.width, typography: Theme.github.typography, scale: 1, lineNumbers: true)
        let glyph = view.layoutManager!.glyphIndexForCharacter(at: 9)
        let fragment = view.layoutManager!.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let left = view.textContainerOrigin.x + fragment.minX + view.textContainer!.lineFragmentPadding
        #expect(abs(left - column.x) < 0.01 && abs(fragment.width - 2 * view.textContainer!.lineFragmentPadding - column.width) < 0.01)
        #expect(view.textStorage?.attribute(.lineNumber, at: 9, effectiveRange: nil) as? LineNumber == LineNumber(3))
        view.showsLineNumbers = false
        #expect(view.textStorage?.attribute(.lineNumber, at: 9, effectiveRange: nil) == nil && (view.textContainer as? PageTextContainer)?.leading == 0)
    }
}
