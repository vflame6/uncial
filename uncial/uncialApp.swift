import SwiftUI

struct UncialApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @FocusedValue(\.reloadDocument) private var reloadDocument
    @FocusedValue(\.saveDocument) private var saveDocument
    @FocusedValue(\.exportDocument) private var exportDocument
    @FocusedValue(\.printDocument) private var printDocument
    @FocusedValue(\.editorMode) private var editorMode
    @FocusedValue(\.findInDocument) private var findInDocument
    @FocusedValue(\.formatDocument) private var formatDocument

    var body: some Scene {
        DocumentGroup(viewing: MarkdownDocument.self) { configuration in
            DocumentView(document: configuration.document, fileURL: configuration.fileURL)
        }
        .defaultSize(width: 1000, height: 760)
        .commands {
            // The stock About panel shows only name and version; this one credits the author.
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppInfo().name)") { AboutPanel.show() }
            }
            // An untitled document at once; its first save asks where (`UntitledDocuments`).
            CommandGroup(before: .newItem) {
                Button("New") { NewDocumentCommand.run() }
                    .keyboardShortcut(.newDocument)
            }
            // The stock group also carries Save As…, Duplicate, Rename…, Move To… and Revert To, which
            // act on NSDocument's read-only copy of the text. Edits are written through by the model.
            CommandGroup(replacing: .saveItem) {
                Button("Close") { NSApp.keyWindow?.performClose(nil) }
                    .keyboardShortcut(.close)
                Button("Close All") {
                    for window in NSApp.windows where window.isVisible && window.styleMask.contains(.closable) {
                        window.performClose(nil)
                    }
                }
                .keyboardShortcut(.closeAll)
                Divider()
                Button("Save") { saveDocument?.run() }
                    .keyboardShortcut(.save)
                    .disabled(saveDocument == nil)
            }
            // File ▸ Export… and Print… in the place of SwiftUI's Print… and Page Setup…: the document cannot
            // print itself, its PDF can (`DocumentPrinter`). In one group: a group of their own next to an
            // emptied print group left a separator at the menu's end.
            CommandGroup(replacing: .printItem) {
                Button("Export…") { exportDocument?.run() }
                    .keyboardShortcut(.export)
                    .disabled(exportDocument == nil || exportDocument?.isRunning == true)
                Button("Print…") { printDocument?.run() }
                    .keyboardShortcut(.print)
                    .disabled(printDocument == nil || printDocument?.isRunning == true)
            }
            // SwiftUI's Edit menu has no Find items; these drive the source editor's find bar (replace
            // row included) or, in Read Only, the rendered page's own bar.
            CommandGroup(after: .pasteboard) {
                Menu("Find") {
                    findItem(.find, .showFindInterface)
                    findItem(.findAndReplace, .showReplaceInterface)
                    findItem(.findNext, .nextMatch)
                    findItem(.findPrevious, .previousMatch)
                    findItem(.useSelectionForFind, .setSearchString)
                }
            }
            CommandGroup(after: .toolbar) {
                OutlineCommand(isAvailable: editorMode != nil)
                Divider()
                ForEach(EditorMode.allCases) { mode in
                    Toggle(mode.title, isOn: Binding(
                        get: { editorMode?.wrappedValue == mode },
                        set: { if $0 { editorMode?.wrappedValue = mode } }
                    ))
                    .keyboardShortcut(mode.shortcut)
                    .disabled(editorMode == nil)
                }
                Button("Toggle Editor Mode") {
                    if let editorMode {
                        editorMode.wrappedValue = editorMode.wrappedValue.next
                    }
                }
                .keyboardShortcut(.toggleEditorMode)
                .disabled(editorMode == nil)
                Divider()
                Button("Reload") { reloadDocument?.run() }
                    .keyboardShortcut(.reload)
                    .disabled(reloadDocument == nil)
                Divider()
                Button("Zoom In") { AppSettings.shared.zoomIn() }
                    .keyboardShortcut(.zoomIn)
                Button("Zoom Out") { AppSettings.shared.zoomOut() }
                    .keyboardShortcut(.zoomOut)
                Button("Actual Size") { AppSettings.shared.resetTextSize() }
                    .keyboardShortcut(.actualSize)
            }
            // The editor's Markdown commands (`FormattingCommands`), group by group; off without an editor pane.
            CommandMenu("Format") {
                ForEach(Array(FormattingCommands.Command.menuGroups.enumerated()), id: \.offset) { index, group in
                    if index > 0 { Divider() }
                    ForEach(group, id: \.self) { command in
                        formatItem(command)
                    }
                }
            }
        }

        Settings {
            SettingsView()
        }
    }

    private func formatItem(_ command: FormattingCommands.Command) -> some View {
        let shortcut = AppShortcut(command)
        return Button(shortcut.title) { formatDocument?.perform(command) }
            .keyboardShortcut(shortcut)
            .disabled(formatDocument == nil)
    }

    private func findItem(_ shortcut: AppShortcut, _ action: NSTextFinder.Action) -> some View {
        let unavailable = findInDocument == nil || (action == .showReplaceInterface && findInDocument?.supportsReplace == false)
        return Button(shortcut.title) { findInDocument?.perform(action) }
            .keyboardShortcut(shortcut)
            .disabled(unavailable)
    }
}

/// View ▸ Show Outline, Hide Outline while it shows: one setting for every window
/// (`AppSettings.showOutline`). A view of its own, so that its title follows the setting.
private struct OutlineCommand: View {
    /// A document window has the focus.
    let isAvailable: Bool
    private let settings = AppSettings.shared

    var body: some View {
        Button(settings.showOutline ? "Hide Outline" : AppShortcut.outline.title) { settings.showOutline.toggle() }
            .keyboardShortcut(.outline)
            .disabled(!isAvailable)
    }
}
