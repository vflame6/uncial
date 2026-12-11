import AppKit
import Testing
import WebKit
@testable import Uncial

/// Opens real document windows in the test host, so the suite runs one test at a time and closes
/// what it opened.
@MainActor
@Suite(.serialized) struct DocumentWindowGuardTests {
    private let directory = TemporaryDirectory()

    /// A `doc.md` holding `contents`, in a folder of its own.
    private func temporaryFile(_ contents: String) throws -> URL {
        try directory.file(UUID().uuidString + "/doc.md", contents)
    }

    private func contents(of file: URL) throws -> String {
        String(decoding: try Data(contentsOf: file), as: UTF8.self)
    }

    /// Opens `file` through the document controller and waits for the guard to attach.
    private func open(_ file: URL) async throws -> (NSWindow, DocumentWindowGuard) {
        RecentDocuments.suppress()
        let (document, _) = try await NSDocumentController.shared.openDocument(withContentsOf: file, display: true)
        for _ in 0..<60 {
            if let window = document.windowControllers.first?.window,
               let guardian = DocumentWindowGuard.installed(on: window), guardian.model != nil {
                return (window, guardian)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("The window never got its guard")
        throw CancellationError()
    }

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(400))
    }

    /// A dismissed sheet stays attached while it animates out; a new one would queue behind it.
    private func waitForSheetToGo(on window: NSWindow) async throws {
        for _ in 0..<40 where window.attachedSheet != nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(window.attachedSheet == nil)
    }

    private func button(titled title: String, in view: NSView?) -> NSButton? {
        guard let view else { return nil }
        if let button = view as? NSButton, button.title == title { return button }
        for subview in view.subviews {
            if let found = button(titled: title, in: subview) { return found }
        }
        return nil
    }

    private func click(_ title: String, onSheetOf window: NSWindow) throws {
        let found = button(titled: title, in: window.attachedSheet?.contentView)
        #expect(found != nil, "no \(title) button on the sheet")
        found?.performClick(nil)
    }

