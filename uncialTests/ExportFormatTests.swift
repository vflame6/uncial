import AppKit
import Testing
import UniformTypeIdentifiers
@testable import Uncial

@MainActor
@Suite struct ExportFormatTests {
    @Test func namesTakeTheFormatsExtension() {
        #expect(ExportFormat.pdf.fileName(for: "note.md") == "note.pdf")
        #expect(ExportFormat.html.fileName(for: "Note.MARKDOWN") == "Note.html")
        #expect(ExportFormat.html.fileName(for: "note.pdf") == "note.html")
        #expect(ExportFormat.pdf.fileName(for: "v1.2") == "v1.2.pdf")
        #expect(ExportFormat.pdf.fileName(for: "") == "Untitled.pdf")
        #expect(ExportFormat.pdf.contentType == .pdf && ExportFormat.html.contentType == .html)
    }

    /// The Format popup switches the name's extension and the one type the panel allows.
    @Test func panelFollowsTheFormat() {
        let export = ExportPanel(format: .pdf, documentName: "note.md", directory: nil)
        #expect(export.panel.nameFieldStringValue == "note.pdf")
        #expect(export.panel.allowedContentTypes == [.pdf])
        export.select(.html)
        #expect(export.format == .html)
        #expect(export.panel.nameFieldStringValue == "note.html")
        #expect(export.panel.allowedContentTypes == [.html])
    }

    private func labels(in view: NSView?) -> [String] {
        guard let view else { return [] }
        return ((view as? NSTextField).map { [$0.stringValue] } ?? []) + view.subviews.flatMap { labels(in: $0) }
    }

    /// Pictures the document shows from outside its folder are named in the panel, with a box to
    /// include them that starts unchecked: they go out only when the reader checks it. A document
    /// without any gets the plain panel.
    @Test func panelAsksAboutPicturesFromOutsideTheFolder() throws {
        let plain = ExportPanel(format: .pdf, documentName: "note.md", directory: nil)
        #expect(plain.includeOutsideImages == nil && !plain.includesOutsideImages)
        #expect(labels(in: plain.panel.accessoryView) == ["Format:"])

        let images = [URL(fileURLWithPath: NSHomeDirectory() + "/Pictures/scan.png"), URL(fileURLWithPath: "/tmp/other.jpg")]
        let asking = ExportPanel(format: .html, documentName: "note.md", directory: nil, outsideImages: images)
        let box = try #require(asking.includeOutsideImages)
        #expect(box.title == "Include these pictures" && box.state == .off && !asking.includesOutsideImages)
        let texts = labels(in: asking.panel.accessoryView).joined(separator: "\n")
        #expect(texts.contains("“note.md” shows 2 pictures from outside its folder."))
        #expect(texts.contains("~/Pictures/scan.png\n/tmp/other.jpg"))
        box.performClick(nil)
        #expect(asking.includesOutsideImages)
        #expect(asking.panel.nameFieldStringValue == "note.html")
        #expect(ExportPanel(format: .pdf, documentName: "n.md", directory: nil, outsideImages: [images[0]]).includeOutsideImages?.title == "Include this picture")
    }

    /// What is said about them: how many, in which document, and which files, the home folder as `~`
    /// and a long list cut short.
    @Test func outsidePicturesAreNamed() {
        #expect(OutsideImages.message(count: 1, documentName: "a.md") == "“a.md” shows 1 picture from outside its folder.")
        #expect(OutsideImages.message(count: 3, documentName: "a.md") == "“a.md” shows 3 pictures from outside its folder.")
        let images = (1...9).map { URL(fileURLWithPath: "/Users/me/Pictures/\($0).png") }
        #expect(OutsideImages.listing(Array(images.prefix(2)), home: "/Users/me") == "~/Pictures/1.png\n~/Pictures/2.png")
        let long = OutsideImages.listing(images, limit: 3, home: "/Users/me").components(separatedBy: "\n")
        #expect(long == ["~/Pictures/1.png", "~/Pictures/2.png", "~/Pictures/3.png", "and 6 more"])
    }
}
