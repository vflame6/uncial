import Foundation
import Testing
@testable import UncialCore

@Suite struct TrustedFoldersTests {
    private let directory = TemporaryDirectory()

    /// A document anywhere below a trusted folder is trusted; one beside it is not, and neither is one
    /// in a folder whose name only starts with the trusted one's, or the folder itself.
    @Test func holdsTheFilesBelowAFolder() throws {
        let notes = try directory.folder("notes")
        let trusted = TrustedFolders().adding([notes])
        #expect(trusted.contains(try directory.file("notes/a.md")))
        #expect(trusted.contains(try directory.file("notes/deep/er/b.md")))
        #expect(!trusted.contains(try directory.file("notes-archive/c.md")))
        #expect(!trusted.contains(try directory.file("d.md")))
        #expect(!trusted.contains(notes))
        #expect(!trusted.contains(nil))
        #expect(!trusted.contains(URL(string: "https://x.test/notes/a.md")))
        #expect(!TrustedFolders().contains(try directory.file("notes/a.md")))
    }

    /// A file is where the file system has it: a link in a trusted folder to a document elsewhere does
    /// not make that document trusted, and a document reached through a link to a trusted folder is.
    @Test func asksWhereAFileReallyIs() throws {
        let notes = try directory.folder("notes")
        let outside = try directory.file("downloads/evil.md")
        try FileManager.default.createSymbolicLink(at: directory.url("notes/link.md"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: directory.url("shortcut"), withDestinationURL: notes)
        try directory.file("notes/a.md")
        try directory.folder("notes/sub")
        try FileManager.default.createSymbolicLink(at: directory.url("notes/out"), withDestinationURL: directory.url("downloads/deep", isDirectory: true))
        try directory.file("downloads/deep/b.md")
        let trusted = TrustedFolders().adding([notes])
        #expect(!trusted.contains(directory.url("notes/link.md")))
        #expect(trusted.contains(directory.url("shortcut/a.md")))
        #expect(trusted.contains(directory.url("notes/sub/../a.md")))
        // `..` behind a link starts from where the link leads: this is downloads/evil.md, as the kernel
        // opens it, and not notes/evil.md.
        #expect(!trusted.contains(directory.url("notes/out/../evil.md")))
        #expect(!trusted.contains(directory.url("notes/out/b.md")))
        // The same folder under another spelling of its name, where the volume takes any case.
        let shouted = directory.url("NOTES/a.md")
        if FileManager.default.fileExists(atPath: shouted.path) {
            #expect(trusted.contains(shouted))
        }
    }

    /// Folders are kept by the path the file system has for them, each once, in the order they came;
    /// what Settings stores reads back as the same folders, and what is no absolute path is dropped.
    @Test func keepsEachFolderOnceByItsOwnPath() throws {
        let notes = try directory.folder("notes")
        let work = try directory.folder("work")
        try FileManager.default.createSymbolicLink(at: directory.url("alias"), withDestinationURL: notes)
        let trusted = TrustedFolders().adding([notes]).adding([directory.url("alias", isDirectory: true), work, notes])
        #expect(trusted.paths.count == 2)
        #expect(trusted.paths.map { ($0 as NSString).lastPathComponent } == ["notes", "work"])
        // The temporary folder is reached through /var, which the file system has as /private/var.
        let canonical = try #require(try notes.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath)
        #expect(trusted.paths.first == canonical)
        #expect(TrustedFolders(paths: trusted.paths) == trusted)
        #expect(trusted.removing(trusted.paths[0]).paths == [trusted.paths[1]])
        #expect(TrustedFolders(paths: ["relative/folder", "", "/a/./b/../c/", "/a/c"]).paths == ["/a/c"])
        #expect(TrustedFolders().isEmpty && !trusted.isEmpty)
    }

    /// One rule says whether a document loads from the web: the setting, the reader's word for that
    /// window, or a trusted folder. Off unless one of them says so.
    @Test func remoteContentNeedsTheSettingTheReadersWordOrATrustedFolder() throws {
        let file = try directory.file("notes/a.md")
        let other = try directory.file("downloads/b.md")
        let trusted = TrustedFolders().adding([directory.url("notes", isDirectory: true)])
        #expect(!RemoteContentPolicy.allows(file: file, setting: false))
        #expect(RemoteContentPolicy.allows(file: file, setting: true))
        #expect(RemoteContentPolicy.allows(file: other, setting: false, override: true, trusted: trusted))
        #expect(RemoteContentPolicy.allows(file: file, setting: false, trusted: trusted))
        #expect(!RemoteContentPolicy.allows(file: other, setting: false, trusted: trusted))
        #expect(!RemoteContentPolicy.allows(file: nil, setting: false, trusted: trusted))
    }
}
