import AppKit
import SwiftUI

/// Re-reads and re-renders the focused document (View ▸ Reload).
struct ReloadAction {
    let run: @MainActor () -> Void
}

/// Writes the focused document now (File ▸ Save).
struct SaveAction {
    let run: @MainActor () -> Void
}

/// Exports the focused document as PDF or HTML (File ▸ Export…); `isRunning` while its panel is open
/// or its file is being written.
struct ExportAction {
    let isRunning: Bool
    let run: @MainActor () -> Void
}

/// Prints the focused document (File ▸ Print…); `isRunning` while it, or an export of that window, runs.
struct PrintAction {
    let isRunning: Bool
    let run: @MainActor () -> Void
}

/// Drives the focused window's find bar (Edit ▸ Find): the source editor's when one is visible,
/// otherwise the rendered page's, which cannot replace.
struct FindAction {
    let supportsReplace: Bool
    let perform: @MainActor (NSTextFinder.Action) -> Void
}

/// Applies a Format menu command to the focused window's editor; there only while an editor pane shows.
struct FormatAction {
    let perform: @MainActor (FormattingCommands.Command) -> Void
}

private struct ReloadDocumentKey: FocusedValueKey {
    typealias Value = ReloadAction
}

private struct SaveDocumentKey: FocusedValueKey {
    typealias Value = SaveAction
}

private struct ExportDocumentKey: FocusedValueKey {
    typealias Value = ExportAction
}

private struct PrintDocumentKey: FocusedValueKey {
    typealias Value = PrintAction
}

private struct EditorModeKey: FocusedValueKey {
    typealias Value = Binding<EditorMode>
}

private struct FindInDocumentKey: FocusedValueKey {
    typealias Value = FindAction
}

private struct FormatDocumentKey: FocusedValueKey {
    typealias Value = FormatAction
}

extension FocusedValues {
    var reloadDocument: ReloadAction? {
        get { self[ReloadDocumentKey.self] }
        set { self[ReloadDocumentKey.self] = newValue }
    }

    var saveDocument: SaveAction? {
        get { self[SaveDocumentKey.self] }
        set { self[SaveDocumentKey.self] = newValue }
    }

    var exportDocument: ExportAction? {
        get { self[ExportDocumentKey.self] }
        set { self[ExportDocumentKey.self] = newValue }
    }

    var printDocument: PrintAction? {
        get { self[PrintDocumentKey.self] }
        set { self[PrintDocumentKey.self] = newValue }
    }

    var editorMode: Binding<EditorMode>? {
        get { self[EditorModeKey.self] }
        set { self[EditorModeKey.self] = newValue }
    }

    var findInDocument: FindAction? {
        get { self[FindInDocumentKey.self] }
        set { self[FindInDocumentKey.self] = newValue }
    }

    var formatDocument: FormatAction? {
        get { self[FormatDocumentKey.self] }
        set { self[FormatDocumentKey.self] = newValue }
    }
}
