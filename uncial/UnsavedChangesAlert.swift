import AppKit

/// The sheets a manually saved document shows before unsaved edits could be lost: the standard
/// Save / Cancel / Don't Save question when a window closes or the app quits, and a Revert / Cancel
/// question before View ▸ Reload adopts the disk text, and the Keep My Edits / Reload question when
/// another program changed the file (the Ask policy).
enum UnsavedChangesAlert {
    enum Choice: Equatable {
        case save, discard, cancel
    }

    /// Buttons in AppKit's own order: Save (default) and Cancel on the right, Don't Save (⌘D) at the left.
    static func makeAlert(documentName: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "Do you want to save the changes made to the document “\(documentName)”?")
        alert.informativeText = String(localized: "Your changes will be lost if you don’t save them.")
        alert.addButton(withTitle: String(localized: "Save"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        let discard = alert.addButton(withTitle: String(localized: "Don't Save"))
        discard.hasDestructiveAction = true
        discard.keyEquivalent = "d"
        discard.keyEquivalentModifierMask = .command
        return alert
    }

    static func makeRevertAlert(documentName: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "Do you want to revert to the saved version of “\(documentName)”?")
        alert.informativeText = String(localized: "Your unsaved changes will be lost.")
        alert.addButton(withTitle: String(localized: "Revert"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert
    }

    /// The file changed under a window with unsaved edits (the Ask policy): Keep My Edits (default)
    /// or Reload, which drops them.
    static func makeExternalChangeAlert(documentName: String) -> NSAlert {
        let alert = NSAlert()
        alert.messageText = String(localized: "The file “\(documentName)” was changed by another application.")
        alert.informativeText = String(localized: "This window has unsaved edits. Keep them, and the file’s new contents are replaced when you save; or reload the file and lose the edits.")
        alert.addButton(withTitle: String(localized: "Keep My Edits"))
        let reload = alert.addButton(withTitle: String(localized: "Reload"))
        reload.hasDestructiveAction = true
        return alert
    }

    static func choice(for response: NSApplication.ModalResponse) -> Choice {
        switch response {
        case .alertFirstButtonReturn: .save
        case .alertThirdButtonReturn: .discard
        default: .cancel
        }
    }

    /// Asks on a sheet over `window` and returns the choice.
    static func ask(documentName: String, in window: NSWindow) async -> Choice {
        await withCheckedContinuation { continuation in
            makeAlert(documentName: documentName).beginSheetModal(for: window) { response in
                continuation.resume(returning: choice(for: response))
            }
        }
    }

    /// Keep the edits or reload the file, asked on a sheet over `window`.
    static func askExternalChange(documentName: String, in window: NSWindow) async -> ExternalChangeChoice {
        await withCheckedContinuation { continuation in
            makeExternalChangeAlert(documentName: documentName).beginSheetModal(for: window) { response in
                continuation.resume(returning: response == .alertSecondButtonReturn ? .reload : .keepLocal)
            }
        }
    }

    /// Whether the user confirmed dropping the unsaved edits.
    static func confirmRevert(documentName: String, in window: NSWindow) async -> Bool {
        await withCheckedContinuation { continuation in
            makeRevertAlert(documentName: documentName).beginSheetModal(for: window) { response in
                continuation.resume(returning: response == .alertFirstButtonReturn)
            }
        }
    }
}
