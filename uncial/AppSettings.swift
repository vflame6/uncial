import AppKit
import Observation
import UncialCore

@Observable
final class AppSettings {
    static let shared = AppSettings(defaults: .standard, applyAppearance: true)

    enum Key {
        static let appearance = "appearance"
        static let theme = "theme"
        static let defaultEditorMode = "defaultEditorMode"
        static let syncScrolling = "syncScrolling"
        static let showLineNumbers = "showLineNumbers"
        static let autoPairing = "autoPairing"
        static let continueLists = "continueLists"
        static let showStatusBar = "showStatusBar"
        static let showOutline = "showOutline"
        static let readableLineWidth = "readableLineWidth"
        static let wideTables = "wideTables"
        static let autosave = "autosave"
        static let externalChangePolicy = "externalChangePolicy"
        static let loadRemoteContent = "loadRemoteContent"
        static let trustedFolders = "trustedFolders"
        static let attachmentsDirectory = "attachmentsDirectory"
        static let searchesParentsForAttachments = "searchesParentsForAttachments"
        static let attachmentSearchBoundary = "attachmentSearchBoundary"
        static let attachmentDestination = "attachmentDestination"
        static let exportFormat = "exportFormat"
        static let customCSS = "customCSS"
        static let splitRatio = "splitRatio"
        static let textSize = "textSize"
        static let hasCompletedFirstRun = "hasCompletedFirstRun"
    }

    private let defaults: UserDefaults
    private let appliesAppearance: Bool

