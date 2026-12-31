import Foundation
import Testing
import UncialCore
@testable import Uncial

/// The `uncial` shell command inside the app: the test host is Uncial.app, so its copy is the one that
/// ships. `/usr/bin/open` and the app's executable are replaced by stand-ins that record their
/// arguments, so nothing opens, and requests go to a folder of the test's own, where the test plays
/// the app's part with `CommandLineRequests`.
@Suite(.serialized) struct UncialCommandTests {
    private let directory = TemporaryDirectory()
    /// The working folder, as `realpath` names it.
    private let folder: URL
    private let log: URL
    private let executableLog: URL
    private let fakeOpen: URL
    private let fakeExecutable: URL
    /// What replaces the folder in the user's temporary directory.
    private let temporary: URL
    /// What the command posts in place of the notification a running Uncial listens for.
    private let notification = "com.maksimradaev.uncial.tests.\(UUID().uuidString)"

    init() throws {
        folder = URL(fileURLWithPath: Self.canonical(directory.url.path), isDirectory: true)
        log = folder.appendingPathComponent("open.log")
        executableLog = folder.appendingPathComponent("executable.log")
        temporary = folder.appendingPathComponent("temporary", isDirectory: true)
        fakeOpen = try directory.file("fake-open", "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$UNCIAL_TEST_LOG\"\n")
        fakeExecutable = try directory.file("fake-executable", "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"$UNCIAL_TEST_EXECUTABLE_LOG\"\nexit ${UNCIAL_TEST_EXECUTABLE_STATUS:-0}\n")
        for stand in [fakeOpen, fakeExecutable] {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stand.path)
        }
    }

    private var script: URL { Bundle.main.url(forResource: "uncial", withExtension: nil)! }
    private var app: String { Self.canonical(Bundle.main.bundlePath) }
    private var requests: URL { temporary.appendingPathComponent("requests", isDirectory: true) }

    /// `path` with every symbolic link resolved, as `realpath` and `pwd -P` write it (Foundation's
    /// `resolvingSymlinksInPath` drops a leading /private instead).
    private static func canonical(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private struct Run {
        let status: Int32
        let output: String
        let errors: String
        /// The arguments `open` got; nil when it did not run.
        let opened: [String]?
        /// The arguments the app's executable got; nil when it did not run.
        let executed: [String]?
    }

    private func lines(of log: URL) -> [String]? {
        (try? String(contentsOf: log, encoding: .utf8)).map {
            $0.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
        }
    }

    /// The command, ready to run in the working folder with the stand-ins in its environment.
    private func process(_ arguments: [String], via command: URL? = nil, environment extra: [String: String] = [:]) -> Process {
        try? FileManager.default.removeItem(at: log)
        try? FileManager.default.removeItem(at: executableLog)
        let process = Process()
        process.executableURL = command ?? script
        process.arguments = arguments
        process.currentDirectoryURL = folder
        var environment = ProcessInfo.processInfo.environment
        environment["UNCIAL_OPEN"] = fakeOpen.path
        environment["UNCIAL_EXECUTABLE"] = fakeExecutable.path
        environment["UNCIAL_TEMP"] = temporary.path
        environment["UNCIAL_NOTIFICATION"] = notification
        environment["UNCIAL_TEST_LOG"] = log.path
        environment["UNCIAL_TEST_EXECUTABLE_LOG"] = executableLog.path
        environment.merge(extra) { $1 }
        process.environment = environment
        return process
    }

    private func run(_ arguments: [String], via command: URL? = nil, input: String? = nil, environment: [String: String] = [:]) throws -> Run {
        let process = process(arguments, via: command, environment: environment)
        let output = Pipe()
        let errors = Pipe()
        process.standardOutput = output
        process.standardError = errors
        let source = Pipe()
        process.standardInput = input == nil ? FileHandle.nullDevice : source
        try process.run()
        if let input {
            // A command that ends without reading (one that refuses its arguments) leaves the pipe
            // without a reader: the write must fail then, not end the test host with SIGPIPE.
            _ = fcntl(source.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? source.fileHandleForWriting.write(contentsOf: Data(input.utf8))
            try? source.fileHandleForWriting.close()
        }
        process.waitUntilExit()
        return Run(status: process.terminationStatus,
                   output: String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                   errors: String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                   opened: lines(of: log), executed: lines(of: executableLog))
    }

    /// `run` away from the main actor, for a test that is on it to read the app's types: the command
    /// would hold up every other suite's main-actor test for as long as it runs.
    private func runAside(_ arguments: [String]) async throws -> Run {
        try await Task.detached { try run(arguments) }.value
    }

    /// A command that is left running (`--wait`): started, with what it says on standard error kept.
    private final class Waiting {
        let process: Process
        private let errorPipe = Pipe()

        init(_ process: Process) throws {
            self.process = process
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = FileHandle.nullDevice
            process.standardError = errorPipe
            try process.run()
        }

        /// The exit status once the command has ended; nil, with the command killed, when it has not
        /// within `seconds`.
        func status(within seconds: Double = 10) async -> Int32? {
            let deadline = ContinuousClock.now + .seconds(seconds)
            while process.isRunning, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(20))
            }
            guard !process.isRunning else {
                process.terminate()
                return nil
            }
            return process.terminationStatus
        }

        var errors: String { String(decoding: errorPipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self) }
    }

    /// The names of the request files the command has written and Uncial has not taken.
    private func pendingRequests() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: requests.path)) ?? []).filter { $0.hasSuffix(".request") }.sorted()
    }

    /// Waits for `condition`, 5 s at most.
    private func until(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(20))
        }
    }

    @discardableResult
    private func note(_ name: String, _ text: String = "") throws -> URL {
        let file = folder.appendingPathComponent(name)
        try Data(text.utf8).write(to: file)
        return file
    }

    @Test func opensTheAppAlone() throws {
        let run = try run([])
        #expect(run.status == 0)
        #expect(run.opened == ["-a", app])
    }

    /// Relative names become absolute paths, spaces and quotes intact, all in one `open`.
    @Test func opensFilesByAbsolutePath() throws {
        let names = ["a.md", "b b.md", "it's \"odd\".md"]
        for name in names {
            try Data().write(to: folder.appendingPathComponent(name))
        }
        let run = try run(names)
        #expect(run.status == 0)
        #expect(run.opened == ["-a", app] + names.map { folder.appendingPathComponent($0).path })
        #expect(pendingRequests().isEmpty, "a plain open asks nothing more of the app")
    }

    /// A missing note is created empty and opened; a name that is no note, a missing folder and a
    /// folder are refused with a line each, and the rest still open.
    @Test func createsMissingNotesAndRefusesTheRest() throws {
        try FileManager.default.createDirectory(at: folder.appendingPathComponent("sub"), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: folder.appendingPathComponent("kept.md"))
        let run = try run(["new.MD", "ideas", "nope/idea.md", "sub", "kept.md", "chapter.qmd"])
        #expect(run.status == 1)
        #expect(run.opened == ["-a", app] + ["new.MD", "kept.md", "chapter.qmd"].map { folder.appendingPathComponent($0).path })
        #expect(try Data(contentsOf: folder.appendingPathComponent("new.MD")).isEmpty)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("ideas").path))
        #expect(run.errors.split(separator: "\n") == ["uncial: ideas: not a Markdown file name", "uncial: nope: No such directory", "uncial: sub: Is a directory"])
    }

    /// Nothing left to open: `open` does not run at all.
    @Test func opensNothingWhenEveryFileIsRefused() throws {
        let run = try run(["ideas"])
        #expect(run.status == 1 && run.opened == nil)
    }

    /// Homebrew and Settings link the command from elsewhere; it still opens the app it lives in.
    @Test func worksThroughASymlink() throws {
        let link = folder.appendingPathComponent("bin/uncial")
        try FileManager.default.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: script)
        let run = try run([], via: link)
        #expect(run.opened == ["-a", app])
    }

    @Test func options() throws {
        let help = try run(["-h"])
        #expect(help.status == 0 && help.output.hasPrefix("usage: uncial") && help.opened == nil)
        let unknown = try run(["-x"])
        #expect(unknown.status == 2 && unknown.errors.hasPrefix("uncial: unknown option -x") && unknown.opened == nil)
        let dashed = try run(["--", "-dash.md"])
        #expect(dashed.status == 0 && dashed.opened == ["-a", app, folder.appendingPathComponent("-dash.md").path])
    }

    /// The script's own list of Markdown extensions is the app's.
    @Test func knowsTheAppsMarkdownExtensions() throws {
        let text = try String(contentsOf: script, encoding: .utf8)
        let line = try #require(text.split(separator: "\n").first { $0.hasPrefix("markdown_extensions=") })
        let names = line.dropFirst("markdown_extensions=".count).trimmingCharacters(in: CharacterSet(charactersIn: "\"")).split(separator: " ").map(String.init)
        #expect(Set(names) == MarkdownText.fileExtensions)
    }

    /// `cat notes.md | uncial -`: what standard input holds becomes a note in the temporary folder,
    /// which opens like any file.
    @Test func opensStandardInputAsATemporaryNote() throws {
        let run = try run(["-"], input: "# Piped\n")
        #expect(run.status == 0)
        let opened = try #require(run.opened)
        #expect(opened.count == 3 && Array(opened.prefix(2)) == ["-a", app])
        let note = URL(fileURLWithPath: opened[2])
        #expect(note.lastPathComponent == "stdin.md")
        #expect(note.deletingLastPathComponent().lastPathComponent.hasPrefix("stdin."))
        #expect(note.deletingLastPathComponent().deletingLastPathComponent().path == temporary.path)
        #expect(try String(contentsOf: note, encoding: .utf8) == "# Piped\n")
    }

    /// Arguments that say nothing sensible end with the usage and status 2, and nothing is opened,
    /// exported, created or read.
    @Test(arguments: [
        ["--mode", "fast", "a.md"], ["--mode"], ["--line", "x", "a.md"], ["--line", "0", "a.md"], ["--line=-3", "a.md"],
        ["--wait"], ["--mode", "raw"], ["--line", "4"], ["-", "-"],
        ["--export", "doc", "a.md"], ["--export", "pdf"], ["--export"], ["--output", "a.pdf", "a.md"],
        ["--export", "pdf", "--wait", "a.md"], ["--export", "html", "--line", "3", "a.md"],
        ["--export", "pdf", "-o", "out.pdf", "a.md", "b.md"], ["--export", "pdf", "-"], ["--export", "pdf", "-o", "", "a.md"],
        ["--outside-images", "a.md"],
    ])
    func refusesArgumentsThatMakeNoSense(_ arguments: [String]) throws {
        let run = try run(arguments, input: "piped")
        #expect(run.status == 2)
        #expect(run.errors.hasPrefix("uncial: ") && run.errors.contains("usage: uncial"))
        #expect(run.opened == nil && run.executed == nil)
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("a.md").path))
        #expect(!FileManager.default.fileExists(atPath: temporary.path))
    }

    /// `--export` hands the files to the app's own executable, by absolute path, and opens nothing; a
    /// file that is not there is reported and never created.
    @Test func exportsThroughTheAppsExecutable() throws {
        let first = try note("a.md").path
        let second = try note("b b.md").path
        let both = try run(["--export", "pdf", "a.md", "b b.md", "missing.md"])
        #expect(both.status == 1 && both.opened == nil)
        #expect(both.executed == ["--export", "pdf", "--", first, second])
        #expect(both.errors == "uncial: missing.md: No such file\n")
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("missing.md").path))

        let named = try run(["a.md", "--export=html", "-o", "out/page.html"])
        #expect(named.status == 0)
        #expect(named.executed == ["--export", "html", "--output", folder.appendingPathComponent("out/page.html").path, "--", first])

        let piped = try run(["--export", "html", "--output", "/tmp/piped.html", "-"], input: "# Piped\n")
        #expect(piped.status == 0)
        let executed = try #require(piped.executed)
        #expect(Array(executed.prefix(5)) == ["--export", "html", "--output", "/tmp/piped.html", "--"])
        #expect(try String(contentsOf: URL(fileURLWithPath: executed[5]), encoding: .utf8) == "# Piped\n")

        // Pictures from outside a file's folder go along only when the command says so.
        let outside = try run(["--outside-images", "--export", "pdf", "a.md"])
        #expect(outside.status == 0)
        #expect(outside.executed == ["--export", "pdf", "--outside-images", "--", first])

        let failed = try run(["--export", "pdf", "a.md"], environment: ["UNCIAL_TEST_EXECUTABLE_STATUS": "1"])
        #expect(failed.status == 1, "the app's failure is the command's")
    }

    /// `--mode` and `--line` travel as a request file per document, written before `open` gets the
    /// file: the format `CommandLineRequest` reads, the file's path last.
    @Test @MainActor func writesARequestForModeAndLine() async throws {
        let file = try note("a.md")
        let run = try await runAside(["--mode", "raw", "--line=12", "a.md"])
        #expect(run.status == 0)
        #expect(run.opened == ["-a", app, file.path])
        let names = pendingRequests()
        #expect(names.count == 1)
        let text = try String(contentsOf: requests.appendingPathComponent(try #require(names.first)), encoding: .utf8)
        #expect(text == "version=1\nmode=raw\nline=12\nfile=\(file.path)\n")
        #expect(CommandLineRequest(text) == CommandLineRequest(file: file.path, mode: .rawEditor, line: 12))
        #expect(try FileManager.default.attributesOfItem(atPath: requests.path)[.posixPermissions] as? Int == 0o700)
    }

    /// A document that is open already brings no new window to look its request up: once the requests
    /// are written and the files handed over, the command tells Uncial, which listens. A plain open has
    /// nothing to tell.
    @Test @MainActor func tellsUncialOfItsRequests() async throws {
        try note("a.md")
        var told = 0
        let store = CommandLineRequests(directory: requests)
        store.listen(for: notification) { told += 1 }
        #expect(try await runAside(["a.md"]).status == 0)
        try await Task.sleep(for: .milliseconds(300))
        #expect(told == 0)
        #expect(try await runAside(["--line", "3", "a.md"]).status == 0)
        await until { told > 0 }
        #expect(told == 1)
    }

    /// The command's mode names are the app's.
    @Test @MainActor func knowsTheAppsModes() async throws {
        let file = try note("a.md")
        for mode in EditorMode.allCases {
            try? FileManager.default.removeItem(at: requests)
            #expect(try await runAside(["--mode", mode.commandLineName, "a.md"]).status == 0)
            let text = try String(contentsOf: requests.appendingPathComponent(try #require(pendingRequests().first)), encoding: .utf8)
            #expect(CommandLineRequest(text) == CommandLineRequest(file: file.path, mode: mode))
        }
    }

    /// A request is lines; a name with a line break in it cannot be in one.
    @Test func refusesANameWithALineBreakInARequest() throws {
        try note("two\nlines.md")
        let run = try run(["--line", "3", "two\nlines.md"])
        #expect(run.status == 1 && run.opened == nil)
        #expect(run.errors.contains("a name with a line break"))
        #expect(pendingRequests().isEmpty)
    }

    /// `--wait` returns once Uncial, having taken the request, says the window closed, and leaves
    /// nothing behind.
    @Test @MainActor func waitsUntilTheWindowCloses() async throws {
        let file = try note("a.md")
        let command = try Waiting(process(["--wait", "a.md"]))
        await until { pendingRequests().count == 1 }
        let store = CommandLineRequests(directory: requests)
        let claims = store.claim(for: file)
        #expect(claims.count == 1)
        let waiter = try #require(claims.first?.waiter)
        try await Task.sleep(for: .milliseconds(400))
        #expect(command.process.isRunning, "the window is still open")
        #expect(lines(of: log) == ["-a", app, file.path])
        waiter.release()
        #expect(await command.status() == 0)
        #expect(command.errors.isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: requests.path).isEmpty)
    }

    /// With several files the command waits for every window.
    @Test @MainActor func waitsForEveryWindow() async throws {
        let files = [try note("a.md"), try note("b.md")]
        let command = try Waiting(process(["-w", "a.md", "b.md"]))
        await until { pendingRequests().count == 2 }
        let store = CommandLineRequests(directory: requests)
        let first = try #require(store.claim(for: files[0]).first?.waiter)
        let second = try #require(store.claim(for: files[1]).first?.waiter)
        first.release()
        try await Task.sleep(for: .milliseconds(400))
        #expect(command.process.isRunning, "one window is still open")
        second.release()
        #expect(await command.status() == 0)
    }

    /// Uncial gone before the window closed (a crash, a forced quit): the wait ends, and says so,
    /// instead of holding `git commit` forever.
    @Test @MainActor func waitEndsWhenUncialDoes() async throws {
        let file = try note("a.md")
        let command = try Waiting(process(["--wait", "a.md"]))
        await until { pendingRequests().count == 1 }
        let store = CommandLineRequests(directory: requests)
        var claims = store.claim(for: file)
        #expect(claims.first?.waiter != nil)
        // The app's end of the FIFO goes with the process; here, with the object.
        claims = []
        #expect(await command.status() == 1)
        #expect(command.errors == "uncial: Uncial ended before the window was closed\n")
        #expect(try FileManager.default.contentsOfDirectory(atPath: requests.path).isEmpty)
    }

    /// Nobody takes the request (Uncial did not start, or could not open the file): the wait gives up.
    @Test func waitGivesUpWhenUncialNeverTakesTheRequest() async throws {
        try note("a.md")
        let command = try Waiting(process(["--wait", "a.md"], environment: ["UNCIAL_TIMEOUT": "1"]))
        #expect(await command.status() == 1)
        #expect(command.errors == "uncial: Uncial did not open the file\n")
        #expect(try FileManager.default.contentsOfDirectory(atPath: requests.path).isEmpty)
    }

    /// Control-C while waiting takes the request and the FIFO along.
    @Test func anInterruptedWaitCleansUp() async throws {
        try note("a.md")
        let command = try Waiting(process(["--wait", "a.md"]))
        await until { pendingRequests().count == 1 }
        command.process.interrupt()
        #expect(await command.status() == 130)
        #expect(try FileManager.default.contentsOfDirectory(atPath: requests.path).isEmpty)
    }
}
