import AppKit
import UniformTypeIdentifiers

/// File ▸ New: opens an empty window at once, on a scratch file of its own (`UntitledDocuments`: a
/// viewer scene has no untitled documents), and asks where the document goes when it is first saved.
enum NewDocumentCommand {
    /// Opens a new untitled document. A scratch file that cannot be made or opened is reported.
    static func run(untitled: UntitledDocuments = .shared) {
        let scratch: URL
        do {
            scratch = try untitled.makeScratch()
        } catch {
            NSAlert(error: error).runModal()
            return
        }
        NSDocumentController.shared.openDocument(withContentsOf: scratch, display: true) { _, _, error in
            if let error {
                untitled.discard(scratch)
                NSAlert(error: error).runModal()
            }
        }
    }

    /// The save panel of an untitled document's first save, named `Untitled.md`.
    static func makeLocationPanel() -> NSSavePanel {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = UntitledDocuments.fileName
        panel.allowedContentTypes = [.markdown, .markdownVariant]
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        return panel
    }

    /// Asks on a sheet over `window` where an untitled document is saved: the file, nil on Cancel.
    static func askLocation(in window: NSWindow) async -> URL? {
        let panel = makeLocationPanel()
        return await withCheckedContinuation { continuation in
            panel.beginSheetModal(for: window) { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
        }
    }
}
