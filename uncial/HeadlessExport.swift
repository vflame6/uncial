import AppKit
import UncialCore

/// `Uncial --export pdf|html [--output OUT] [--] FILE…`: what the `uncial` command runs the app's
/// executable with, to export files without opening a window.
struct ExportCommand: Equatable {
    /// One file to render and where its export goes.
    struct Job: Equatable {
        let input: URL
        let output: URL
    }

    let format: ExportFormat
    let jobs: [Job]

    enum Parsed: Equatable {
        /// No `--export` among the arguments: the app starts as usual.
        case none
        case export(ExportCommand)
        /// `--export` with arguments that make no export; the text says why.
        case invalid(String)
    }

    /// Reads a process's arguments, the executable's path first. Only an explicit `--export` makes an
    /// export: LaunchServices and Xcode's test runner pass arguments of their own (`-NSDocumentRevisionsDebugMode
    /// YES`, `-ApplePersistenceIgnoreState YES`), which mean nothing here. Relative paths are taken from
    /// `directory`. Without `--output` a file's export goes next to it, under its name with the format's
    /// extension (`ExportFormat.fileName(for:)`); `--output` names the export of a single file.
    static func parse(_ arguments: [String], directory: URL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)) -> Parsed {
        let rest = Array(arguments.dropFirst())
        guard rest.contains(where: { $0 == "--export" || $0.hasPrefix("--export=") }) else { return .none }
        var formatName: String?
        var output: String?
        var files: [String] = []
        var takesOptions = true
        var index = 0
        /// The value of the option at `index`: what follows its `=`, or the next argument.
        func value(of option: String) -> String? {
            if rest[index].hasPrefix(option + "=") {
                return String(rest[index].dropFirst(option.count + 1))
            }
            index += 1
            return index < rest.count ? rest[index] : nil
        }
        while index < rest.count {
            let argument = rest[index]
            if !takesOptions || !argument.hasPrefix("-") || argument == "-" {
                files.append(argument)
            } else if argument == "--" {
                takesOptions = false
            } else if argument == "--export" || argument.hasPrefix("--export=") {
                formatName = value(of: "--export") ?? ""
            } else if argument == "-o" || argument == "--output" || argument.hasPrefix("--output=") {
                guard let path = value(of: "--output"), !path.isEmpty else { return .invalid("--output takes a file name") }
                output = path
            } else {
                return .invalid("unknown option \(argument)")
            }
            index += 1
        }
        guard let format = formatName.flatMap(ExportFormat.init(rawValue:)) else { return .invalid("--export takes pdf or html") }
        guard !files.isEmpty else { return .invalid("--export needs a file") }
        guard output == nil || files.count == 1 else { return .invalid("--output takes one file") }
        func url(_ path: String) -> URL {
            URL(fileURLWithPath: path, relativeTo: directory).absoluteURL
        }
        let jobs = files.map { file in
            let input = url(file)
            return Job(input: input, output: output.map(url) ?? input.deletingLastPathComponent().appendingPathComponent(format.fileName(for: input.lastPathComponent)))
        }
        return .export(ExportCommand(format: format, jobs: jobs))
    }
}

/// Runs an `ExportCommand` in a process that shows nothing.
enum HeadlessExport {
    /// Exports under an application without a Dock icon, a menu bar or a window on screen (WebKit prints
    /// the PDF and draws the diagrams only mermaid.js draws, and it needs one running), then ends the
    /// process: 0 when every file was written, 1 otherwise.
    static func run(_ command: ExportCommand) -> Never {
        let application = NSApplication.shared
        application.setActivationPolicy(.prohibited)
        Task { @MainActor in
            exit(await export(command) ? 0 : 1)
        }
        application.run()
        exit(1)
    }

    /// Writes every job as File ▸ Export… would write the file's saved text: in the app's theme, with
    /// its remote-content and attachment settings. A failure is reported as one line and the rest still
    /// export; false when any failed.
    static func export(_ command: ExportCommand, settings: AppSettings? = nil,
                       report: (String) -> Void = { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }) async -> Bool {
        let settings = settings ?? .shared
        var succeeded = true
        for job in command.jobs {
            do {
                let text = MarkdownText.read(try Data(contentsOf: job.input)).text
                let snapshot = ExportSnapshot(text: text, fileURL: job.input, theme: settings.theme, remoteContent: settings.loadRemoteContent,
                                              attachments: settings.attachmentSearch, customCSS: settings.customCSS)
                try await DocumentExporter.write(snapshot, as: command.format, to: job.output)
            } catch {
                report("uncial: \(job.input.lastPathComponent): \(error.localizedDescription)")
                succeeded = false
            }
        }
        return succeeded
    }
}
