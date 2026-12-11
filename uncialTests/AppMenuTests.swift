import AppKit
import SwiftUI
import Testing
@testable import Uncial

/// The menus SwiftUI builds from `UncialApp`'s commands, as the test host (the app itself) shows them.
@MainActor
@Suite struct AppMenuTests {
    private func fileMenu() throws -> NSMenu {
        try #require(NSApp.mainMenu?.items.first { $0.title == "File" }?.submenu)
    }

    /// What opening `menu` does: its delegate (SwiftUI, for the menu bar's menus) updates the items, then
    /// AppKit validates them.
    private func open(_ menu: NSMenu) {
        menu.delegate?.menuNeedsUpdate?(menu)
        menu.delegate?.menuWillOpen?(menu)
        menu.update()
        menu.delegate?.menuDidClose?(menu)
    }

    /// The File menu reads New, Open…, Open Recent ▸ however often SwiftUI updates it, which it does each
    /// time the menu opens. On macOS 27.2 the first update showed `DocumentGroup(viewing:)`'s disabled stock
    /// New again (the app hid it once, at launch) and swapped Open Recent for an untitled “NSMenuItem”.
    /// The one New that shows is the app's, on ⌘N: the stock one could never open anything.
    @Test func fileMenuKeepsItsDocumentItemsThroughUpdates() throws {
        let file = try fileMenu()
        open(file)
        open(file)
        let visible = file.items.filter { !$0.isHidden }
        #expect(visible.map(\.title) == ["New", "Open…", "Open Recent", "", "Close", "Close All", "", "Save", "", "Export…", "Print…"])
        #expect(visible.first?.action != #selector(NSDocumentController.newDocument(_:)))
        #expect(visible.first?.keyEquivalent == "n" && visible.first?.keyEquivalentModifierMask == .command)
        let recent = try #require(visible.first { $0.title == "Open Recent" }?.submenu)
        open(recent)
        #expect(recent.items.last?.title == "Clear Menu")
    }

    /// View ▸ Show Outline (Hide Outline while it shows) on ⇧⌘O, ahead of the modes and apart from them.
    @Test func viewMenuTogglesTheOutline() throws {
        let view = try #require(NSApp.mainMenu?.items.first { $0.title == "View" }?.submenu)
        open(view)
        let index = try #require(view.items.firstIndex { ["Show Outline", "Hide Outline"].contains($0.title) })
        let outline = view.items[index]
        #expect(outline.keyEquivalent.lowercased() == "o")
        #expect(outline.keyEquivalentModifierMask.intersection([.command, .shift, .option, .control]) == [.command, .shift])
        #expect(view.items[index + 1].isSeparatorItem)
        #expect(view.items[index + 2].title == "Read Only")
        let items = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] } ?? []
        #expect(items.filter { $0.keyEquivalent.lowercased() == "o" && $0.keyEquivalentModifierMask.contains([.command, .shift]) }.count == 1)
    }

    /// The Format menu holds every command, group by group, each on its shortcut. A digit keeps its key
    /// with ⇧ in the mask (the character ⇧ makes of it depends on the keyboard), and an arrow is the
    /// arrow's function key.
    @Test func formatMenuCarriesEveryCommandOnItsShortcut() throws {
        let format = try #require(NSApp.mainMenu?.items.first { $0.title == "Format" }?.submenu)
        open(format)
        let groups = FormattingCommands.Command.menuGroups.map { $0.map { AppShortcut($0).title } }
        #expect(format.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "" : $0.title } == Array(groups.joined(separator: [""])))
        /// A key equivalent as AppKit matches it: an uppercase letter stands for the letter with ⇧.
        func equivalent(_ key: String, _ mask: NSEvent.ModifierFlags) -> String {
            let shifted = key != key.lowercased()
            let flags = mask.union(shifted ? .shift : [])
            let names: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
            return names.filter { flags.contains($0.0) }.map(\.1).joined() + key.lowercased().unicodeScalars.map { String($0.value, radix: 16) }.joined(separator: " ")
        }
        var expected: [String: String] = [:]
        var found: [String: String] = [:]
        for shortcut in AppShortcut.shortcuts(in: "Format") {
            var mask: NSEvent.ModifierFlags = []
            if shortcut.modifiers.contains(.control) { mask.insert(.control) }
            if shortcut.modifiers.contains(.option) { mask.insert(.option) }
            if shortcut.modifiers.contains(.shift) { mask.insert(.shift) }
            if shortcut.modifiers.contains(.command) { mask.insert(.command) }
            expected[shortcut.title] = equivalent(String(shortcut.key.character), mask)
            let item = try #require(format.items.first { $0.title == shortcut.title })
            found[shortcut.title] = equivalent(item.keyEquivalent, item.keyEquivalentModifierMask.intersection([.control, .option, .shift, .command]))
        }
        #expect(found == expected)
        #expect(found["Bulleted List"] == "⇧⌘37" && found["Move Line Up"] == "⌃⌘f700")
        // No key is taken twice in the menu bar, submenus (Edit ▸ Find) included.
        func items(of menu: NSMenu?) -> [NSMenuItem] {
            (menu?.items ?? []).flatMap { [$0] + items(of: $0.submenu) }
        }
        let all = items(of: NSApp.mainMenu).filter { !$0.keyEquivalent.isEmpty }
            .map { equivalent($0.keyEquivalent, $0.keyEquivalentModifierMask.intersection([.control, .option, .shift, .command])) }
        #expect(Set(all).count == all.count, "a shortcut is on two menu items: \(Dictionary(grouping: all, by: { $0 }).filter { $0.value.count > 1 }.keys.sorted())")
    }

    /// The File menu ends with Export… on ⌥⌘E and the app's own Print… on ⌘P, which prints the
    /// document's PDF: SwiftUI's Print… and Page Setup… are gone (a viewer's document cannot print
    /// itself), ⌘P has one owner, and no separator dangles at the end.
    @Test func fileMenuEndsWithExportAndPrint() throws {
        let file = try fileMenu()
        let shown = file.items.filter { !$0.isHidden }
        let last = try #require(shown.last)
        #expect(last.title == "Print…", "the File menu ends with “\(last.isSeparatorItem ? "a separator" : last.title)”")
        #expect(last.keyEquivalent == "p" && last.keyEquivalentModifierMask == .command)
        let export = try #require(shown.dropLast().last)
        #expect(export.title == "Export…")
        #expect(export.keyEquivalent == "e" && export.keyEquivalentModifierMask == [.command, .option])
        #expect(file.items.filter { $0.title.hasPrefix("Print") }.count == 1)
        #expect(!file.items.contains { $0.title.hasPrefix("Page Setup") })
        let items = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] } ?? []
        #expect(items.filter { $0.keyEquivalent == "p" && $0.keyEquivalentModifierMask == .command }.count == 1)
        #expect(items.filter { $0.keyEquivalent == "e" && $0.keyEquivalentModifierMask == [.command, .option] }.count == 1)
    }
}
