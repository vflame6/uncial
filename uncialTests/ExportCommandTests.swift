import AppKit
import PDFKit
import Testing
@testable import Uncial

/// `Uncial --export …`, the app's executable as the `uncial` command runs it to export without a window.
@MainActor
@Suite(.serialized) struct ExportCommandTests {
    private let directory = TemporaryDirectory()
    private var folder: URL { directory.url }
    private let executable = "/Applications/Uncial.app/Contents/MacOS/Uncial"

    private func job(_ input: String, _ output: String) -> ExportCommand.Job {
        ExportCommand.Job(input: URL(fileURLWithPath: input), output: URL(fileURLWithPath: output))
    }

    /// Only an explicit `--export` is an export: the arguments Xcode's test runner and LaunchServices
    /// add start the app as ever.
    @Test(arguments: [
        [], ["-NSTreatUnknownArgumentsAsOpen", "NO", "-ApplePersistenceIgnoreState", "YES"], ["-NSDocumentRevisionsDebugMode", "YES"],
        ["/Users/me/export.md"], ["-psn_0_12345"],
    ])
    func startsTheAppWithoutExport(_ arguments: [String]) {
        #expect(ExportCommand.parse([executable] + arguments, directory: folder) == .none)
    }

    /// An export goes next to its file under the file's name with the format's extension, or where
    /// `--output` says; relative names are the working folder's.
    @Test func readsAnExport() {
        let work = URL(fileURLWithPath: "/work", isDirectory: true)
        #expect(ExportCommand.parse([executable, "--export", "pdf", "--", "/notes/a.md", "b.markdown", "-c.md", "plain"], directory: work)
            == .export(ExportCommand(format: .pdf, jobs: [job("/notes/a.md", "/notes/a.pdf"), job("/work/b.markdown", "/work/b.pdf"),
                                                           job("/work/-c.md", "/work/-c.pdf"), job("/work/plain", "/work/plain.pdf")])))
        #expect(ExportCommand.parse([executable, "--export=html", "--output", "out/page.html", "/notes/a.md"], directory: work)
            == .export(ExportCommand(format: .html, jobs: [job("/notes/a.md", "/work/out/page.html")])))
        #expect(ExportCommand.parse([executable, "/notes/a.md", "-o", "/tmp/a.pdf", "--export", "pdf"], directory: work)
            == .export(ExportCommand(format: .pdf, jobs: [job("/notes/a.md", "/tmp/a.pdf")])))
    }

    /// Nothing can ask from a shell, so pictures from outside a file's folder stay out of its export,
    /// named on standard error with the option that includes them; the export itself is written and
    /// counts. With `--outside-images` they are embedded and nothing is said.
    @Test func leavesOutsidePicturesOutUnlessTheCommandAsksForThem() async throws {
        let work = URL(fileURLWithPath: "/work", isDirectory: true)
        #expect(ExportCommand.parse([executable, "--export", "pdf", "--outside-images", "--", "/notes/a.md"], directory: work)
            == .export(ExportCommand(format: .pdf, jobs: [job("/notes/a.md", "/notes/a.pdf")], embedsOutsideImages: true)))
        #expect(ExportCommand.parse([executable, "--outside-images", "/notes/a.md"], directory: work) == .none)

        let secret = try directory.file("pictures/secret.gif", Data(base64Encoded: "R0lGODlhAQABAAAAACw=")!)
        let note = try directory.file("notes/note.md", "# Note\n\n![s](\(secret.path))\n")
        let suites = PreferenceSuites()
        defer { suites.removeAll() }
        let settings = AppSettings(defaults: suites.make(), applyAppearance: false)
        let page = folder.appendingPathComponent("out.html")
        var lines: [String] = []
        let held = ExportCommand(format: .html, jobs: [ExportCommand.Job(input: note, output: page)])
        #expect(await HeadlessExport.export(held, settings: settings) { lines.append($0) })
        #expect(lines.count == 1)
        #expect(lines.first?.hasPrefix("uncial: note.md: left out 1 picture from outside the document's folder (--outside-images includes them): /") == true)
        #expect(lines.first?.hasSuffix("/pictures/secret.gif") == true)
        #expect(!(try String(contentsOf: page, encoding: .utf8)).contains("data:image/gif;base64,"))

        lines = []
        let carried = ExportCommand(format: .html, jobs: [ExportCommand.Job(input: note, output: page)], embedsOutsideImages: true)
        #expect(await HeadlessExport.export(carried, settings: settings) { lines.append($0) })
        #expect(lines.isEmpty)
        #expect((try String(contentsOf: page, encoding: .utf8)).contains("src=\"data:image/gif;base64,"))
    }

    @Test(arguments: [
        (["--export"], "--export takes pdf or html"), (["--export", "doc", "a.md"], "--export takes pdf or html"),
        (["--export", "pdf"], "--export needs a file"), (["--export", "pdf", "-o", "x.pdf", "a.md", "b.md"], "--output takes one file"),
        (["--export", "pdf", "--output"], "--output takes a file name"), (["--export", "pdf", "--wait", "a.md"], "unknown option --wait"),
    ])
    func refusesAnExportThatMakesNone(_ arguments: [String], _ message: String) {
        #expect(ExportCommand.parse([executable] + arguments, directory: folder) == .invalid(message))
    }

    /// The app's executable run on its own, as the command runs it: it writes the files and ends, without
    /// the app's windows. A file it cannot read is one line on standard error and status 1.
    @Test func exportsWithoutAWindow() async throws {
        let note = try directory.file("note.md", "# Title\n\nExported *words*.\n")
        let html = try await export(["--export", "html", "--", note.path])
        #expect(html.status == 0 && html.errors.isEmpty)
        let page = try String(contentsOf: folder.appendingPathComponent("note.html"), encoding: .utf8)
        #expect(page.contains("<title>note</title>") && page.contains("Exported <em>words</em>."))

        let pdf = try await export(["--export", "pdf", "--output", folder.appendingPathComponent("out.pdf").path, "--", note.path])
        #expect(pdf.status == 0)
        #expect(PDFDocument(url: folder.appendingPathComponent("out.pdf"))?.string?.contains("Exported words.") == true)

        let missing = try await export(["--export", "html", "--", folder.appendingPathComponent("missing.md").path, note.path])
        #expect(missing.status == 1)
        #expect(missing.errors.hasPrefix("uncial: missing.md: "))

        let invalid = try await export(["--export", "doc", note.path])
        #expect(invalid.status == 2 && invalid.errors == "uncial: --export takes pdf or html\n")
    }

    /// Runs this app's executable with `arguments`, away from the test runner: with its environment the
    /// new process would load the tests instead.
    private func export(_ arguments: [String]) async throws -> (status: Int32, errors: String) {
        let process = Process()
        process.executableURL = Bundle.main.executableURL
        process.arguments = arguments
        let inherited = ProcessInfo.processInfo.environment
        process.environment = ["HOME", "USER", "LOGNAME", "PATH", "TMPDIR", "LANG"].reduce(into: [:]) { $0[$1] = inherited[$1] }
        let errors = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        try process.run()
        let deadline = ContinuousClock.now + .seconds(60)
        while process.isRunning, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        guard !process.isRunning else {
            process.terminate()
            Issue.record("the export did not end")
            return (-1, "")
        }
        // WebKit and AppKit write lines of their own there; the command's start with its name.
        let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return (process.terminationStatus, text.split(separator: "\n").filter { $0.hasPrefix("uncial: ") }.map { $0 + "\n" }.joined())
    }
}
