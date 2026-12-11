import Testing
@testable import Uncial

@MainActor
@Suite struct AppShortcutTests {
    @Test func displaysAreUniqueAndNonEmpty() {
        let displays = AppShortcut.allCases.map(\.display)
        #expect(Set(displays).count == displays.count)
        #expect(displays.allSatisfy { !$0.isEmpty })
    }

    @Test func formatsModifiersInMenuOrder() {
        #expect(AppShortcut.toggleEditorMode.display == "⇧⌘E")
        #expect(AppShortcut.livePreview.display == "⌥⌘2")
        #expect(AppShortcut.reload.display == "⌘R")
        #expect(AppShortcut.outline.display == "⇧⌘O")
    }

    /// Find, zoom and Settings keep the keys every Mac app gives them.
    @Test func standardCommandsKeepTheSystemsShortcuts() {
        #expect(AppShortcut.find.display == "⌘F")
        #expect(AppShortcut.findAndReplace.display == "⌥⌘F")
        #expect(AppShortcut.findNext.display == "⌘G")
        #expect(AppShortcut.findPrevious.display == "⇧⌘G")
        #expect(AppShortcut.useSelectionForFind.display == "⌘E")
        #expect(AppShortcut.zoomIn.display == "⌘=" && AppShortcut.zoomOut.display == "⌘-" && AppShortcut.actualSize.display == "⌘0")
        #expect(AppShortcut.settings.display == "⌘,")
    }

    /// Print has ⌘P, as in every Mac app; Export gave it up for ⌥⌘E. New opens a window at once, so
    /// its title has no ellipsis.
    @Test func printOwnsCommandPAndNewOpensAtOnce() {
        #expect(AppShortcut.print.display == "⌘P" && AppShortcut.print.title == "Print…")
        #expect(AppShortcut.export.display == "⌥⌘E" && AppShortcut.export.title == "Export…")
        #expect(AppShortcut.newDocument.display == "⌘N" && AppShortcut.newDocument.title == "New")
    }

    /// The Shortcuts tab lists the table by menu, in menu order.
    @Test func sectionsKeepMenuOrder() {
        #expect(AppShortcut.sections == ["File", "View", "Edit", "Format", "Uncial"])
        #expect(AppShortcut.shortcuts(in: "File") == [.newDocument, .open, .save, .export, .print, .close, .closeAll])
        #expect(AppShortcut.shortcuts(in: "View") == [.outline, .readOnly, .livePreview, .splitView, .rawEditor, .toggleEditorMode, .reload, .zoomIn, .zoomOut, .actualSize])
        #expect(AppShortcut.shortcuts(in: "Edit") == [.find, .findAndReplace, .findNext, .findPrevious, .useSelectionForFind])
        // Format lists its commands as its menu has them.
        #expect(AppShortcut.shortcuts(in: "Format") == FormattingCommands.Command.allCases.map { AppShortcut($0) })
    }

    /// Every Format command has its shortcut: the Mac's own for bold, italic and a link, Notes' for the
    /// lists and for moving lines, brackets for what goes deeper. An arrow key shows as its arrow.
    @Test func formatCommandsShowTheirShortcuts() {
        let displays = FormattingCommands.Command.allCases.map { AppShortcut($0).display }
        #expect(displays == ["⌘B", "⌘I", "⇧⌘X", "⇧⌘C", "⌘K", "⌥⌘]", "⌥⌘[", "⇧⌘7", "⇧⌘9", "⇧⌘L", "⇧⌘U", "⌘]", "⌘[", "⌃⌘↑", "⌃⌘↓"])
    }
}