    var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: Key.appearance)
            applyAppearance()
            publishShared()
        }
    }

    var theme: Theme {
        didSet {
            defaults.set(theme.rawValue, forKey: Key.theme)
            publishShared()
        }
    }

    var defaultEditorMode: EditorMode {
        didSet { defaults.set(defaultEditorMode.rawValue, forKey: Key.defaultEditorMode) }
    }

    var syncScrolling: Bool {
        didSet { defaults.set(syncScrolling, forKey: Key.syncScrolling) }
    }

    var showLineNumbers: Bool {
        didSet { defaults.set(showLineNumbers, forKey: Key.showLineNumbers) }
    }

    var autoPairing: Bool {
        didSet { defaults.set(autoPairing, forKey: Key.autoPairing) }
    }

    var continueLists: Bool {
        didSet { defaults.set(continueLists, forKey: Key.continueLists) }
    }

    var showStatusBar: Bool {
        didSet { defaults.set(showStatusBar, forKey: Key.showStatusBar) }
    }

    /// Show the document's headings in a column at the window's leading edge (View ▸ Show Outline),
    /// in every window.
    var showOutline: Bool {
        didSet { defaults.set(showOutline, forKey: Key.showOutline) }
    }

    var readableLineWidth: Bool {
        didSet { defaults.set(readableLineWidth, forKey: Key.readableLineWidth) }
    }

    /// Let a table too wide for the text's column take the window's width, in the rendered page of a
    /// window and in Live Preview (Settings ▸ Editor ▸ *Let wide tables use the window’s width*). Off,
    /// the default, such a table scrolls sideways within the column. Quick Look and exports are not
    /// told: their tables keep to the column.
    var wideTables: Bool {
        didSet { defaults.set(wideTables, forKey: Key.wideTables) }
    }

    /// Write edits to the file on their own shortly after typing pauses. Off (the default), the file
    /// changes only on File ▸ Save, and closing or quitting with unsaved edits asks first.
    var autosave: Bool {
        didSet { defaults.set(autosave, forKey: Key.autosave) }
    }

    /// What happens when the file changes on disk while a window holds unsaved edits.
    var externalChangePolicy: ExternalChangePolicy {
        didSet { defaults.set(externalChangePolicy.rawValue, forKey: Key.externalChangePolicy) }
    }

    /// Let every document load images and other files from the web. Off (the default since 2026-12-11:
    /// a file from anywhere must be safe to open, and a remote image tells its server who opened it),
    /// nothing is fetched on a document's behalf, in the window, in Live Preview or in Quick Look,
    /// unless the reader says so for that window or the file lies in a trusted folder
    /// (`RemoteContentPolicy`); links still open on a click. Shared with the Quick Look extension.
    var loadRemoteContent: Bool {
        didSet {
            defaults.set(loadRemoteContent, forKey: Key.loadRemoteContent)
            publishShared()
        }
    }

    /// The folders whose documents load from the web without asking, whatever `loadRemoteContent`
    /// says (Settings ▸ General ▸ Privacy). Shared with the Quick Look extension, which has no button
    /// to offer.
    var trustedFolders: TrustedFolders {
        didSet {
            defaults.set(trustedFolders.paths, forKey: Key.trustedFolders)
            publishShared()
        }
    }

    /// Whether the document at `file` loads from the web by the settings alone; a window adds its
    /// reader's own word (`DocumentViewModel.loadsRemoteContentForThisDocument`).
    func loadsRemoteContent(for file: URL?) -> Bool {
        RemoteContentPolicy.allows(file: file, setting: loadRemoteContent, trusted: trustedFolders)
    }

    /// The folder a relative image or linked file is looked for in when it is not where the document
    /// says: next to the document and, with `searchesParentsForAttachments`, next to every folder
    /// above it up to `attachmentSearchBoundary`. Blank: the folders themselves only.
    var attachmentsDirectory: String {
        didSet { defaults.set(attachmentsDirectory, forKey: Key.attachmentsDirectory) }
    }

    var searchesParentsForAttachments: Bool {
        didSet { defaults.set(searchesParentsForAttachments, forKey: Key.searchesParentsForAttachments) }
    }

    var attachmentSearchBoundary: AttachmentSearch.Boundary {
        didSet { defaults.set(attachmentSearchBoundary.rawValue, forKey: Key.attachmentSearchBoundary) }
    }

    /// The three attachment settings as the value the renderer, the editor and the link opener take.
    var attachmentSearch: AttachmentSearch {
        AttachmentSearch(directoryName: attachmentsDirectory, searchesParents: searchesParentsForAttachments, boundary: attachmentSearchBoundary)
    }

    /// Where a file pasted or dropped into the editor is put (`AttachmentImporter.Destination`).
    var attachmentDestination: AttachmentImporter.Destination {
        didSet { defaults.set(attachmentDestination.rawValue, forKey: Key.attachmentDestination) }
    }

    /// The user's own stylesheet, added after the theme's rules in windows, exports and Quick Look
    /// (shared with the extension); empty for none. Live Preview does not read it.
    var customCSS: String {
        didSet {
            defaults.set(customCSS, forKey: Key.customCSS)
            publishShared()
        }
    }

    /// The format File ▸ Export… offers first: the one chosen last.
    var exportFormat: ExportFormat {
        didSet { defaults.set(exportFormat.rawValue, forKey: Key.exportFormat) }
    }

    /// Share of a Split View window's width for the source pane, within `SplitLayout.ratioRange`.
    var splitRatio: Double {
        didSet { defaults.set(splitRatio, forKey: Key.splitRatio) }
    }

    /// Custom body size in points, nil for the system size. Editor and rendered page scale from it.
    var textSize: Int? {
        didSet {
            if let textSize {
                defaults.set(textSize, forKey: Key.textSize)
            } else {
                defaults.removeObject(forKey: Key.textSize)
            }
        }
    }

    static let systemTextSize = 13
    static let textSizeRange = 9...36

    var effectiveTextSize: Int { textSize ?? Self.systemTextSize }
    /// 1 at the system size; the rendered page zooms by this.
    var textScale: Double { Double(effectiveTextSize) / Double(Self.systemTextSize) }

    func zoomIn() {
        textSize = min(effectiveTextSize + 1, Self.textSizeRange.upperBound)
    }

    func zoomOut() {
        textSize = max(effectiveTextSize - 1, Self.textSizeRange.lowerBound)
    }

    func resetTextSize() {
        textSize = nil
    }

    private(set) var hasCompletedFirstRun: Bool

    init(defaults: UserDefaults, applyAppearance: Bool) {
        self.defaults = defaults
        appliesAppearance = applyAppearance
        // Before 2026-09-06 the System/Light/Dark choice was stored under "theme".
        if defaults.string(forKey: Key.appearance) == nil,
           let legacy = Appearance(rawValue: defaults.string(forKey: Key.theme) ?? "") {
            defaults.set(legacy.rawValue, forKey: Key.appearance)
            defaults.removeObject(forKey: Key.theme)
        }
        appearance = Appearance(rawValue: defaults.string(forKey: Key.appearance) ?? "") ?? .system
        theme = Theme(rawValue: defaults.string(forKey: Key.theme) ?? "") ?? .default
        // Before 2026-09-15 "livePreview" was the split mode; Live Preview now means the inline editor.
        if defaults.string(forKey: Key.defaultEditorMode) == EditorMode.legacySplitRawValue {
            defaults.set(EditorMode.split.rawValue, forKey: Key.defaultEditorMode)
        }
        defaultEditorMode = EditorMode(rawValue: defaults.string(forKey: Key.defaultEditorMode) ?? "") ?? .split
        syncScrolling = defaults.object(forKey: Key.syncScrolling) == nil ? true : defaults.bool(forKey: Key.syncScrolling)
        showLineNumbers = defaults.bool(forKey: Key.showLineNumbers)
        autoPairing = defaults.object(forKey: Key.autoPairing) == nil ? true : defaults.bool(forKey: Key.autoPairing)
        continueLists = defaults.object(forKey: Key.continueLists) == nil ? true : defaults.bool(forKey: Key.continueLists)
        showStatusBar = defaults.bool(forKey: Key.showStatusBar)
        showOutline = defaults.bool(forKey: Key.showOutline)
        readableLineWidth = defaults.object(forKey: Key.readableLineWidth) == nil ? true : defaults.bool(forKey: Key.readableLineWidth)
        wideTables = defaults.bool(forKey: Key.wideTables)
        autosave = defaults.bool(forKey: Key.autosave)
        externalChangePolicy = ExternalChangePolicy(rawValue: defaults.string(forKey: Key.externalChangePolicy) ?? "") ?? .ask
        // Off unless the reader turned it on. From 2026-09-26 to 2026-12-11 it was on by default, so
        // whoever never touched the switch moves to off with the version that changed it.
        loadRemoteContent = defaults.bool(forKey: Key.loadRemoteContent)
        trustedFolders = TrustedFolders(paths: defaults.stringArray(forKey: Key.trustedFolders) ?? [])
        attachmentsDirectory = defaults.string(forKey: Key.attachmentsDirectory) ?? AttachmentSearch.defaultDirectoryName
        searchesParentsForAttachments = defaults.object(forKey: Key.searchesParentsForAttachments) == nil ? true : defaults.bool(forKey: Key.searchesParentsForAttachments)
        attachmentSearchBoundary = AttachmentSearch.Boundary(rawValue: defaults.string(forKey: Key.attachmentSearchBoundary) ?? "") ?? .home
        attachmentDestination = AttachmentImporter.Destination(rawValue: defaults.string(forKey: Key.attachmentDestination) ?? "") ?? .attachmentsFolder
        exportFormat = ExportFormat(rawValue: defaults.string(forKey: Key.exportFormat) ?? "") ?? .pdf
        customCSS = defaults.string(forKey: Key.customCSS) ?? ""
        splitRatio = SplitLayout.clamp(defaults.object(forKey: Key.splitRatio) as? Double ?? SplitLayout.defaultRatio)
        let storedSize = defaults.integer(forKey: Key.textSize)
        textSize = storedSize == 0 ? nil : min(max(storedSize, Self.textSizeRange.lowerBound), Self.textSizeRange.upperBound)
        hasCompletedFirstRun = defaults.bool(forKey: Key.hasCompletedFirstRun)
    }

    func markFirstRunCompleted() {
        hasCompletedFirstRun = true
        defaults.set(true, forKey: Key.hasCompletedFirstRun)
    }

    /// Hands the theme, the remote-content choice, the trusted folders, the appearance and the custom
    /// stylesheet to the Quick Look extension through the App Group container. Best effort; only the real
    /// app instance does it (tests pass `applyAppearance: false`).
    func publishShared() {
        guard appliesAppearance, let directory = SharedSettings.containerURL() else { return }
        try? SharedSettings.write(theme: theme, remoteContent: loadRemoteContent, appearance: appearance.pageAppearance, customCSS: customCSS,
                                  trustedFolders: trustedFolders, to: directory)
    }

    /// Re-themes every window. WKWebView follows its effective appearance, so rendered
    /// documents switch `prefers-color-scheme` without reloading.
    func applyAppearance() {
        guard appliesAppearance else { return }
        NSApp.appearance = appearance.appearance
    }
}

extension AttachmentSearch.Boundary {
    var title: String {
        switch self {
        case .home: String(localized: "Home folder")
        case .root: String(localized: "System root")
        }
    }
}

extension AttachmentImporter.Destination {
    var title: String {
        switch self {
        case .attachmentsFolder: String(localized: "Attachments folder next to the document")
        case .nearestAttachmentsFolder: String(localized: "First attachments folder found above")
        case .documentFolder: String(localized: "The document's folder")
        }
    }
}
