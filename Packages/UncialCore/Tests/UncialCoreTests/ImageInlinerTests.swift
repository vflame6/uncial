import Foundation
import Testing
@testable import UncialCore

@Suite struct ImageInlinerTests {
    private static let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==")!
    private static let svg = "<svg xmlns=\"http://www.w3.org/2000/svg\"/>"
    private let directory = TemporaryDirectory()

    /// A document with `img/dot.png` and `img/my icon.svg` next to it.
    private func document() throws -> URL {
        try directory.file("img/dot.png", Self.png)
        try directory.file("img/my icon.svg", Self.svg)
        return directory.url("README.md")
    }

    @Test func inlinesRelativeImages() throws {
        let inliner = ImageInliner(baseURL: try document())
        let html = "<p><img src=\"img/dot.png\" alt=\"dot\" /> <img src='./img/my%20icon.svg'></p>"
        let output = inliner.inline(html)
        #expect(output.contains("<img src=\"data:image/png;base64,iVBORw0KGgo"))
        #expect(output.contains("alt=\"dot\" />"))
        #expect(output.contains("<img src='data:image/svg+xml;base64,"))
    }

    @Test func leavesRemoteMissingOversizedAndDataAlone() throws {
        let inliner = ImageInliner(baseURL: try document(), maxBytes: 10)
        let html = "<img src=\"https://example.com/a.png\"><img src=\"img/missing.png\"><img src=\"img/dot.png\"><img src=\"data:image/png;base64,AAAA\">"
        #expect(inliner.inline(html) == html)
    }

    @Test func stripsQueryAndFragment() throws {
        let inliner = ImageInliner(baseURL: try document())
        let output = inliner.inline("<img src=\"img/dot.png?raw=true#gh-light-mode-only\">")
        #expect(output.hasPrefix("<img src=\"data:image/png;base64,"))
    }

    /// A missing image is found in the document folder's attachments folder, or in a parent's.
    @Test func findsImagesThroughTheAttachmentSearch() throws {
        try directory.file("notes/attachments/dot.png", Self.png)
        try directory.file("notes/sub/attachments/my icon.svg", Self.svg)
        let document = directory.url("notes/sub/README.md")
        let html = "<img src=\"dot.png\"><img src=\"my%20icon.svg\">"
        #expect(ImageInliner(baseURL: document).inline(html) == html)
        let everywhere = ImageInliner(baseURL: document, attachments: AttachmentSearch(boundary: .root)).inline(html)
        #expect(everywhere.contains("<img src=\"data:image/png;base64,iVBORw0KGgo") && everywhere.contains("<img src=\"data:image/svg+xml;base64,"))
        let ownFolder = ImageInliner(baseURL: document, attachments: AttachmentSearch(searchesParents: false)).inline(html)
        #expect(ownFolder.contains("<img src=\"dot.png\">") && ownFolder.contains("<img src=\"data:image/svg+xml;base64,"))
    }

    /// A page that leaves the app carries the document's own pictures only: those in its folder and in
    /// the attachments folders the search walks. A picture named by an absolute path, by `..`, by a
    /// `file:` URL, through a link in the folder, or found in a folder above the document stays out,
    /// its `src` renamed, and is listed once by the path the file system has for it.
    @Test func leavesOutsidePicturesOutOfAPageThatLeavesTheApp() throws {
        try directory.file("notes/own.png", Self.png)
        try directory.file("notes/attachments/kept.png", Self.png)
        try directory.file("attachments/above.png", Self.png)
        try directory.file("beside.png", Self.png)
        let secret = try directory.file("elsewhere/secret.png", Self.png)
        try FileManager.default.createSymbolicLink(at: directory.url("notes/link.png"), withDestinationURL: secret)
        let document = directory.url("notes/note.md")
        let html = """
        <img src="own.png"><img src="kept.png"><img src="above.png"><img src="\(secret.path)" width="1">\
        <img src="../elsewhere/secret.png"><img src='file://\(secret.path)'><img src="link.png"><img alt="b" src="beside.png">
        """
        func embedded(_ html: String) -> Int { html.components(separatedBy: "data:image/png;base64,").count - 1 }
        let search = AttachmentSearch(boundary: .root)
        let contained = ImageInliner(baseURL: document, attachments: search, embedsOutsideImages: false)
        let page = contained.inlining(html)
        #expect(embedded(page.html) == 3)
        #expect(page.html.contains(#"<img data-outside-src="\#(secret.path)" width="1">"#))
        #expect(page.html.contains(#"<img data-outside-src="../elsewhere/secret.png">"#))
        #expect(page.html.contains("<img data-outside-src='file://\(secret.path)'>"))
        #expect(page.html.contains(#"<img data-outside-src="link.png">"#))
        #expect(page.html.contains(#"<img alt="b" data-outside-src="beside.png">"#))
        #expect(!page.html.contains(" src=\"\(secret.path)") && !page.html.contains(" src=\"link.png"))
        #expect(page.omitted.map(\.lastPathComponent) == ["secret.png", "beside.png"])
        #expect(page.omitted.first?.path == (try secret.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath))
        #expect(contained.outsideImages(in: html) == page.omitted)
        // The window's page, which goes nowhere, carries them all; so does an export its reader allowed.
        let everything = ImageInliner(baseURL: document, attachments: search).inlining(html)
        #expect(embedded(everything.html) == 8 && everything.omitted.isEmpty)
        // Without an attachments folder the document's own folder is all it has.
        let bare = ImageInliner(baseURL: document, attachments: .direct, embedsOutsideImages: false).inlining(#"<img src="own.png"><img src="attachments/kept.png"><img src="../attachments/above.png">"#)
        #expect(embedded(bare.html) == 2 && bare.omitted.map(\.lastPathComponent) == ["above.png"])
    }

    /// A file from outside the document's folders says itself what it is: a link in the folder named
    /// like a picture to a file elsewhere that is none (a key) is no picture, in any page, and is
    /// never offered for an export. Inside the folders the reference's name decides, as it always
    /// did: a store that keeps its pictures under names without an extension still shows them.
    @Test func aLinkToAFileElsewhereThatIsNoPictureEmbedsNothing() throws {
        let key = try directory.file("elsewhere/id_rsa", "PRIVATE KEY")
        try directory.file("notes/store/0a1b2c", Self.png)
        try FileManager.default.createSymbolicLink(at: directory.url("notes/photo.png"), withDestinationURL: key)
        try FileManager.default.createSymbolicLink(at: directory.url("notes/kept.png"), withDestinationURL: directory.url("notes/store/0a1b2c"))
        let document = directory.url("notes/note.md")
        let html = #"<img src="photo.png">"#
        #expect(ImageInliner(baseURL: document).inline(html) == html)
        let contained = ImageInliner(baseURL: document, embedsOutsideImages: false)
        #expect(contained.inlining(html).html == html && contained.inlining(html).omitted.isEmpty)
        #expect(contained.outsideImages(in: html).isEmpty)
        let kept = contained.inlining(#"<img src="kept.png">"#)
        #expect(kept.html.hasPrefix(#"<img src="data:image/png;base64,iVBORw0KGgo"#) && kept.omitted.isEmpty)
    }

    @Test func leavesNonImageFilesAlone() throws {
        try directory.file("notes.txt", "secret")
        let html = "<img src=\"notes.txt\">"
        #expect(ImageInliner(baseURL: try document()).inline(html) == html)
    }
}
