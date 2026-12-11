import Foundation
import Testing
import UncialCore
@testable import Uncial

/// Where untitled documents live until their first save, and what goes with them when they are saved.
@Suite struct UntitledDocumentsTests {
    private let directory = TemporaryDirectory()
    private var untitled: UntitledDocuments { UntitledDocuments(folder: directory.url("untitled", isDirectory: true)) }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// A scratch file is an empty `Untitled.md` in a folder of its own inside the untitled folder, and
    /// only such a file counts as untitled: `/private/var/…` and `/var/…` name the same place, and a
    /// scratch file that is gone is still one.
    @Test func makesScratchFilesItKnowsAsItsOwn() throws {
        let untitled = untitled
        let first = try untitled.makeScratch()
        let second = try untitled.makeScratch()
        #expect(first.lastPathComponent == "Untitled.md" && first != second)
        #expect(try Data(contentsOf: first).isEmpty)
        #expect(first.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent == "untitled")
        #expect(untitled.holds(first) && untitled.holds(second))
        #expect(untitled.holds(URL(fileURLWithPath: "/private" + first.path)) || first.path.hasPrefix("/private"))
        #expect(!untitled.holds(directory.url("note.md")))
        #expect(!untitled.holds(untitled.folder))
        #expect(!untitled.holds(nil))
        #expect(!untitled.holds(URL(string: "https://example.com/untitled/a/Untitled.md")))
        try FileManager.default.removeItem(at: first)
        #expect(untitled.holds(first))
    }

    /// Discarding takes the scratch file's own folder and nothing else: not the untitled folder, not a
    /// file outside it, not a file deeper in a scratch folder (an attachment's folder).
    @Test func discardsOnlyAScratchFilesOwnFolder() throws {
        let untitled = untitled
        let scratch = try untitled.makeScratch()
        let other = try untitled.makeScratch()
        let outside = try directory.file("notes/Untitled.md", "kept")
        let nested = scratch.deletingLastPathComponent().appendingPathComponent("attachments/picture.png")
        try FileManager.default.createDirectory(at: nested.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("png".utf8).write(to: nested)

        untitled.discard(outside)
        untitled.discard(untitled.folder)
        untitled.discard(nested)
        untitled.discard(scratch.deletingLastPathComponent())
        #expect(exists(outside) && exists(scratch) && exists(nested) && exists(other))

        untitled.discard(scratch)
        #expect(!exists(scratch.deletingLastPathComponent()))
        #expect(exists(other) && exists(untitled.folder) && exists(outside))
        // With its last scratch folder the untitled folder goes too.
        untitled.discard(other)
        #expect(!exists(untitled.folder) && exists(outside))
    }

    /// What a crash left behind goes at a later launch, once a day old; a scratch folder in use (anything
    /// in it changed within the day) stays.
    @Test func removesScratchFoldersLeftForADay() throws {
        let untitled = untitled
        let old = try untitled.makeScratch()
        let recent = try untitled.makeScratch()
        let touched = try untitled.makeScratch()
        let twoDaysAgo = Date().addingTimeInterval(-2 * 86_400)
        for url in [old, old.deletingLastPathComponent(), touched, touched.deletingLastPathComponent()] {
            try FileManager.default.setAttributes([.modificationDate: twoDaysAgo], ofItemAtPath: url.path)
        }
        // An attachment pasted an hour ago into a document opened two days ago.
        let attachment = touched.deletingLastPathComponent().appendingPathComponent("attachments/a.png")
        try FileManager.default.createDirectory(at: attachment.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("png".utf8).write(to: attachment)
        try FileManager.default.setAttributes([.modificationDate: twoDaysAgo], ofItemAtPath: touched.deletingLastPathComponent().path)

        untitled.removeAbandoned()
        #expect(!exists(old.deletingLastPathComponent()))
        #expect(exists(recent) && exists(touched) && exists(attachment))
        // Nothing to do without the folder.
        UntitledDocuments(folder: directory.url("missing", isDirectory: true)).removeAbandoned()
    }

    /// Links and pictures that climb out of the scratch folder to a file that exists are written from
    /// the folder the document is saved in; what stays inside the scratch folder (its attachments, which
    /// move along) and what leads nowhere is left as written.
    @Test func rebasesLinksThatClimbOutOfTheScratchFolder() throws {
        let scratch = try untitled.makeScratch()
        let home = scratch.deletingLastPathComponent()
        let note = try directory.file("notes/a (b).md", "# A")
        let picture = try directory.file("pictures/shot.png", "png")
        let notes = note.deletingLastPathComponent()
        func climb(to file: URL) -> String { AttachmentImporter.linkDestination(for: file, relativeTo: home) }
        let text = "[a](\(climb(to: note))) ![shot](\(climb(to: picture))) ![in](attachments/in.png) [gone](../../gone.md) [web](https://example.com/../x)"
        #expect(climb(to: note).hasPrefix("../") && climb(to: note).hasSuffix("notes/a%20%28b%29.md"))
        #expect(UntitledDocuments.rebasingLinks(in: text, from: home, to: notes)
            == "[a](a%20%28b%29.md) ![shot](../pictures/shot.png) ![in](attachments/in.png) [gone](../../gone.md) [web](https://example.com/../x)")
    }

    /// The first save takes what was pasted or dropped into the document along, to the same places
    /// under the folder it is saved in. A file that is there already with the same contents is used; a
    /// different file of that name keeps its name, and the companion's new one is reported so the
    /// document's link can follow.
    @Test func movesCompanionsNextToTheSavedDocument() throws {
        let scratch = try untitled.makeScratch()
        let home = scratch.deletingLastPathComponent()
        for (path, contents) in [("attachments/new.png", "new"), ("attachments/same.png", "same"), ("attachments/taken (1).png", "mine"), ("beside.pdf", "pdf")] {
            let file = home.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: file)
        }
        #expect(UntitledDocuments.companions(in: home) == ["attachments/new.png", "attachments/same.png", "attachments/taken (1).png", "beside.pdf"])
        let notes = try directory.folder("notes")
        try directory.file("notes/attachments/same.png", "same")
        try directory.file("notes/attachments/taken (1).png", "theirs")

        let renamed = try UntitledDocuments.moveCompanions(from: home, to: notes)
        #expect(renamed == ["attachments/taken%20%281%29.png": "attachments/taken%20%281%29%202.png"])
        func text(_ path: String) -> String? {
            (try? Data(contentsOf: notes.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) }
        }
        #expect(text("attachments/new.png") == "new")
        #expect(text("attachments/same.png") == "same")
        #expect(text("attachments/taken (1).png") == "theirs")
        #expect(text("attachments/taken (1) 2.png") == "mine")
        #expect(text("beside.pdf") == "pdf")
        #expect(UntitledDocuments.companions(in: home).isEmpty)
        #expect(exists(scratch))
    }
}
