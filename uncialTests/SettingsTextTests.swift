import Testing
import UncialCore
@testable import Uncial

/// The footers that describe the chosen settings in one or two sentences.
@MainActor
@Suite struct SettingsTextTests {
    @Test func attachmentsFooterDescribesTheSearch() {
        let everywhere = GeneralSettingsView.attachmentsFooter(for: AttachmentSearch(), destination: .attachmentsFolder)
        #expect(everywhere == "A missing image or linked file is looked for in the “attachments” folder next to the document, then in the folders above it and their “attachments” folders, up to your home folder. Pasted or dropped files the document already reaches, such as those in its folder and other notes, are linked where they are; other files and pictures go to the “attachments” folder next to the document, created as needed.")

        let toRoot = GeneralSettingsView.attachmentsFooter(for: AttachmentSearch(directoryName: "assets", boundary: .root), destination: .nearestAttachmentsFolder)
        #expect(toRoot.hasPrefix("A missing image or linked file is looked for in the “assets” folder next to the document, then in the folders above it and their “assets” folders, up to the root of the disk."))
        #expect(toRoot.hasSuffix("Pasted or dropped files the document already reaches, such as those in its folder and other notes, are linked where they are; other files and pictures go to the first “assets” folder found above the document, or to one created next to it."))

        let nextToTheDocument = GeneralSettingsView.attachmentsFooter(for: AttachmentSearch(searchesParents: false), destination: .nearestAttachmentsFolder)
        #expect(nextToTheDocument == "A missing image or linked file is looked for in the “attachments” folder next to the document. Pasted or dropped files the document already reaches, such as those in its folder and other notes, are linked where they are; other files and pictures go to the “attachments” folder next to the document, created as needed.")

        let foldersOnly = GeneralSettingsView.attachmentsFooter(for: AttachmentSearch(directoryName: " ", searchesParents: true), destination: .attachmentsFolder)
        #expect(foldersOnly == "A missing image or linked file is looked for in the folders above the document, up to your home folder. Pasted or dropped files the document already reaches, such as those in its folder and other notes, are linked where they are; other files and pictures go next to the document.")

        let nowhere = GeneralSettingsView.attachmentsFooter(for: .direct, destination: .documentFolder)
        #expect(nowhere == "A missing image or linked file is not looked for elsewhere. Pasted or dropped files the document already reaches, such as those in its folder and other notes, are linked where they are; other files and pictures go next to the document.")

        let documentFolder = GeneralSettingsView.attachmentsFooter(for: AttachmentSearch(), destination: .documentFolder)
        #expect(documentFolder.hasSuffix("Pasted or dropped files the document already reaches, such as those in its folder and other notes, are linked where they are; other files and pictures go next to the document."))
    }

    @Test func savingFooterDescribesTheChosenPolicy() {
        let manual = EditorSettingsView.savingFooter(autosave: false, policy: .ask)
        #expect(manual == "Edits are written when you save with \(AppShortcut.save.display). Closing a window, quitting or reloading with unsaved edits asks first. If another program changes the file while you have unsaved edits, Uncial asks whether to keep them or reload.")

        let automatic = EditorSettingsView.savingFooter(autosave: true, policy: .keepLocal)
        #expect(automatic == "Edits are written to the file half a second after you stop typing. If another program changes the file while you have unsaved edits, your edits replace its new contents at the next save.")

        let reload = EditorSettingsView.savingFooter(autosave: true, policy: .reload)
        #expect(reload.hasSuffix("If another program changes the file while you have unsaved edits, the file's new contents replace them."))
    }

    /// The Privacy footer says what the switch does as it stands, and the trusted folders row how many
    /// there are, each by a path with `~` for the home folder.
    @Test func privacyTextsDescribeTheChoice() {
        let off = GeneralSettingsView.privacyFooter(loadsRemoteContent: false)
        #expect(off.hasPrefix("A document's references to the web (images, media, style sheets) stay unloaded in the window, in Live Preview and in Quick Look"))
        #expect(off.contains("offers to load it for that document") && off.contains("documents in a trusted folder load it without asking"))
        let on = GeneralSettingsView.privacyFooter(loadsRemoteContent: true)
        #expect(on.hasPrefix("Every document loads the images, media and style sheets it names on the web"))
        #expect(GeneralSettingsView.trustedFoldersStatus(0) == "None")
        #expect(GeneralSettingsView.trustedFoldersStatus(1) == "1 folder")
        #expect(GeneralSettingsView.trustedFoldersStatus(3) == "3 folders")
        #expect(GeneralSettingsView.displayPath("/Users/me/Notes", home: "/Users/me") == "~/Notes")
        #expect(GeneralSettingsView.displayPath("/Users/me", home: "/Users/me") == "~")
        #expect(GeneralSettingsView.displayPath("/Users/meadow/Notes", home: "/Users/me") == "/Users/meadow/Notes")
    }

    /// The window's bar says how much was held back.
    @Test func remoteContentBarCountsWhatWasHeldBack() {
        #expect(RemoteContentBar.detail(1) == "1 reference to the web was not loaded.")
        #expect(RemoteContentBar.detail(12) == "12 references to the web were not loaded.")
    }

    /// The Custom CSS row says whether there is a stylesheet and how long it is; blank lines are none.
    @Test func customCSSStatusCountsTheLinesWithRules() {
        #expect(GeneralSettingsView.customCSSStatus("") == "None")
        #expect(GeneralSettingsView.customCSSStatus(" \n\n\t") == "None")
        #expect(GeneralSettingsView.customCSSStatus("h1 { color: red; }\n") == "1 line")
        #expect(GeneralSettingsView.customCSSStatus("h1 {\n  color: red;\n}\n\np { margin: 0; }") == "4 lines")
    }

    @Test func commandLineStatusSaysWhereTheCommandIs() {
        #expect(GeneralSettingsView.commandLineStatus(.installed(folder: "/usr/local/bin"), translocated: false) == "Installed in /usr/local/bin")
        #expect(GeneralSettingsView.commandLineStatus(.homebrew, translocated: false) == "Installed by Homebrew")
        #expect(GeneralSettingsView.commandLineStatus(.otherCopy(app: "/tmp/Uncial.app"), translocated: false) == "Opens another copy of Uncial: /tmp/Uncial.app")
        #expect(GeneralSettingsView.commandLineStatus(.taken(path: "/usr/local/bin/uncial"), translocated: false) == "/usr/local/bin/uncial belongs to another program")
        #expect(GeneralSettingsView.commandLineStatus(.notInstalled, translocated: false) == "Not installed")
        #expect(GeneralSettingsView.commandLineStatus(.notInstalled, translocated: true) == "Move Uncial to the Applications folder first")
    }
}
