import AppKit
import UncialCore

/// What File ▸ Export… renders: the document as its window has it, unsaved edits included.
nonisolated struct ExportSnapshot: Sendable {
    let text: String
    /// The document's file: relative pictures resolve against it and the export is named after it.
    let fileURL: URL?
    let theme: Theme
    let remoteContent: Bool
    let attachments: AttachmentSearch
    /// The user's own stylesheet, after the theme's (`AppSettings.customCSS`), as in the window.
    var customCSS = ""
    /// An untitled document (File ▸ New): its file is a scratch file, whose folder is no place to offer.
    var isUntitled = false
    /// What text that came without a file is called (a Shortcuts action's input).
    var name: String?
    /// Whether the page carries pictures from outside the document's folder and its attachments folders
    /// too (`ImageInliner`). Off until the reader says so: a document can name any picture on the disk,
    /// at a size nobody notices, and an export is handed on.
    var embedsOutsideImages = false

    /// The document's file name, where the export panel's name starts.
    var fileName: String { isUntitled ? UntitledDocuments.fileName : fileURL?.lastPathComponent ?? name ?? UntitledDocuments.fileName }
    /// The folder the export panel opens in: the document's, or the panel's own choice.
    var directory: URL? { isUntitled ? nil : fileURL?.deletingLastPathComponent() }
    /// The exported page's title: the file name without its extension.
    var title: String { (fileName as NSString).deletingPathExtension }
}

extension ExportSnapshot {
    @MainActor init(model: DocumentViewModel, customCSS: String = "") {
        self.init(text: model.text, fileURL: model.fileURL, theme: model.theme, remoteContent: model.remoteContent, attachments: model.attachmentSearch,
                  customCSS: customCSS, isUntitled: model.isUntitled)
    }
}

/// File ▸ Export… for one document window: the save panel with its Format popup, then the file, one
/// export at a time. A failure shows as an alert on the window.
@Observable
final class DocumentExporter {
    /// The panel is open or a file is being written; the menu item waits.
    private(set) var isRunning = false
    /// Tells the user an export failed (an alert sheet); tests listen here instead.
    @ObservationIgnored var reportError: @MainActor (Error, NSWindow?) -> Void = { error, window in
        DocumentExporter.showAlert(error, window)
    }

    /// Asks where and in which format (the one chosen last comes first), then exports. Pictures the
    /// document shows from outside its own folders are listed in the panel, which asks whether they go
    /// along; they stay out unless its box is checked.
    func run(_ snapshot: ExportSnapshot, settings: AppSettings, window: NSWindow?) {
        guard !isRunning else { return }
        isRunning = true
        Task {
            let outside = await Self.outsideImages(of: snapshot)
            let export = ExportPanel(format: settings.exportFormat, documentName: snapshot.fileName, directory: snapshot.directory, outsideImages: outside)
            export.begin(on: window) { [self] choice in
                guard let choice else {
                    isRunning = false
                    return
                }
                settings.exportFormat = choice.format
                var snapshot = snapshot
                snapshot.embedsOutsideImages = choice.includesOutsideImages
                Task { await self.export(snapshot, as: choice.format, to: choice.url, window: window) }
            }
        }
    }

    /// The picture files `snapshot`'s document shows that lie outside its folder and its attachments
    /// folders: what an export or a print leaves out unless the reader says otherwise. Read off the
    /// main actor, from what cmark makes of the text, so it is there before a panel opens.
    static func outsideImages(of snapshot: ExportSnapshot) async -> [URL] {
        guard let file = snapshot.fileURL else { return [] }
        let text = snapshot.text
        let attachments = snapshot.attachments
        return await Task.detached(priority: .userInitiated) {
            MarkdownRenderer().outsideImages(in: text, baseURL: file, attachments: attachments)
        }.value
    }

    /// Writes `snapshot` to `url`; a failure goes to `reportError`.
    func export(_ snapshot: ExportSnapshot, as format: ExportFormat, to url: URL, window: NSWindow?) async {
        isRunning = true
        defer { isRunning = false }
        do {
            try await Self.write(snapshot, as: format, to: url)
        } catch {
            reportError(error, window)
        }
    }