    /// File ▸ New: the untitled document it opens, once its window has its guard.
    private func openUntitled() async throws -> (window: NSWindow, guardian: DocumentWindowGuard, scratch: URL) {
        RecentDocuments.suppress()
        let before = Set(NSDocumentController.shared.documents.map(ObjectIdentifier.init))
        NewDocumentCommand.run()
        for _ in 0..<60 {
            if let document = NSDocumentController.shared.documents.first(where: { !before.contains(ObjectIdentifier($0)) }),
               let scratch = document.fileURL, let window = document.windowControllers.first?.window,
               let guardian = DocumentWindowGuard.installed(on: window), guardian.model != nil {
                return (window, guardian, scratch)
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        Issue.record("File ▸ New opened no window")
        throw CancellationError()
    }

    /// Answers the question where an untitled document is saved, in the save panel's place, for the
    /// length of `body`; `asked` counts the questions.
    private func answeringWhere<T>(with answer: @escaping @MainActor (Int) -> URL?, _ body: (_ asked: () -> Int) async throws -> T) async rethrows -> T {
        let kept = DocumentWindowGuard.chooseLocation
        defer { DocumentWindowGuard.chooseLocation = kept }
        let count = QuestionCount()
        DocumentWindowGuard.chooseLocation = { _ in
            count.value += 1
            return answer(count.value)
        }
        return try await body { count.value }
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// File ▸ New opens an empty window called Untitled with the editor in it, at once and without
    /// asking for a place. While it is empty there is nothing to lose: it closes without a question,
    /// and its scratch file goes with it, out of Open Recent and the window places too.
    @Test func newOpensAnUntitledWindowThatClosesQuietlyWhileEmpty() async throws {
        let recent = NSDocumentController.shared.recentDocumentURLs
        let (window, guardian, scratch) = try await openUntitled()
        let model = try #require(guardian.model)
        await eventually { window.title == "Untitled" }
        #expect(window.title == "Untitled" && window.representedURL == nil && !window.isRestorable)
        #expect(model.isUntitled && model.text.isEmpty && UntitledDocuments.shared.holds(scratch) && exists(scratch))
        #expect(!model.needsSavePrompt && !window.isDocumentEdited)
        func textViews(in view: NSView?) -> Int {
            guard let view else { return 0 }
            return (view is NSTextView ? 1 : 0) + view.subviews.map(textViews).reduce(0, +)
        }
        await eventually { textViews(in: window.contentView) > 0 }
        #expect(textViews(in: window.contentView) > 0, "a new document opens with no editor")
        #expect(RecentDocumentsMenu.listed([scratch]).isEmpty)
        window.performClose(nil)
        try await settle()
        #expect(!window.isVisible && window.attachedSheet == nil)
        #expect(!exists(scratch.deletingLastPathComponent()))
        #expect(NSDocumentController.shared.recentDocumentURLs == recent)
        #expect(DocumentWindowGuard.frames.ownFrame(for: scratch) == nil)
    }

    /// An untitled document with text asks before its window closes, with automatic saving too: nothing
    /// has written it anywhere. Save asks where; Cancel there keeps the window, the text and the
    /// untitled document as they were. Save again, with a place chosen, writes the text there, closes
    /// the window and drops the scratch file.
    @Test(arguments: [false, true])
    func anEditedUntitledWindowAsksAndSavesWhereChosen(autosaves: Bool) async throws {
        let (window, guardian, scratch) = try await openUntitled()
        let model = try #require(guardian.model)
        model.autosaves = autosaves
        model.updateText("typed")
        try await settle()
        #expect(window.isDocumentEdited && window.subtitle == "Edited")
        #expect(DocumentWindowGuard.needingReview.contains { $0 === guardian })
        let place = directory.url(UUID().uuidString + "/typed.md")
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await answeringWhere(with: { $0 == 1 ? nil : place }) { asked in
            window.performClose(nil)
            try await settle()
            #expect(window.attachedSheet != nil)
            try click("Save", onSheetOf: window)
            await eventually { asked() == 1 }
            try await settle()
            #expect(asked() == 1)
            #expect(window.isVisible && model.isUntitled && model.text == "typed" && model.needsSavePrompt)
            #expect(exists(scratch) && !exists(place))
            try await waitForSheetToGo(on: window)

            window.performClose(nil)
            try await settle()
            try click("Save", onSheetOf: window)
            await eventually { !window.isVisible }
            #expect(asked() == 2)
            #expect(!window.isVisible)
            #expect(try contents(of: place) == "typed")
            #expect(!exists(scratch.deletingLastPathComponent()))
        }
    }

    /// Don't Save gives an untitled document up: the window closes, the scratch file goes, and nothing
    /// was written anywhere. The quit review asks about it like the window's close button does.
    @Test func dontSaveGivesAnUntitledDocumentUp() async throws {
        let (window, guardian, scratch) = try await openUntitled()
        try #require(guardian.model).updateText("given up")
        try await settle()
        try await answeringWhere(with: { _ in nil }) { asked in
            let review = Task { await DocumentWindowGuard.review(DocumentWindowGuard.needingReview) }
            try await settle()
            #expect(window.attachedSheet != nil)
            try click("Cancel", onSheetOf: window)
            #expect(await review.value == false)
            try await waitForSheetToGo(on: window)
            #expect(window.isVisible && exists(scratch))

            window.performClose(nil)
            try await settle()
            try click("Don't Save", onSheetOf: window)
            await eventually { !window.isVisible }
            #expect(!window.isVisible && asked() == 0)
            #expect(!exists(scratch.deletingLastPathComponent()))
        }
    }

    /// File ▸ Save in an untitled window asks where, and from then on the window is that file's: its
    /// title, its document, no question when it is saved again or closed. The file lands in Open Recent.
    @Test func afterItsFirstSaveTheWindowIsTheFiles() async throws {
        let (window, guardian, scratch) = try await openUntitled()
        let model = try #require(guardian.model)
        model.updateText("# First")
        let place = directory.url(UUID().uuidString + "/first.md")
        try FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
        try await answeringWhere(with: { _ in place }) { asked in
            guardian.save()
            await eventually { !model.isUntitled }
            #expect(asked() == 1)
            #expect(try contents(of: place) == "# First")
            #expect(!exists(scratch.deletingLastPathComponent()))
            let document = try #require(window.windowController?.document as? NSDocument)
            #expect(document.fileURL?.standardizedFileURL == place.standardizedFileURL)
            await eventually { window.title.hasPrefix("first") && !window.isDocumentEdited && window.subtitle == "" }
            #expect(window.title.hasPrefix("first"), "the window is still called “\(window.title)”")
            #expect(window.representedURL != nil && window.isRestorable)
            #expect(!window.isDocumentEdited && window.subtitle == "")
            #expect(model.fileURL?.standardizedFileURL == place.standardizedFileURL && model.title == "first.md")

            model.updateText("# First\n\nMore")
            guardian.save()
            #expect(try contents(of: place) == "# First\n\nMore")
            #expect(asked() == 1)
            // SwiftUI builds the view again for the document's new URL; the model stays where it is.
            try await settle()
            #expect(guardian.model === model && model.fileURL?.standardizedFileURL == place.standardizedFileURL)
            window.performClose(nil)
            try await settle()
            #expect(!window.isVisible && window.attachedSheet == nil && asked() == 1)
            #expect(try contents(of: place) == "# First\n\nMore")
        }
    }

    /// The question itself: a save panel on a sheet over the window, offering `Untitled.md` as a
    /// Markdown file. Cancel there leaves the document untitled; a second ⌘S behind the panel asks
    /// nothing more.
    @Test func theFirstSaveAsksOnASavePanel() async throws {
        let panel = NewDocumentCommand.makeLocationPanel()
        #expect(panel.nameFieldStringValue == "Untitled.md" && panel.canCreateDirectories)
        #expect(panel.allowedContentTypes == [.markdown, .markdownVariant])

        let (window, guardian, scratch) = try await openUntitled()
        let model = try #require(guardian.model)
        model.updateText("typed")
        guardian.save()
        await eventually { window.attachedSheet is NSSavePanel }
        let sheet = try #require(window.attachedSheet as? NSSavePanel)
        #expect(sheet.nameFieldStringValue == "Untitled.md")
        guardian.save()
        try await settle()
        #expect(window.attachedSheet === sheet)
        sheet.cancel(nil)
        try await waitForSheetToGo(on: window)
        // No second question comes up for the ⌘S behind the panel.
        try await settle()
        #expect(window.attachedSheet == nil)
        #expect(model.isUntitled && model.text == "typed" && exists(scratch))
        // The panel's Save cannot be pressed from a test: `ok(_:)` on the panel (its view is another
        // process's) never came back to the test's task, the host hung and once crashed later. The
        // tests above answer in the panel's place.
        window.performClose(nil)
        try await settle()
        try click("Don't Save", onSheetOf: window)
        await eventually { !window.isVisible }
        #expect(!window.isVisible && !exists(scratch.deletingLastPathComponent()))
    }

    @Test func mapsAlertButtonsToChoices() {
        #expect(UnsavedChangesAlert.choice(for: .alertFirstButtonReturn) == .save)
        #expect(UnsavedChangesAlert.choice(for: .alertSecondButtonReturn) == .cancel)
        #expect(UnsavedChangesAlert.choice(for: .alertThirdButtonReturn) == .discard)
        #expect(UnsavedChangesAlert.choice(for: .cancel) == .cancel)
        let alert = UnsavedChangesAlert.makeAlert(documentName: "notes.md")
        #expect(alert.buttons.map(\.title) == ["Save", "Cancel", "Don't Save"])
        #expect(alert.messageText.contains("notes.md"))
        let change = UnsavedChangesAlert.makeExternalChangeAlert(documentName: "notes.md")
        #expect(change.buttons.map(\.title) == ["Keep My Edits", "Reload"])
        #expect(change.messageText.contains("notes.md"))
    }

    /// The test host is the app itself: a document it opens must not land in the user's File ▸ Open
    /// Recent list.
    @Test func openingLeavesOpenRecentAlone() async throws {
        let before = NSDocumentController.shared.recentDocumentURLs
        let (window, _) = try await open(try temporaryFile("# Recent"))
        try await settle()
        #expect(NSDocumentController.shared.recentDocumentURLs == before)
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == false)
    }

    /// A document's window opens where it was closed, and at that size; a document not open here before
    /// opens where the last window was, or, with that window still there, at its size next to it. SwiftUI
    /// opened every document window at the default size in the middle of the screen. (Where the system
    /// prefers tabs, a second document joins the first one's window, which the test rules out.)
    @Test func windowsOpenWhereTheyWere() async throws {
        let suites = PreferenceSuites()
        let kept = DocumentWindowGuard.frames
        let tabbing = NSWindow.allowsAutomaticWindowTabbing
        DocumentWindowGuard.frames = DocumentWindowFrames(defaults: suites.make())
        NSWindow.allowsAutomaticWindowTabbing = false
        defer {
            DocumentWindowGuard.frames = kept
            NSWindow.allowsAutomaticWindowTabbing = tabbing
            suites.removeAll()
        }
        let screen = try #require(NSScreen.main?.visibleFrame)
        let place = NSRect(x: screen.minX + 60, y: screen.minY + 80, width: 640, height: 480)
        let file = try temporaryFile("# Here")
        let (first, _) = try await open(file)
        try await settle()
        #expect(first.frame != place)
        first.setFrame(place, display: true)
        first.performClose(nil)
        try await settle()
        let (again, _) = try await open(file)
        try await settle()
        #expect(again !== first && again.frame == place)
        // Another document, with that window still open: the same size, not on top of it.
        let (other, _) = try await open(try temporaryFile("# There"))
        try await settle()
        #expect(other.frame.size == place.size)
        #expect(abs(other.frame.minX - place.minX) > 10 || abs(other.frame.maxY - place.maxY) > 10)
        other.performClose(nil)
        again.performClose(nil)
        try await settle()
        // And with no window open, exactly where the last one was.
        let elsewhere = try temporaryFile("# Elsewhere")
        let (third, _) = try await open(elsewhere)
        try await settle()
        #expect(third.frame == place)
        // A document's own place is its place, another window being there or not: two documents kept
        // at the same spot (both zoomed, say) open one on the other, and neither is nudged aside for good.
        let (back, _) = try await open(file)
        try await settle()
        #expect(back.frame == place && third.frame == place)
        back.performClose(nil)
        third.performClose(nil)
        try await settle()
        #expect(DocumentWindowGuard.frames.ownFrame(for: file) == DocumentWindowGuard.frames.ownFrame(for: elsewhere))
    }

    /// A window without unsaved edits closes without asking, and closing it closes its model and takes
    /// down the web view and the text view: SwiftUI keeps the closed window alive, and with it a
    /// WebContent process of about 20 MB.
    @Test func closingReleasesTheDocument() async throws {
        let (window, guardian) = try await open(try temporaryFile("# Closing"))
        let model = try #require(guardian.model)
        try await settle()
        func views(of type: NSView.Type, in view: NSView?) -> Int {
            guard let view else { return 0 }
            return (view.isKind(of: type) ? 1 : 0) + view.subviews.map { views(of: type, in: $0) }.reduce(0, +)
        }
        #expect(views(of: WKWebView.self, in: window.contentView) + views(of: NSTextView.self, in: window.contentView) > 0)
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == false && window.attachedSheet == nil)
        #expect(model.isOpen == false)
        #expect(views(of: WKWebView.self, in: window.contentView) == 0 && views(of: NSTextView.self, in: window.contentView) == 0)
    }

    @Test func asksWhenTheFileChangesUnderUnsavedEdits() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.autosaves = false
        model.externalChangePolicy = .ask
        model.updateText("mine")
        try await settle()
        try Data("theirs".utf8).write(to: file)
        for _ in 0..<40 where window.attachedSheet == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(window.attachedSheet != nil)
        #expect(model.pendingExternalChange == "theirs")
        try click("Keep My Edits", onSheetOf: window)
        try await settle()
        #expect(model.text == "mine")
        #expect(model.needsSavePrompt == true)
        #expect(try contents(of: file) == "theirs")
        try await waitForSheetToGo(on: window)
        try Data("theirs again".utf8).write(to: file)
        for _ in 0..<40 where window.attachedSheet == nil {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(window.attachedSheet != nil)
        try click("Reload", onSheetOf: window)
        try await settle()
        #expect(model.text == "theirs again")
        #expect(model.needsSavePrompt == false)
        try await waitForSheetToGo(on: window)
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == false)
    }

