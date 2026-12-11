import SwiftUI
import UncialCore

/// General tab: appearance, theme, custom CSS, Quick Look extension, default app, command line tool, attachments, remote content and the folders trusted with it. Also shown in the Welcome window.
struct GeneralSettingsView: View {
    @Bindable var settings: AppSettings
    var quickLook: QuickLookExtensionManager
    var defaultApp: DefaultAppManager
    var commandLine: CommandLineToolManager
    @State private var isEditingCustomCSS = false

    var body: some View {
        Form {
            Section {
                Picker("Appearance", selection: $settings.appearance) {
                    ForEach(Appearance.allCases) { appearance in
                        Text(appearance.title).tag(appearance)
                    }
                }
                .pickerStyle(.segmented)
                Picker("Theme", selection: $settings.theme) {
                    ForEach(Theme.allCases) { theme in
                        Text(theme.title).tag(theme)
                    }
                }
                LabeledContent {
                    Button("Edit…") { isEditingCustomCSS = true }
                } label: {
                    Text("Custom CSS")
                    Text(Self.customCSSStatus(settings.customCSS))
                }
            } header: {
                Text("Appearance")
            } footer: {
                Text("Custom CSS is added after the theme’s styles in windows, exports and Quick Look. Live Preview does not read it.")
            }

            Section {
                LabeledContent {
                    ActionButton(title: quickLook.state == .enabled ? "Remove" : "Install", isBusy: quickLook.isBusy) {
                        Task {
                            if quickLook.state == .enabled {
                                await quickLook.remove()
                            } else {
                                await quickLook.install()
                            }
                        }
                    }
                } label: {
                    StatusLabel(isOn: quickLook.state == .enabled, text: quickLookStatusText)
                }
                if let message = quickLook.errorMessage {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Quick Look")
            } footer: {
                Text("Previews with Space and thumbnails in Finder, Open panels and Get Info, rendered by the extensions inside this copy of Uncial. Keep the app in /Applications.")
            }

            Section {
                LabeledContent {
                    ActionButton(title: defaultApp.isDefault == true ? "Remove" : "Make Default", isBusy: defaultApp.isBusy) {
                        Task {
                            if defaultApp.isDefault == true {
                                await defaultApp.removeDefault()
                            } else {
                                await defaultApp.makeDefault()
                            }
                        }
                    }
                } label: {
                    StatusLabel(isOn: defaultApp.isDefault == true, text: defaultAppStatusText)
                }
                if let message = defaultApp.errorMessage {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Default app")
            } footer: {
                Text("Applies to .md, .markdown and related files. Changing the default can take a few seconds.")
            }

            Section {
                LabeledContent {
                    commandLineButton
                } label: {
                    StatusLabel(isOn: commandLine.state.isAvailable,
                                text: Self.commandLineStatus(commandLine.state, translocated: commandLine.isTranslocated))
                }
                if let message = commandLine.errorMessage {
                    Text(message).font(.caption).foregroundStyle(.red)
                }
            } header: {
                Text("Command Line")
            } footer: {
                Text("Type `uncial note.md` in Terminal to open a note in Uncial; a note that does not exist yet is created. The command opens this copy of Uncial, so keep the app in /Applications.")
            }

            Section {
                TextField("Attachments folder", text: $settings.attachmentsDirectory, prompt: Text(AttachmentSearch.defaultDirectoryName))
                Toggle("Search the folders above the document", isOn: $settings.searchesParentsForAttachments)
                if settings.searchesParentsForAttachments {
                    Picker("Stop at", selection: $settings.attachmentSearchBoundary) {
                        ForEach(AttachmentSearch.Boundary.allCases, id: \.self) { boundary in
                            Text(boundary.title).tag(boundary)
                        }
                    }
                }
                if !settings.attachmentSearch.directoryName.isEmpty {
                    Picker("New attachments go to", selection: $settings.attachmentDestination) {
                        ForEach(AttachmentImporter.Destination.allCases, id: \.self) { destination in
                            Text(destination.title).tag(destination)
                        }
                    }
                }
            } header: {
                Text("Attachments")
            } footer: {
                Text(Self.attachmentsFooter(for: settings.attachmentSearch, destination: settings.attachmentDestination))
            }

            Section {
                Toggle("Load images and other files from the web", isOn: $settings.loadRemoteContent)
                // With the switch on every document loads them; the folders matter while it is off.
                if !settings.loadRemoteContent {
                    LabeledContent {
                        Button("Add…") { addTrustedFolders() }
                    } label: {
                        Text("Trusted folders")
                        Text(Self.trustedFoldersStatus(settings.trustedFolders.paths.count))
                    }
                    ForEach(settings.trustedFolders.paths, id: \.self) { path in
                        LabeledContent {
                            Button {
                                settings.trustedFolders = settings.trustedFolders.removing(path)
                            } label: {
                                Image(systemName: "minus.circle")
                            }
                            .buttonStyle(.borderless)
                            .help("Stop trusting this folder")
                            .accessibilityLabel("Remove \(Self.displayPath(path))")
                        } label: {
                            Label(Self.displayPath(path), systemImage: "folder")
                                .lineLimit(1)
                                .truncationMode(.middle)
                                .help(path)
                        }
                    }
                }
            } header: {
                Text("Privacy")
            } footer: {
                Text(Self.privacyFooter(loadsRemoteContent: settings.loadRemoteContent))
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $isEditingCustomCSS) {
            CustomCSSEditor(css: $settings.customCSS)
        }
        .task {
            await quickLook.refresh()
            await defaultApp.refresh()
            commandLine.refresh()
        }
    }

    private var quickLookStatusText: String {
        switch quickLook.state {
        case .enabled: String(localized: "Enabled. Finder previews and thumbnails render Markdown.")
        case .disabled: String(localized: "Disabled")
        case .unregistered: String(localized: "Not installed")
        case .unknown: String(localized: "Status unknown")
        }
    }

    private var defaultAppStatusText: String {
        switch defaultApp.isDefault {
        case .some(true): String(localized: "Uncial is the default app for Markdown files")
        case .some(false): String(localized: "Default app: \(defaultApp.currentDefaultName ?? String(localized: "none"))")
        case .none: String(localized: "Checking…")
        }
    }

    @ViewBuilder
    private var commandLineButton: some View {
        switch commandLine.state {
        case .installed:
            ActionButton(title: "Remove", isBusy: commandLine.isBusy) {
                Task { await commandLine.remove() }
            }
        case .notInstalled, .otherCopy:
            ActionButton(title: "Install", isBusy: commandLine.isBusy) {
                Task { await commandLine.install() }
            }
            .disabled(commandLine.isTranslocated)
        case .homebrew, .taken:
            EmptyView()
        }
    }

    /// Asks for folders to trust, on a sheet over the settings window.
    private func addTrustedFolders() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.canCreateDirectories = false
        panel.prompt = String(localized: "Trust")
        panel.message = String(localized: "Documents in the folders you choose load images and other files from the web without asking.")
        let add: (NSApplication.ModalResponse) -> Void = { response in
            guard response == .OK else { return }
            settings.trustedFolders = settings.trustedFolders.adding(panel.urls)
        }
        if let window = NSApp.keyWindow {
            panel.beginSheetModal(for: window, completionHandler: add)
        } else {
            add(panel.runModal())
        }
    }

    /// The Trusted folders row's status: how many there are.
    static func trustedFoldersStatus(_ count: Int) -> String {
        count == 0 ? String(localized: "None") : count == 1 ? String(localized: "1 folder") : String(localized: "\(count) folders")
    }

    /// A folder's path as a row shows it, `~` for the home folder.
    static func displayPath(_ path: String, home: String = NSHomeDirectory()) -> String {
        path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    /// The Privacy footer: what the switch does as it stands.
    static func privacyFooter(loadsRemoteContent: Bool) -> String {
        loadsRemoteContent
            ? String(localized: "Every document loads the images, media and style sheets it names on the web, in the window, in Live Preview and in Quick Look. Their servers learn that the file was opened, and from where.")
            : String(localized: "A document's references to the web (images, media, style sheets) stay unloaded in the window, in Live Preview and in Quick Look, so opening a file tells no server about it. The window says when it held something back and offers to load it for that document; documents in a trusted folder load it without asking. Links still open in your browser when you click them.")
    }

    /// The Custom CSS row's status: how much the user's stylesheet holds.
    static func customCSSStatus(_ css: String) -> String {
        let lines = css.split(whereSeparator: \.isNewline).filter { !$0.allSatisfy(\.isWhitespace) }.count
        return lines == 0 ? String(localized: "None") : lines == 1 ? String(localized: "1 line") : String(localized: "\(lines) lines")
    }

    /// The Command Line row's status for `state`.
    static func commandLineStatus(_ state: CommandLineToolState, translocated: Bool) -> String {
        switch state {
        case .installed(let folder): String(localized: "Installed in \(folder)")
        case .homebrew: String(localized: "Installed by Homebrew")
        case .otherCopy(let app): String(localized: "Opens another copy of Uncial: \(app)")
        case .taken(let path): String(localized: "\(path) belongs to another program")
        case .notInstalled where translocated: String(localized: "Move Uncial to the Applications folder first")
        case .notInstalled: String(localized: "Not installed")
        }
    }

    /// The Attachments footer: where a missing file is looked for and where pasted files go, for the chosen settings.
    static func attachmentsFooter(for search: AttachmentSearch, destination: AttachmentImporter.Destination) -> String {
        let name = search.directoryName.isEmpty ? nil : "“\(search.directoryName)”"
        let limit = search.boundary == .home ? String(localized: "your home folder") : String(localized: "the root of the disk")
        let lookup = switch (name, search.searchesParents) {
        case (let name?, true):
            String(localized: "A missing image or linked file is looked for in the \(name) folder next to the document, then in the folders above it and their \(name) folders, up to \(limit).")
        case (let name?, false):
            String(localized: "A missing image or linked file is looked for in the \(name) folder next to the document.")
        case (nil, true):
            String(localized: "A missing image or linked file is looked for in the folders above the document, up to \(limit).")
        case (nil, false):
            String(localized: "A missing image or linked file is not looked for elsewhere.")
        }
        // `AttachmentImporter` links a file the document reaches where it is and copies only the others.
        let others = switch (name, destination) {
        case (let name?, .nearestAttachmentsFolder) where search.searchesParents:
            String(localized: "other files and pictures go to the first \(name) folder found above the document, or to one created next to it.")
        case (let name?, .attachmentsFolder), (let name?, .nearestAttachmentsFolder):
            String(localized: "other files and pictures go to the \(name) folder next to the document, created as needed.")
        case (nil, _), (_, .documentFolder):
            String(localized: "other files and pictures go next to the document.")
        }
        return String(localized: "\(lookup) Pasted or dropped files the document already reaches, such as those in its folder and other notes, are linked where they are; \(others)")
    }
}

private struct StatusLabel: View {
    let isOn: Bool
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "circle.fill")
                .foregroundStyle(isOn ? .green : .secondary)
                .imageScale(.small)
        }
    }
}

private struct ActionButton: View {
    let title: String
    let isBusy: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if isBusy {
                ProgressView().controlSize(.small).frame(width: 90)
            } else {
                Text(title).frame(width: 90)
            }
        }
        .disabled(isBusy)
    }
}
