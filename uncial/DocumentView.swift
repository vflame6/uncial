import SwiftUI
import UncialCore

struct DocumentView: View {
    @State private var model: DocumentViewModel
    @State private var mode: EditorMode
    @State private var sync = ScrollSyncController()
    @State private var editorHandle = EditorHandle()
    @State private var editorNotice = EditorNotice()
    @State private var windowHandle = DocumentWindowHandle()
    @State private var previewFind = PreviewFindController()
    @State private var exporter = DocumentExporter()
    /// Where the link under the pointer leads, in the preview or in Live Preview.
    @State private var hover = LinkHover()
    /// The token of the last `uncial` request applied (`DocumentViewModel.presentation`), and the line
    /// it asks for until the panes of its mode are there.
    @State private var appliedPresentation = 0
    @State private var lineToReveal: Int?
    private let settings: AppSettings
    /// Where the document is now: SwiftUI builds the view again with the new URL when the file is
    /// renamed or moved while open, and the model (kept by `@State`) follows.
    private let fileURL: URL?

    init(document: MarkdownDocument, fileURL: URL?, settings: AppSettings = .shared) {
        self.fileURL = fileURL
        // Started when the view appears: SwiftUI builds this view again after every save and change on
        // disk and keeps only the first model (PERF-12).
        let model = DocumentViewModel(fileURL: fileURL, initialText: document.text, encoding: document.encoding,
                                      isLossy: document.isLossy, theme: settings.theme, starts: false)
        model.autosaves = settings.autosave
        model.externalChangePolicy = settings.externalChangePolicy
        model.remoteContent = settings.loadsRemoteContent(for: fileURL)
        model.attachmentSearch = settings.attachmentSearch
        _model = State(initialValue: model)
        let preferred = settings.defaultEditorMode
        // An empty read-only window is useless: new documents open with the editor visible.
        _mode = State(initialValue: document.text.isEmpty && preferred == .readOnly ? .split : preferred)
        self.settings = settings
    }

    /// Whether this window's document loads from the web: one answer (`RemoteContentPolicy`) for the
    /// renderer, the page and the editor's pictures alike. The setting lets every document, or the file
    /// lies in a trusted folder, or the reader asked for it in this window.
    private var remoteContent: Bool {
        RemoteContentPolicy.allows(file: model.fileURL, setting: settings.loadRemoteContent,
                                   override: model.loadsRemoteContentForThisDocument, trusted: settings.trustedFolders)
    }