    /// Renders `snapshot` to leave the app and writes it: an HTML page that follows its reader's light
    /// or dark with this Mac's system colors (other browsers know none of WebKit's), or a light PDF.
    /// Diagrams only mermaid.js draws come from the diagram stage first, as for the window's page.
    /// Returns the pictures from outside the document's folders that were left out: all of them unless
    /// the snapshot `embedsOutsideImages`.
    @discardableResult
    static func write(_ snapshot: ExportSnapshot, as format: ExportFormat, to url: URL) async throws -> [URL] {
        // Off the main actor, as the window's render does it (PERF-8): beautiful-mermaid lays a large
        // flowchart out for a second and more, and a context first made on the main thread leaves its
        // collector's timers there, where they wait out every later layout (probed 2026-09-29).
        let text = snapshot.text
        let sources = await Task.detached(priority: .userInitiated) { MermaidRenderer.unsupportedFences(in: text) }.value
        let diagrams = sources.isEmpty ? [:] : await DiagramWebRenderer.shared.render(sources, theme: snapshot.theme)
        let appearance: PageAppearance = format == .pdf ? .light : .system
        let systemColors = format == .html ? SystemColorResolver.current() : nil
        let page = await Task.detached(priority: .userInitiated) {
            MarkdownRenderer().exportPage(snapshot.text, title: snapshot.title, baseURL: snapshot.fileURL, theme: snapshot.theme, diagrams: diagrams,
                                          remoteContent: snapshot.remoteContent, attachments: snapshot.attachments,
                                          appearance: appearance, systemColors: systemColors, customCSS: snapshot.customCSS,
                                          embedsOutsideImages: snapshot.embedsOutsideImages)
        }.value
        switch format {
        case .html:
            try Data(page.html.utf8).write(to: url, options: .atomic)
        case .pdf:
            try await PDFExporter().write(html: page.html, title: snapshot.title, remoteContent: snapshot.remoteContent, to: url)
        }
        return page.omittedImages
    }

    /// Tells the user a print failed; tests listen here instead.
    @ObservationIgnored var reportPrintError: @MainActor (Error, NSWindow?) -> Void = { error, window in
        DocumentExporter.showAlert(error, window, message: String(localized: "Couldn’t Print"))
    }
    /// Prints a snapshot through the print panel (`DocumentPrinter`); tests print in its place.
    @ObservationIgnored var printDocument: @MainActor (ExportSnapshot, NSWindow?) async throws -> Void = { snapshot, window in
        try await DocumentPrinter().print(snapshot, on: window)
    }

    /// Asks whether the pictures a document shows from outside its own folders go onto the printed
    /// pages (the document's name comes along); tests answer in its place.
    @ObservationIgnored var askAboutOutsideImages: @MainActor ([URL], String, NSWindow?) async -> OutsideImages.Answer = { images, name, window in
        await OutsideImages.ask(about: images, in: name, on: window)
    }

    /// File ▸ Print…: the document's numbered PDF, as an export writes it, through the print panel on a
    /// sheet over `window`. One at a time with exports: both wait on `isRunning`. The print panel saves
    /// a PDF too, so pictures from outside the document's folders are asked about first, as an export
    /// asks in its panel.
    func print(_ snapshot: ExportSnapshot, window: NSWindow?) {
        guard !isRunning else { return }
        isRunning = true
        Task {
            defer { isRunning = false }
            var snapshot = snapshot
            let outside = await Self.outsideImages(of: snapshot)
            if !outside.isEmpty {
                switch await askAboutOutsideImages(outside, snapshot.fileName, window) {
                case .cancel: return
                case .include: snapshot.embedsOutsideImages = true
                case .leaveOut: break
                }
            }
            do {
                try await printDocument(snapshot, window)
            } catch {
                reportPrintError(error, window)
            }
        }
    }

    private static func showAlert(_ error: Error, _ window: NSWindow?, message: String = String(localized: "Couldn’t Export")) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = error.localizedDescription
        if let window {
            alert.beginSheetModal(for: window)
        } else {
            alert.runModal()
        }
    }
}
