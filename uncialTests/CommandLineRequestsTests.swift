import Foundation
import Testing
@testable import Uncial

/// The app's side of the `uncial` command's requests: reading them, taking them out of their folder,
/// and telling a waiting command its window closed.
@MainActor
@Suite struct CommandLineRequestsTests {
    private let directory = TemporaryDirectory()
    private var requests: URL { directory.url("requests", isDirectory: true) }

    @discardableResult
    private func request(_ name: String, _ text: String, written: Date = Date()) throws -> URL {
        let url = try directory.file("requests/\(name).request", text)
        try FileManager.default.setAttributes([.modificationDate: written], ofItemAtPath: url.path)
        return url
    }

    private func pending() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: requests.path)) ?? []).sorted()
    }

    /// A FIFO in the requests folder, as the command makes it.
    private func fifo(_ name: String) throws -> String {
        try directory.folder("requests")
        let path = requests.appendingPathComponent(name).path
        #expect(mkfifo(path, 0o600) == 0)
        return path
    }

    @Test func readsARequest() {
        let request = CommandLineRequest("version=1\nmode=live\nline=40\nwait=/tmp/r/1.fifo\nfile=/Users/me/a = b.md\n")
        #expect(request == CommandLineRequest(file: "/Users/me/a = b.md", mode: .livePreview, line: 40, wait: "/tmp/r/1.fifo"))
        #expect(CommandLineRequest("version=1\nfile=/a.md") == CommandLineRequest(file: "/a.md"))
    }

    /// Another version's request, one without a file and one with a relative file are not requests; a
    /// value that says nothing is left out of one that is.
    @Test func readsOnlyWhatItUnderstands() {
        #expect(CommandLineRequest("version=2\nfile=/a.md") == nil)
        #expect(CommandLineRequest("version=1\nmode=raw") == nil)
        #expect(CommandLineRequest("version=1\nfile=a.md") == nil)
        #expect(CommandLineRequest("") == nil)
        #expect(CommandLineRequest("version=1\nmode=fast\nline=0\nwait=fifo\nfile=/a.md") == CommandLineRequest(file: "/a.md"))
        #expect(CommandLineRequest("version=1\nline=x\nfile=/a.md") == CommandLineRequest(file: "/a.md"))
    }

    /// Taking a file's requests removes them from the folder, oldest first, and leaves the other files'.
    @Test func takesAFilesRequestsOldestFirst() throws {
        let file = try directory.file("notes/a.md")
        let other = try directory.file("notes/b.md")
        try request("2", "version=1\nline=2\nfile=\(file.path)\n", written: Date().addingTimeInterval(-5))
        try request("1", "version=1\nmode=raw\nfile=\(file.path)\n", written: Date().addingTimeInterval(-10))
        try request("3", "version=1\nline=7\nfile=\(other.path)\n")
        let store = CommandLineRequests(directory: requests)
        let claims = store.claim(for: file)
        #expect(claims.map(\.request) == [CommandLineRequest(file: file.path, mode: .rawEditor), CommandLineRequest(file: file.path, line: 2)])
        #expect(claims.allSatisfy { $0.waiter == nil })
        #expect(pending() == ["3.request"])
        #expect(store.claim(for: file).isEmpty)
    }

    /// `open` hands the app a file with its symbolic links resolved; the command named it as it was typed.
    @Test func findsARequestThroughSymbolicLinks() throws {
        let file = try directory.file("real/a.md")
        try FileManager.default.createSymbolicLink(at: directory.url("link"), withDestinationURL: directory.url("real", isDirectory: true))
        try request("1", "version=1\nline=3\nfile=\(directory.url("link/a.md").path)\n")
        #expect(CommandLineRequests(directory: requests).claim(for: file).map(\.request.line) == [3])
    }

    /// A request nobody took for minutes found no window, or was left by a command that is gone: it is
    /// removed, not applied to whoever opens the file next.
    @Test func dropsARequestLeftBehind() throws {
        let file = try directory.file("a.md")
        try request("old", "version=1\nmode=raw\nfile=\(file.path)\n", written: Date().addingTimeInterval(-CommandLineRequests.lifetime - 1))
        try request("other", "version=1\nmode=raw\nfile=/elsewhere/b.md\n", written: Date().addingTimeInterval(-CommandLineRequests.lifetime - 1))
        #expect(CommandLineRequests(directory: requests).claim(for: file).isEmpty)
        #expect(pending().isEmpty)
    }

    /// The waiting command reads its FIFO until the app writes "closed"; the app holds the FIFO open
    /// from the moment it takes the request, and writes once.
    @Test func tellsAWaitingCommandItsWindowClosed() throws {
        let file = try directory.file("a.md")
        let path = try fifo("1.fifo")
        let command = open(path, O_RDONLY | O_NONBLOCK)
        defer { close(command) }
        try request("1", "version=1\nwait=\(path)\nfile=\(file.path)\n")
        let store = CommandLineRequests(directory: requests)
        let waiter = try #require(store.claim(for: file).first?.waiter)
        #expect(pending() == ["1.fifo"])
        #expect(Self.read(command) == nil, "the window is open: nothing yet, and the FIFO is held")
        waiter.release()
        waiter.release()
        store.releaseAll()
        #expect(Self.read(command) == "closed\n")
        #expect(Self.read(command) == "", "written once, and the FIFO let go")
    }

    /// Quitting the app closes every window: the commands still waiting are told so.
    @Test func releasesEveryWaitingCommand() throws {
        let file = try directory.file("a.md")
        let path = try fifo("1.fifo")
        let command = open(path, O_RDONLY | O_NONBLOCK)
        defer { close(command) }
        try request("1", "version=1\nwait=\(path)\nfile=\(file.path)\n")
        let store = CommandLineRequests(directory: requests)
        let claims = store.claim(for: file)
        #expect(claims.first?.waiter != nil)
        store.releaseAll()
        #expect(Self.read(command) == "closed\n")
    }

    /// The app gone before the window closed: its end of the FIFO goes with it, and the command's read
    /// ends with nothing read.
    @Test func aWaiterThatGoesUnreleasedEndsTheRead() throws {
        let file = try directory.file("a.md")
        let path = try fifo("1.fifo")
        let command = open(path, O_RDONLY | O_NONBLOCK)
        defer { close(command) }
        try request("1", "version=1\nwait=\(path)\nfile=\(file.path)\n")
        var claims: [CommandLineRequests.Claim] = []
        autoreleasepool { claims = CommandLineRequests(directory: requests).claim(for: file) }
        #expect(claims.first?.waiter != nil && Self.read(command) == nil)
        autoreleasepool { claims = [] }
        #expect(Self.read(command) == "")
    }

    /// What is in a FIFO opened without waiting: nil while a writer holds it and has written nothing,
    /// "" once every writer is gone.
    private static func read(_ descriptor: Int32) -> String? {
        var buffer = [UInt8](repeating: 0, count: 64)
        let count = Darwin.read(descriptor, &buffer, buffer.count)
        return count < 0 ? nil : String(decoding: buffer.prefix(count), as: UTF8.self)
    }

    /// A request may name any path to write to: only a FIFO in the requests folder that somebody reads
    /// is opened. And a command killed while it waited takes nothing down with it (a write to a FIFO
    /// nobody reads would end the app with SIGPIPE).
    @Test func writesOnlyToAFIFOTheCommandReads() throws {
        let plain = try directory.file("requests/plain.fifo", "kept")
        #expect(CommandLineWaiter(path: plain.path, in: requests) == nil)
        #expect(try String(contentsOf: plain, encoding: .utf8) == "kept")
        let outside = directory.url("outside.fifo").path
        #expect(mkfifo(outside, 0o600) == 0)
        let heldOutside = open(outside, O_RDWR)
        defer { close(heldOutside) }
        #expect(CommandLineWaiter(path: outside, in: requests) == nil)
        let unread = try fifo("unread.fifo")
        #expect(CommandLineWaiter(path: unread, in: requests) == nil, "nobody reads it: the command is gone")
        let abandoned = try fifo("abandoned.fifo")
        let held = open(abandoned, O_RDWR)
        let waiter = try #require(CommandLineWaiter(path: abandoned, in: requests))
        close(held)
        waiter.release()
    }
}
