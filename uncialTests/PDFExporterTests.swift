import AppKit
import PDFKit
import Testing
import UncialCore
import WebKit
@testable import Uncial

@MainActor
@Suite(.serialized) struct PDFExporterTests {
    private let directory = TemporaryDirectory()
    private var folder: URL { directory.url }

    /// A long note prints on several pages of the default paper, each numbered in its bottom margin,
    /// with its text selectable, its links live and its title and creator set.
    @Test func printsNumberedPagesWithTextAndLinks() async throws {
        let paragraphs = (1...80).map { "Paragraph \($0) runs long enough to fill a line and a half of a printed page, so the note needs several pages." }
        let markdown = "# Long note\n\nSee [the site](https://example.com/page).\n\n" + paragraphs.joined(separator: "\n\n")
        let html = MarkdownRenderer().renderExport(markdown, title: "Long note", remoteContent: false, appearance: .light)
        let url = folder.appendingPathComponent("long.pdf")
        try await PDFExporter().write(html: html, title: "Long note", remoteContent: false, to: url)

        let document = try #require(PDFDocument(url: url))
        #expect(document.pageCount > 1)
        #expect(document.page(at: 0)?.bounds(for: .mediaBox).size == NSPrintInfo.shared.paperSize)
        for index in 0..<document.pageCount {
            let text = document.page(at: index)?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            #expect(text.hasSuffix("\(index + 1)"), "page \(index + 1) ends with “\(text.suffix(30))”")
        }
        #expect(document.string?.contains("Paragraph 80 runs long") == true)
        let links = (0..<document.pageCount).flatMap { document.page(at: $0)?.annotations ?? [] }
            .compactMap { $0.url ?? ($0.action as? PDFActionURL)?.url }
        #expect(links.contains(URL(string: "https://example.com/page")!))
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "Long note")
        #expect(document.documentAttributes?[PDFDocumentAttribute.creatorAttribute] as? String == "Uncial")
    }

    /// Before printing, folded callouts open, and a heading goes with the code block or picture after
    /// it, not with a paragraph.
    @Test func preparationKeepsHeadingsWithTheirBlocks() async throws {
        let body = """
        <h2>Code</h2><pre><code>let x = 1</code></pre>
        <h2>Text</h2><p>Words</p>
        <h2>Picture</h2><p><img src="data:image/gif;base64,R0lGODlhAQABAAAAACw="></p>
        <details class="callout" data-callout="note"><summary class="callout-title">Folded</summary><div class="callout-content"><p>Inside</p></div></details>
        """
        try await withWebPage(HTMLDocument.wrap(body: body, title: "t")) { webView in
            let kept = try await webView.evaluateJavaScript(PDFExporter.preparation) as? Int
            #expect(kept == 2)
            let shape = try await webView.evaluateJavaScript("""
            [...document.querySelectorAll('.print-keep')].map(k => [...k.children].map(c => c.tagName).join('+')).join(',')
              + '|' + document.querySelector('details').open
            """) as? String
            #expect(shape == "H2+PRE,H2+P|true")
        }
    }

    /// With remote content off the print view loads nothing from the web, even from a page nothing sanitized.
    @Test func staysOffTheWebWithRemoteContentOff() async throws {
        let listener = try LoopbackListener()
        await listener.start()
        defer { listener.stop() }
        let html = HTMLDocument.wrap(body: "<p>Words</p><img src=\"http://127.0.0.1:\(listener.port)/a.png\">", title: "t")
        try await PDFExporter(loadBudget: .seconds(2)).write(html: html, title: "t", remoteContent: false, to: folder.appendingPathComponent("off.pdf"))
        #expect(listener.connections == 0)
        try await PDFExporter(loadBudget: .seconds(2)).write(html: html, title: "t", remoteContent: true, to: folder.appendingPathComponent("on.pdf"))
        #expect(listener.connections > 0)
    }

    /// The print view reads no file from the disk on a page's word: a picture comes onto the paper only
    /// as the data the app embedded (`ImageInliner`, which holds an export to the document's own
    /// pictures). A `file:` URL or a path, quoted or not, loads nothing.
    @Test func thePrintViewReadsNoFileThePageNames() async throws {
        let rep = bitmap(width: 64, height: 64, background: .magenta) { _ in }
        let png = try #require(rep.representation(using: .png, properties: [:]))
        let secret = try directory.file("pictures/secret.png", png)
        func magentaPixels(_ body: String, as name: String) async throws -> Int {
            let url = folder.appendingPathComponent(name)
            try await PDFExporter(loadBudget: .seconds(2)).write(html: HTMLDocument.wrap(body: body, title: "t"), title: "t", remoteContent: false, to: url)
            let page = try #require(PDFDocument(url: url)?.page(at: 0))
            let image = try #require(page.thumbnail(of: NSSize(width: 306, height: 396), for: .mediaBox).tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)))
            var count = 0
            for y in stride(from: 0, to: image.pixelsHigh, by: 2) {
                for x in stride(from: 0, to: image.pixelsWide, by: 2) {
                    guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                    if color.redComponent > 0.8, color.blueComponent > 0.8, color.greenComponent < 0.3 { count += 1 }
                }
            }
            return count
        }
        let size = "width=\"200\" height=\"200\""
        let named = "<p>Words</p><img src=\"\(secret.absoluteString)\" \(size)><img src=\(secret.absoluteString) \(size)><img src=\"\(secret.path)\" \(size)>"
            + "<div style=\"width: 200px; height: 200px; background-image: url('\(secret.absoluteString)')\"></div>"
        #expect(try await magentaPixels(named, as: "named.pdf") == 0)
        // The same picture as embedded data is on the paper: the count above is not zero for want of looking.
        let embedded = "<p>Words</p><img src=\"data:image/png;base64,\(png.base64EncodedString())\" \(size)>"
        #expect(try await magentaPixels(embedded, as: "embedded.pdf") > 500)
    }

    /// A picture that never arrives holds the print for the load budget only.
    @Test func aStalledPictureHoldsThePrintOnlyForTheBudget() async throws {
        let server = try LoopbackHTTPServer(routes: ["/slow.png": .stall(contentType: "image/png", bytes: Data())])
        await server.start()
        defer { server.stop() }
        let html = HTMLDocument.wrap(body: "<p>Still printed</p><img src=\"\(server.url("/slow.png").absoluteString)\">", title: "t")
        let url = folder.appendingPathComponent("stalled.pdf")
        let started = ContinuousClock.now
        try await PDFExporter(loadBudget: .seconds(1)).write(html: html, title: "t", remoteContent: true, to: url)
        let elapsed = ContinuousClock.now - started
        #expect(elapsed >= .seconds(1), "printed after \(elapsed), before the budget ran out")
        #expect(elapsed < .seconds(10))
        #expect(PDFDocument(url: url)?.string?.contains("Still printed") == true)
    }

    /// A refresh in the document cannot replace the page before it prints.
    @Test func aRefreshDoesNotReplaceThePage() async throws {
        let html = HTMLDocument.wrap(body: "<meta http-equiv=\"refresh\" content=\"0; url=https://example.com/\"><p>Original words</p>", title: "t")
        let url = folder.appendingPathComponent("refresh.pdf")
        try await PDFExporter(loadBudget: .seconds(2)).write(html: html, title: "t", remoteContent: true, to: url)
        #expect(PDFDocument(url: url)?.string?.contains("Original words") == true)
    }

    @Test func replacesAFileThatIsThere() async throws {
        let url = folder.appendingPathComponent("again.pdf")
        try Data("old".utf8).write(to: url)
        try await PDFExporter().write(html: HTMLDocument.wrap(body: "<p>New words</p>", title: "t"), title: "t", remoteContent: false, to: url)
        #expect(PDFDocument(url: url)?.string?.contains("New words") == true)
    }
}
