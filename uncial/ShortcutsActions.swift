import AppIntents
import AppKit
import UncialCore
import UniformTypeIdentifiers

// The actions Uncial offers in the Shortcuts app, as App Intents: Convert Markdown and Open in Uncial.
// They run inside the app, which the system launches (in the background, for a conversion) when it is
// not running. `AppIntents` has an `AppShortcut` type of its own, so the app's shortcut table
// (`AppShortcut`) stays out of this file.

/// What Convert Markdown makes.
nonisolated enum ConversionFormat: String, AppEnum {
    case pdf, html

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Format"
    static let caseDisplayRepresentations: [ConversionFormat: DisplayRepresentation] = [.pdf: "PDF", .html: "HTML"]
}

/// Why an action gave no result; Shortcuts shows the text.
nonisolated enum ShortcutsActionError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    /// The input's bytes are no text in any encoding Uncial reads.
    case notText(String)
    /// The input came as data, without a file to open.
    case noFile(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notText(let name): "“\(name)” is not a text file Uncial can read."
        case .noFile(let name): "“\(name)” is not a file on this Mac, so Uncial has nothing to open."
        }
    }
}

/// Convert Markdown: a Markdown file in, a PDF with page numbers or one standalone HTML page out,
/// rendered as File ▸ Export… does it (`DocumentExporter.write`) with the theme, remote-content and
/// attachment settings of the app. Pictures next to the document are found when the input is a file;
/// pictures from outside its folder and its attachments folders go along only when the action's
/// switch says so (off), since a shortcut runs without anyone to ask.
nonisolated struct ConvertMarkdownIntent: AppIntent {
    static let title: LocalizedStringResource = "Convert Markdown"
    static let description = IntentDescription("Renders a Markdown file as Uncial shows it, in the theme chosen in its settings: a PDF with page numbers, or one HTML page that carries its pictures and styles.")
    static let openAppWhenRun = false

    @Parameter(title: "Markdown File", supportedTypeIdentifiers: ["net.daringfireball.markdown", "com.maksimradaev.uncial.markdown", "public.plain-text"])
    @MainActor var file: IntentFile

    @Parameter(title: "Format", default: .pdf)
    @MainActor var format: ConversionFormat

    @Parameter(title: "Include Pictures from Outside the Document’s Folder",
               description: "A document can name any picture on this Mac. Off, only pictures in the document’s folder and its attachments folders go into the result.",
               default: false)
    @MainActor var outsideImages: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Convert \(\.$file) to \(\.$format)") {
            \.$outsideImages
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        // A conversion needs no window: the Open panel of a launch made for it goes.
        LaunchOpenPanel.keepClosedAfterBackgroundLaunch()
        return .result(value: try await Self.convert(file, to: format == .pdf ? .pdf : .html, settings: .shared, embedsOutsideImages: outsideImages))
    }

    /// `file` rendered as `format`, named after it (`note.md` → `note.pdf`).
    @MainActor
    static func convert(_ file: IntentFile, to format: ExportFormat, settings: AppSettings, embedsOutsideImages: Bool = false) async throws -> IntentFile {
        let data = file.data
        let decoded = MarkdownText.read(data)
        // A legacy encoding reads any bytes; text has no NUL in one.
        guard !decoded.isLossy, decoded.encoding == .utf8 || !data.contains(0) else {
            throw ShortcutsActionError.notText(file.filename)
        }
        let snapshot = ExportSnapshot(text: decoded.text, fileURL: file.fileURL, theme: settings.theme, remoteContent: settings.loadsRemoteContent(for: file.fileURL),
                                      attachments: settings.attachmentSearch, customCSS: settings.customCSS, name: file.filename,
                                      embedsOutsideImages: embedsOutsideImages)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("uncial-convert-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let name = format.fileName(for: snapshot.fileName)
        let converted = folder.appendingPathComponent(name)
        try await DocumentExporter.write(snapshot, as: format, to: converted)
        return IntentFile(data: try Data(contentsOf: converted), filename: name, type: format.contentType)
    }
}

/// Open in Uncial: every file in a document window, with the app in front.
nonisolated struct OpenInUncialIntent: AppIntent {
    static let title: LocalizedStringResource = "Open in Uncial"
    static let description = IntentDescription("Opens Markdown files in Uncial, each in its own window.")
    static let openAppWhenRun = true

    @Parameter(title: "Files", supportedTypeIdentifiers: ["net.daringfireball.markdown", "com.maksimradaev.uncial.markdown", "public.plain-text"])
    @MainActor var files: [IntentFile]

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$files) in Uncial")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await Self.open(files) { url in
            _ = try await NSDocumentController.shared.openDocument(withContentsOf: url, display: true)
        }
        return .result()
    }

    /// Hands each file's URL to `opener`, in order; a file that came as data only has none to open.
    @MainActor
    static func open(_ files: [IntentFile], with opener: @MainActor (URL) async throws -> Void) async throws {
        for file in files {
            guard let url = file.fileURL else { throw ShortcutsActionError.noFile(file.filename) }
            try await opener(url)
        }
    }
}