    /// The outline, beside the panes in every mode (View ▸ Show Outline), and the panes. Where the link
    /// under the pointer leads stands in the corner while the status bar, which says it otherwise, is hidden.
    private var panes: some View {
        HStack(spacing: 0) {
            if settings.showOutline {
                OutlineView(headings: model.headings, sync: sync) { reveal($0) }
                Divider()
            }
            SplitPanes(showsLeading: mode.showsEditor, showsTrailing: mode.showsPreview, ratio: settings.splitRatio, keepsLeading: true) {
                editor
            } trailing: {
                preview
            }
        }
        .overlay(alignment: .bottomLeading) {
            if !settings.showStatusBar {
                LinkTargetBubble(hover: hover)
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // A closed window's panes go, and with them the web view's WebContent process (STAB-5).
            if model.isOpen {
                // The page was kept off the web: the window says so, and offers to load it for this document.
                if model.blockedRemoteReferences > 0 {
                    RemoteContentBar(count: model.blockedRemoteReferences) { model.loadRemoteContentForThisDocument() }
                }
                panes
            }
            // A failed save or reload, whatever panes are showing (Read Only has no editor to show it under).
            if let problem = model.problem {
                Text(problem)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.bar)
            }
            if settings.showStatusBar {
                StatusBarView(mode: mode, statistics: model.statistics, hover: hover, notice: mode.showsEditor ? editorNotice : nil)
            }
        }
        .frame(minWidth: (mode == .split ? 600 : 480) + (settings.showOutline ? OutlineView.width + 1 : 0), minHeight: 320)
        .background(DocumentWindowBridge(model: model, isEdited: model.needsSavePrompt, handle: windowHandle).frame(width: 0, height: 0))
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    settings.showOutline.toggle()
                } label: {
                    Label("Outline", systemImage: "sidebar.left")
                }
                .help("\(settings.showOutline ? "Hide" : "Show") Outline \(AppShortcut.outline.display)")
            }
            ToolbarItem(placement: .primaryAction) {
                Picker("Editor Mode", selection: $mode) {
                    ForEach(EditorMode.allCases) { mode in
                        Label(mode.title, systemImage: mode.systemImage).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelStyle(.iconOnly)
                .help("Editor mode: \(EditorMode.allCases.map { "\($0.title) \($0.shortcut.display)" }.joined(separator: ", "))")
            }
        }
        // Unsaved edits nothing will write on its own: "Edited" under the file name, muted, next to
        // the dot in the close button that `DocumentWindowGuard` sets.
        .navigationSubtitle(model.needsSavePrompt ? "Edited" : "")
        .focusedSceneValue(\.reloadDocument, ReloadAction { reload() })
        .focusedSceneValue(\.saveDocument, SaveAction { save() })
        .focusedSceneValue(\.exportDocument, ExportAction(isRunning: exporter.isRunning) {
            exporter.run(ExportSnapshot(model: model, customCSS: settings.customCSS), settings: settings, window: windowHandle.guardian?.window)
        })
        .focusedSceneValue(\.printDocument, PrintAction(isRunning: exporter.isRunning) {
            exporter.print(ExportSnapshot(model: model, customCSS: settings.customCSS), window: windowHandle.guardian?.window)
        })
        .focusedSceneValue(\.editorMode, $mode)
        .focusedSceneValue(\.findInDocument, FindAction(supportsReplace: mode.showsEditor) { action in
            if mode.showsEditor {
                editorHandle.performFind(action)
            } else {
                previewFind.perform(action)
            }
        })
        .focusedSceneValue(\.formatDocument, formatAction)
        .onChange(of: mode) { old, new in
            if old.showsEditor, !new.showsEditor {
                model.saveIfAutomatic()
            }
            previewFind.hide()
            // The pane the pointer was over may be gone, and nothing reports leaving it.
            hover.target = nil
            sync.panesDidChange(editor: (old.showsEditor, new.showsEditor), preview: (old.showsPreview, new.showsPreview), editorLine: editorHandle.topLine)
            updateSync()
            revealRequestedLine()
        }
        .onChange(of: model.presentation, initial: true) { _, request in present(request) }
        .onChange(of: settings.syncScrolling) { updateSync() }
        .onChange(of: settings.theme) { model.theme = settings.theme }
        .onChange(of: settings.autosave) { model.autosaves = settings.autosave }
        .onChange(of: settings.externalChangePolicy) { model.externalChangePolicy = settings.externalChangePolicy }
        .onChange(of: remoteContent, initial: true) { model.remoteContent = remoteContent }
        .onChange(of: settings.attachmentSearch) { model.attachmentSearch = settings.attachmentSearch }
        .onChange(of: fileURL) { model.relocate(to: fileURL) }
        .onAppear {
            model.start()
            updateSync()
        }
        .onDisappear { model.saveIfAutomatic() }
    }

    /// File ▸ Save, through the window's guard: an untitled document's first save asks where, on a sheet.
    private func save() {
        if let guardian = windowHandle.guardian {
            guardian.save()
        } else {
            model.saveNow()
        }
    }

    /// View ▸ Reload, through the window's guard so unsaved edits get a confirmation sheet.
    private func reload() {
        if let guardian = windowHandle.guardian {
            Task { await guardian.reload() }
        } else {
            model.reload()
        }
    }

    private func updateSync() {
        sync.isEnabled = mode == .split && settings.syncScrolling
    }

    /// An outline click: the panes go to the heading, and the caret stays where it is. A pane that is
    /// not showing keeps no target: it would find it when a mode brings it back, long after.
    private func reveal(_ heading: MarkdownOutline.Heading) {
        sync.reveal(line: Double(heading.line))
        sync.keepTargets(editor: mode.showsEditor, preview: mode.showsPreview)
    }

    /// Format ▸ … needs an editor: without one (Read Only) there is no action and the menu's items are
    /// disabled. A property of its own: one more expression in `body`'s chain of modifiers and the
    /// compiler gives up type-checking it.
    private var formatAction: FormatAction? {
        mode.showsEditor ? FormatAction { editorHandle.perform($0) } : nil
    }

    /// What the `uncial` command asked of this window, once per request: `--mode`, or for `--wait` a
    /// mode to edit in when the window's has no editor, then `--line`. A change of mode comes first:
    /// leaving Split View forgets the preview's target, so the line is shown after the mode has changed.
    private func present(_ request: DocumentViewModel.Presentation?) {
        guard let request, request.token != appliedPresentation else { return }
        appliedPresentation = request.token
        lineToReveal = request.line
        let wanted = request.mode ?? (request.isEditing && !mode.showsEditor ? .rawEditor : mode)
        if wanted != mode {
            mode = wanted
        } else {
            revealRequestedLine()
        }
    }

    /// Both panes go to the requested line, and the caret to its start when an editor shows.
    private func revealRequestedLine() {
        guard let line = lineToReveal else { return }
        lineToReveal = nil
        sync.reveal(line: Double(line))
        sync.keepTargets(editor: mode.showsEditor, preview: mode.showsPreview)
        if mode.showsEditor {
            editorHandle.placeCaret(atLine: line)
        }
    }

    /// The look of the editor: the mode's while it shows, and the one it had while it is kept out of
    /// sight (Read Only), where a new look would be a pass over the text for nobody.
    private var editorPresentation: EditorPresentation {
        if mode.showsEditor { editorHandle.presentation = mode.presentation }
        return editorHandle.presentation
    }

    private var editor: some View {
        MarkdownTextView(
            text: model.text,
            theme: settings.theme,
            fontSize: CGFloat(settings.effectiveTextSize),
            showsLineNumbers: settings.showLineNumbers,
            autoPairing: settings.autoPairing,
            continueLists: settings.continueLists,
            presentation: editorPresentation,
            readableWidth: settings.readableLineWidth,
            widensTables: settings.wideTables,
            baseURL: model.fileURL?.deletingLastPathComponent(),
            loadsRemoteImages: remoteContent,
            attachmentSearch: settings.attachmentSearch,
            attachmentDestination: settings.attachmentDestination,
            scrollTarget: sync.editorTarget,
            handle: editorHandle,
            onChange: { model.updateText($0) },
            onScroll: { sync.editorDidScroll(toLine: $0) },
            onHoverLink: { hover.target = $0 },
            onTreatment: { if editorNotice.treatment != $0 { editorNotice.treatment = $0 } }
        )
    }

    private var preview: some View {
        VStack(spacing: 0) {
            if previewFind.isVisible, !mode.showsEditor {
                PreviewFindBar(controller: previewFind)
            }
            previewContent
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        if let error = model.loadError, model.body.isEmpty {
            ContentUnavailableView("Can't Read Document", systemImage: "doc.text.magnifyingglass", description: Text(error))
        } else {
            WebView(
                body: model.body,
                title: model.title,
                theme: settings.theme,
                textScale: settings.textScale,
                lineNumbers: settings.showLineNumbers,
                wideTables: settings.wideTables,
                baseURL: model.fileURL?.deletingLastPathComponent(),
                remoteContent: remoteContent,
                customCSS: settings.customCSS,
                attachments: settings.attachmentSearch,
                handle: previewFind.handle,
                scrollTarget: sync.previewTarget,
                onScroll: { sync.previewDidReport(line: $0) },
                onHoverLink: { hover.target = $0 }
            )
        }
    }
}