    @Test func asksBeforeClosingUnsavedManualEditsAndCanDiscardThem() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.autosaves = false
        model.updateText("two")
        try await settle()
        #expect(window.isDocumentEdited == true)
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == true)
        #expect(window.attachedSheet != nil)
        try click("Don't Save", onSheetOf: window)
        try await settle()
        #expect(window.isVisible == false)
        #expect(try contents(of: file) == "one")
    }

    @Test func saveButtonWritesThenCloses() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.updateText("two")
        window.performClose(nil)
        try await settle()
        try click("Save", onSheetOf: window)
        try await settle()
        #expect(window.isVisible == false)
        #expect(try contents(of: file) == "two")
    }

    /// Another program wrote the file right before Save was clicked, before the watcher reported it:
    /// the window asks about the change instead of closing without writing.
    @Test func saveInTheCloseSheetAsksAboutAnUnreportedChange() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.autosaves = false
        model.externalChangePolicy = .ask
        model.updateText("mine")
        try await settle()
        window.performClose(nil)
        try await settle()
        #expect(window.attachedSheet != nil)
        try Data("theirs".utf8).write(to: file)
        try click("Save", onSheetOf: window)
        try await settle()
        #expect(window.isVisible == true)
        #expect(try contents(of: file) == "theirs")
        #expect(window.attachedSheet != nil)
        try click("Keep My Edits", onSheetOf: window)
        try await settle()
        #expect(try contents(of: file) == "mine")
        #expect(window.isVisible == false)
    }

    /// With automatic saving, a write that fails at close or quit time keeps the window and asks.
    @Test func failedAutomaticSaveAsksBeforeClosingOrQuitting() async throws {
        let file = try temporaryFile("one")
        let directory = file.deletingLastPathComponent()
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.autosaves = true
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        model.updateText("two")
        #expect(NSApp.delegate?.applicationShouldTerminate?(NSApp) == .terminateLater)
        try await settle()
        #expect(window.attachedSheet != nil)
        try click("Cancel", onSheetOf: window)
        try await waitForSheetToGo(on: window)
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == true)
        #expect(window.attachedSheet != nil)
        #expect(model.saveError != nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path)
        try click("Save", onSheetOf: window)
        try await settle()
        #expect(window.isVisible == false)
        #expect(try contents(of: file) == "two")
    }

    /// Renaming or moving the open file (as Finder, `mv` or a sync client does): the window's model
    /// follows it, so ⌘S writes the renamed file and does not bring back the old one.
    @Test func savesWhereTheFileWasMoved() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.autosaves = false
        model.updateText("edited after rename")
        let renamed = file.deletingLastPathComponent().appendingPathComponent("renamed.md")
        try FileManager.default.moveItem(at: file, to: renamed)
        for _ in 0..<60 where model.fileURL?.lastPathComponent != "renamed.md" {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(model.fileURL?.lastPathComponent == "renamed.md")
        #expect(model.saveNow() == .written)
        #expect(try contents(of: renamed) == "edited after rename")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == false)
    }

    @Test func cancelKeepsTheWindowAndTheEdits() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.updateText("two")
        window.performClose(nil)
        try await settle()
        try click("Cancel", onSheetOf: window)
        try await settle()
        #expect(window.isVisible == true)
        #expect(window.attachedSheet == nil)
        #expect(model.text == "two")
        #expect(try contents(of: file) == "one")
        // Leave nothing open.
        try await waitForSheetToGo(on: window)
        window.performClose(nil)
        try await settle()
        try click("Don't Save", onSheetOf: window)
        try await settle()
        #expect(window.isVisible == false)
    }

    @Test func autosavingWindowsCloseQuietly() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.autosaves = true
        model.updateText("two")
        #expect(window.isDocumentEdited == false)
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == false)
        #expect(window.attachedSheet == nil)
        #expect(try contents(of: file) == "two")
    }

    @Test func editedDotFollowsTheUnsavedState() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        #expect(window.subtitle == "")
        model.updateText("two")
        try await settle()
        #expect(window.isDocumentEdited == true)
        #expect(window.subtitle == "Edited")
        #expect(DocumentWindowGuard.needingReview.contains { $0 === guardian })
        model.saveNow()
        try await settle()
        #expect(window.isDocumentEdited == false)
        #expect(window.subtitle == "")
        #expect(!DocumentWindowGuard.needingReview.contains { $0 === guardian })
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == false)
    }

    @Test func reloadAsksBeforeDroppingUnsavedEdits() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        let model = try #require(guardian.model)
        model.updateText("two")
        try Data("disk".utf8).write(to: file)
        let reload = Task { await guardian.reload() }
        try await settle()
        #expect(window.attachedSheet != nil)
        try click("Cancel", onSheetOf: window)
        await reload.value
        #expect(model.text == "two")
        try await waitForSheetToGo(on: window)
        let reloadAgain = Task { await guardian.reload() }
        try await settle()
        try click("Revert", onSheetOf: window)
        await reloadAgain.value
        #expect(model.text == "disk")
        window.performClose(nil)
        try await settle()
        #expect(window.isVisible == false)
    }

    @Test func quitReviewStopsAtCancelAndSavesOnRequest() async throws {
        let first = try temporaryFile("first")
        let second = try temporaryFile("second")
        let (window1, guard1) = try await open(first)
        let (window2, guard2) = try await open(second)
        try #require(guard1.model).updateText("first edited")
        try #require(guard2.model).updateText("second edited")
        let review = Task { await DocumentWindowGuard.review([guard1, guard2]) }
        try await settle()
        try click("Save", onSheetOf: window1)
        try await settle()
        #expect(try contents(of: first) == "first edited")
        try click("Cancel", onSheetOf: window2)
        #expect(await review.value == false)
        #expect(try contents(of: second) == "second")
        try await waitForSheetToGo(on: window2)
        #expect(DocumentWindowGuard.needingReview.map { $0 === guard2 } == [true])
        let reviewAgain = Task { await DocumentWindowGuard.review(DocumentWindowGuard.needingReview) }
        try await settle()
        #expect(window1.attachedSheet == nil)
        try click("Don't Save", onSheetOf: window2)
        #expect(await reviewAgain.value == true)
        #expect(try contents(of: second) == "second")
        // Don't Save keeps the edits in memory (a later Cancel could still stop the quit).
        window1.performClose(nil)
        window2.performClose(nil)
        try await settle()
        #expect(window1.isVisible == false)
        try click("Don't Save", onSheetOf: window2)
        try await settle()
        #expect(window2.isVisible == false)
    }

    /// Quitting asks the app delegate, which lets a clean app go at once. A minimized window and the
    /// windows of a hidden app are not visible but still hold unsaved edits: quitting asks about them,
    /// back on screen.
    @Test func quitReviewIncludesMinimizedWindowsAndAHiddenApp() async throws {
        let file = try temporaryFile("one")
        let (window, guardian) = try await open(file)
        #expect(NSApp.delegate?.applicationShouldTerminate?(NSApp) == .terminateNow)
        let model = try #require(guardian.model)
        model.autosaves = false
        model.updateText("two")
        try await settle()
        window.miniaturize(nil)
        for _ in 0..<40 where !window.isMiniaturized {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(window.isMiniaturized)
        #expect(DocumentWindowGuard.needingReview.contains { $0 === guardian })
        #expect(NSApp.delegate?.applicationShouldTerminate?(NSApp) == .terminateLater)
        try await settle()
        #expect(window.isMiniaturized == false)
        #expect(window.attachedSheet != nil)
        try click("Cancel", onSheetOf: window)
        try await waitForSheetToGo(on: window)

        NSApp.hide(nil)
        for _ in 0..<40 where !NSApp.isHidden {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(DocumentWindowGuard.needingReview.contains { $0 === guardian })
        let review = Task { await DocumentWindowGuard.review(DocumentWindowGuard.needingReview) }
        try await settle()
        #expect(NSApp.isHidden == false)
        #expect(window.attachedSheet != nil)
        try click("Don't Save", onSheetOf: window)
        #expect(await review.value == true)
        #expect(try contents(of: file) == "one")

        // Leave nothing open, hidden or minimized.
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        try await waitForSheetToGo(on: window)
        window.performClose(nil)
        try await settle()
        if window.attachedSheet != nil { try click("Don't Save", onSheetOf: window) }
        try await settle()
        #expect(window.isVisible == false)
    }
}

/// How often a test's stand-in for the save panel was asked.
@MainActor
private final class QuestionCount {
    var value = 0
}
