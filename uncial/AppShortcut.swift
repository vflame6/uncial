import SwiftUI

/// Every keyboard shortcut the app offers, including the ones macOS provides. Menus bind the
/// custom ones from here; the Shortcuts settings tab lists all of them, so the two never drift.
enum AppShortcut: CaseIterable, Identifiable {
    case newDocument, open, save, export, print, close, closeAll
    case outline
    case readOnly, livePreview, splitView, rawEditor, toggleEditorMode, reload, zoomIn, zoomOut, actualSize
    case find, findAndReplace, findNext, findPrevious, useSelectionForFind
    case bold, italic, strikethrough, inlineCode, link, increaseHeadingLevel, decreaseHeadingLevel
    case bulletList, numberedList, taskList, markAsDone, indent, outdent, moveLineUp, moveLineDown
    case settings, quit

    var id: Self { self }

    var title: String {
        switch self {
        case .newDocument: String(localized: "New")
        case .open: String(localized: "Open…")
        case .save: String(localized: "Save")
        case .export: String(localized: "Export…")
        case .print: String(localized: "Print…")
        case .close: String(localized: "Close")
        case .closeAll: String(localized: "Close All")
        case .outline: String(localized: "Show Outline")
        case .readOnly: String(localized: "Read Only")
        case .livePreview: String(localized: "Live Preview")
        case .splitView: String(localized: "Split View")
        case .rawEditor: String(localized: "Raw Editor")
        case .toggleEditorMode: String(localized: "Toggle Editor Mode")
        case .reload: String(localized: "Reload")
        case .zoomIn: String(localized: "Zoom In")
        case .zoomOut: String(localized: "Zoom Out")
        case .actualSize: String(localized: "Actual Size")
        case .find: String(localized: "Find…")
        case .findAndReplace: String(localized: "Find and Replace…")
        case .findNext: String(localized: "Find Next")
        case .findPrevious: String(localized: "Find Previous")
        case .useSelectionForFind: String(localized: "Use Selection for Find")
        case .bold: String(localized: "Bold")
        case .italic: String(localized: "Italic")
        case .strikethrough: String(localized: "Strikethrough")
        case .inlineCode: String(localized: "Inline Code")
        case .link: String(localized: "Link")
        case .increaseHeadingLevel: String(localized: "Increase Heading Level")
        case .decreaseHeadingLevel: String(localized: "Decrease Heading Level")
        case .bulletList: String(localized: "Bulleted List")
        case .numberedList: String(localized: "Numbered List")
        case .taskList: String(localized: "Task List")
        case .markAsDone: String(localized: "Mark as Done")
        case .indent: String(localized: "Indent")
        case .outdent: String(localized: "Outdent")
        case .moveLineUp: String(localized: "Move Line Up")
        case .moveLineDown: String(localized: "Move Line Down")
        case .settings: String(localized: "Settings…")
        case .quit: String(localized: "Quit Uncial")
        }
    }

    var section: String {
        switch self {
        case .newDocument, .open, .save, .export, .print, .close, .closeAll: "File"
        case .outline: "View"
        case .readOnly, .livePreview, .splitView, .rawEditor, .toggleEditorMode, .reload, .zoomIn, .zoomOut, .actualSize: "View"
        case .find, .findAndReplace, .findNext, .findPrevious, .useSelectionForFind: "Edit"
        case .bold, .italic, .strikethrough, .inlineCode, .link, .increaseHeadingLevel, .decreaseHeadingLevel,
             .bulletList, .numberedList, .taskList, .markAsDone, .indent, .outdent, .moveLineUp, .moveLineDown: "Format"
        case .settings, .quit: "Uncial"
        }
    }

    var key: KeyEquivalent {
        switch self {
        case .newDocument: "n"
        case .open: "o"
        case .save: "s"
        case .export: "e"
        case .print: "p"
        case .close: "w"
        case .closeAll: "w"
        case .outline: "o"
        case .readOnly: "1"
        case .livePreview: "2"
        case .splitView: "3"
        case .rawEditor: "4"
        case .toggleEditorMode: "e"
        case .reload: "r"
        case .zoomIn: "="
        case .zoomOut: "-"
        case .actualSize: "0"
        case .find, .findAndReplace: "f"
        case .findNext, .findPrevious: "g"
        case .useSelectionForFind: "e"
        case .bold: "b"
        case .italic: "i"
        case .strikethrough: "x"
        case .inlineCode: "c"
        case .link: "k"
        case .increaseHeadingLevel, .indent: "]"
        case .decreaseHeadingLevel, .outdent: "["
        case .bulletList: "7"
        case .numberedList: "9"
        case .taskList: "l"
        case .markAsDone: "u"
        case .moveLineUp: .upArrow
        case .moveLineDown: .downArrow
        case .settings: ","
        case .quit: "q"
        }
    }

    var modifiers: EventModifiers {
        switch self {
        case .readOnly, .livePreview, .splitView, .rawEditor: [.command, .option]
        case .outline: [.command, .shift]
        case .toggleEditorMode, .findPrevious, .strikethrough, .inlineCode, .bulletList, .numberedList, .taskList, .markAsDone: [.command, .shift]
        case .closeAll, .findAndReplace, .export, .increaseHeadingLevel, .decreaseHeadingLevel: [.command, .option]
        case .moveLineUp, .moveLineDown: [.command, .control]
        default: .command
        }
    }

    /// Menu-style rendering in the standard ⌃⌥⇧⌘ order, e.g. "⌥⌘1"; an arrow key as its arrow.
    var display: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        switch key.character {
        case KeyEquivalent.upArrow.character: return text + "↑"
        case KeyEquivalent.downArrow.character: return text + "↓"
        default: return text + String(key.character).uppercased()
        }
    }

    /// Section titles in declaration order, without duplicates.
    static var sections: [String] {
        var seen: [String] = []
        for shortcut in allCases where !seen.contains(shortcut.section) {
            seen.append(shortcut.section)
        }
        return seen
    }

    static func shortcuts(in section: String) -> [AppShortcut] {
        allCases.filter { $0.section == section }
    }
}

extension AppShortcut {
    /// The shortcut of a Format command, and with it the command's title in the menu.
    init(_ command: FormattingCommands.Command) {
        self = switch command {
        case .bold: .bold
        case .italic: .italic
        case .strikethrough: .strikethrough
        case .inlineCode: .inlineCode
        case .link: .link
        case .increaseHeadingLevel: .increaseHeadingLevel
        case .decreaseHeadingLevel: .decreaseHeadingLevel
        case .bulletList: .bulletList
        case .numberedList: .numberedList
        case .taskList: .taskList
        case .toggleTaskDone: .markAsDone
        case .indent: .indent
        case .outdent: .outdent
        case .moveLineUp: .moveLineUp
        case .moveLineDown: .moveLineDown
        }
    }
}

extension View {
    func keyboardShortcut(_ shortcut: AppShortcut) -> some View {
        keyboardShortcut(shortcut.key, modifiers: shortcut.modifiers)
    }
}
