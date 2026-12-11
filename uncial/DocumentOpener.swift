import AppKit
import UniformTypeIdentifiers

/// Opens the files the system leaves to the app's delegate, and the ones of Open Recent.
///
/// A file of a type the app declares goes through the document controller as ever (the system hands
/// those to the controller itself and the delegate never sees them). Any other file opens as Markdown
/// text: SwiftUI's controller refuses a type it does not know ("Uncial cannot open files in the “data”
/// format", probed 2026-12-11), and what git hands its editor is `COMMIT_EDITMSG`, a file with no
/// extension. Only a file the user names gets here (`open -a Uncial`, the `uncial` command, Open With ▸
/// Other…); the Dock icon and File ▸ Open… still take Markdown alone, since the declared types decide those.
enum DocumentOpener {
    static func open(_ urls: [URL]) {
        urls.forEach { open($0) }
    }

    static func open(_ url: URL) {
        let controller = NSDocumentController.shared
        guard controller.document(for: url) == nil, needsMarkdownType(url, in: controller) else {
            controller.openDocument(withContentsOf: url, display: true) { _, _, error in
                if let error {
                    NSAlert(error: error).runModal()
                }
            }
            return
        }
        do {
            let document = try controller.makeDocument(withContentsOf: url, ofType: UTType.markdown.identifier)
            controller.addDocument(document)
            document.makeWindowControllers()
            document.showWindows()
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    /// Whether `url` is a file the controller has no document class for: one of another type, by its
    /// name or because another app's declaration claims its extension (or, for an extension this copy
    /// declares, because LaunchServices still goes by another copy's declaration). A file that cannot
    /// be read is left to the controller, which says why.
    static func needsMarkdownType(_ url: URL, in controller: NSDocumentController) -> Bool {
        guard let type = try? controller.typeForContents(of: url) else { return false }
        return controller.documentClass(forType: type) == nil
    }
}
