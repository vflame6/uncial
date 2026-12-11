import Foundation
import Testing
import UncialCore
@testable import Uncial

@MainActor
@Suite struct DocumentViewModelTests {
    private let directory = TemporaryDirectory()

    /// A `doc.md` holding `contents`, in a folder of its own.
    private func temporaryFile(_ contents: String) throws -> URL {
        try directory.file(UUID().uuidString + "/doc.md", contents)
    }

    private func contents(of file: URL) throws -> String {
        String(decoding: try Data(contentsOf: file), as: UTF8.self)
    }

    /// Waits until `condition` holds, for up to `seconds`: the model's timers run on the main actor,
    /// which other suites' tests share, so a fixed pause could end before they had run. Waits for
    /// something not to happen keep their fixed pauses.
    private func eventually(within seconds: Double = 3, _ condition: () throws -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while try !condition(), ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// The attachment search reaches the renderer and a change re-renders.
    @Test func attachmentSearchReRenders() async throws {
        let file = try temporaryFile("![a](a.gif)")
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("attachments"), withIntermediateDirectories: true)
        try Data([0x47, 0x49, 0x46]).write(to: directory.appendingPathComponent("attachments/a.gif"))
        let model = DocumentViewModel(fileURL: file, initialText: "![a](a.gif)", renderDelay: .milliseconds(20), saveDelay: .seconds(5))
        try await eventually { model.body.contains("<img src=\"a.gif\"") }
        #expect(model.body.contains("<img src=\"a.gif\""))
        model.attachmentSearch = AttachmentSearch()
        try await eventually { model.body.contains("<img src=\"data:image/gif;base64,R0lG\"") }
        #expect(model.body.contains("<img src=\"data:image/gif;base64,R0lG\""))
    }

    /// SwiftUI builds a document view, and so a model, on every re-init and keeps only the first: a model
    /// renders, watches and observes quitting only once started (DocumentView starts it when it appears),
    /// so the discarded ones cost nothing (a render per autosave before).
    @Test func worksOnlyOnceStarted() async throws {
        let file = try temporaryFile("# One")
        let model = DocumentViewModel(fileURL: file, initialText: "# One", renderDelay: .milliseconds(20), saveDelay: .seconds(5), starts: false)
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.body.isEmpty)
        try Data("# Two".utf8).write(to: file)
        try await Task.sleep(for: .milliseconds(500))
        #expect(model.text == "# One")
        model.start()
        try await eventually { model.body.contains("One") }
        #expect(model.body.contains("One"))
        try Data("# Three".utf8).write(to: file)
        try await eventually { model.text == "# Three" }
        #expect(model.text == "# Three")
    }

    /// A closed window's model stops following its file and lets its page go: SwiftUI keeps closed
    /// document windows alive, and every document viewed stayed resident and re-rendered on each change.
    @Test func closingStopsTheModel() async throws {
        let file = try temporaryFile("# One")
        let model = DocumentViewModel(fileURL: file, initialText: "# One", renderDelay: .milliseconds(20), saveDelay: .seconds(5))
        try await eventually { model.isOpen && model.body.contains("One") }
        #expect(model.isOpen && model.body.contains("One"))
        model.close()
        #expect(!model.isOpen && model.body.isEmpty)
        try Data("# Two".utf8).write(to: file)
        try await Task.sleep(for: .milliseconds(600))
        #expect(model.text == "# One" && model.body.isEmpty)
    }

    @Test func rendersInitialTextAndEdits() async throws {
        let file = try temporaryFile("# Hi")
        let model = DocumentViewModel(fileURL: file, initialText: "# Hi", renderDelay: .milliseconds(20), saveDelay: .seconds(5))
        try await eventually { model.body.contains("<h1 id=\"hi\" data-line=\"1\" data-sourcepos=\"1:1-1:4\">Hi</h1>") }
        #expect(model.body.contains("<h1 id=\"hi\" data-line=\"1\" data-sourcepos=\"1:1-1:4\">Hi</h1>"))
        model.updateText("# Yo")
        try await eventually { model.body.contains("<h1 id=\"yo\" data-line=\"1\" data-sourcepos=\"1:1-1:4\">Yo</h1>") }
        #expect(model.body.contains("<h1 id=\"yo\" data-line=\"1\" data-sourcepos=\"1:1-1:4\">Yo</h1>"))
        #expect(model.hasUnsavedChanges == true)
    }

    @Test func keepsStatisticsCurrent() async throws {
        let file = try temporaryFile("# Hi")
        let model = DocumentViewModel(fileURL: file, initialText: "# Hi", renderDelay: .milliseconds(20), saveDelay: .seconds(5))
        #expect(model.statistics == DocumentStatistics(lines: 1, words: 1, characters: 4))
        model.updateText("# Hi there\nmore")
        try await eventually { model.statistics == DocumentStatistics(lines: 2, words: 3, characters: 15) }
        #expect(model.statistics == DocumentStatistics(lines: 2, words: 3, characters: 15))
    }

    /// The outline's headings are there with the window, before the first render (a model SwiftUI builds
    /// and drops reads none), and follow the text with the page.
    @Test func keepsHeadingsCurrent() async throws {
        let file = try temporaryFile("# Hi\n\ntext")
        let model = DocumentViewModel(fileURL: file, initialText: "# Hi\n\ntext", renderDelay: .milliseconds(20), saveDelay: .seconds(5), starts: false)
        #expect(model.headings.isEmpty)
        model.start()
        #expect(model.headings == [MarkdownOutline.Heading(level: 1, text: "Hi", line: 1)])
        model.updateText("intro\n\n## Yo\n\n### Deeper")
        let edited = [MarkdownOutline.Heading(level: 2, text: "Yo", line: 3), MarkdownOutline.Heading(level: 3, text: "Deeper", line: 5)]
        try await eventually { model.headings == edited }
        #expect(model.headings == edited)
    }

    @Test func typingIsWrittenAfterThePause() async throws {
        let file = try temporaryFile("a")
        let model = DocumentViewModel(fileURL: file, initialText: "a", saveDelay: .milliseconds(50))
        model.autosaves = true
        model.updateText("ab")
        model.updateText("abc")
        #expect(try contents(of: file) == "a")
        try await eventually { try contents(of: file) == "abc" }
        #expect(try contents(of: file) == "abc")
        #expect(model.hasUnsavedChanges == false)
        #expect(model.saveError == nil)
    }

    /// A save changes the text, not the file around it: Finder tags, other extended attributes, the
    /// permissions and the creation date stay (an atomic write renamed a new file over the old one).
    @Test func saveKeepsTheFilesMetadata() throws {
        let file = try temporaryFile("old")
        let created = Date(timeIntervalSince1970: 1_577_836_800)
        var values = URLResourceValues()
        values.creationDate = created
        var url = file
        try url.setResourceValues(values)
        try (file as NSURL).setResourceValue(["Red", "Work"], forKey: .tagNamesKey)
        let marker = Array("kept".utf8)
        #expect(setxattr(file.path, "com.example.uncial", marker, marker.count, 0, 0) == 0)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)

        let model = DocumentViewModel(fileURL: file, initialText: "old", saveDelay: .seconds(5))
        model.updateText("new")
        #expect(model.saveNow() == .written)

        #expect(try contents(of: file) == "new")
        let after = try URL(fileURLWithPath: file.path).resourceValues(forKeys: [.tagNamesKey, .creationDateKey])
        #expect(after.tagNames == ["Red", "Work"])
        #expect(after.creationDate == created)
        var buffer = [UInt8](repeating: 0, count: 16)
        let size = getxattr(file.path, "com.example.uncial", &buffer, buffer.count, 0, 0)
        #expect(size == marker.count && Array(buffer.prefix(max(size, 0))) == marker)
        #expect(try FileManager.default.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int == 0o600)
    }

    @Test func externalChangeIsAdoptedWhenClean() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one")
        try await Task.sleep(for: .milliseconds(150))
        try Data("two".utf8).write(to: file)
        try await eventually { model.text == "two" && model.body.contains("two") }
        #expect(model.text == "two")
        #expect(model.hasUnsavedChanges == false)
        #expect(model.body.contains("two"))
    }

    /// A file that is away for seconds (a branch switch, a sync client re-downloading it) is followed
    /// again when it comes back.
    @Test func followsTheFileBackAfterALongAbsence() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one")
        try await Task.sleep(for: .milliseconds(150))
        try FileManager.default.removeItem(at: file)
        try await Task.sleep(for: .milliseconds(1500))
        try Data("two".utf8).write(to: file)
        try await eventually(within: 5) { model.text == "two" }
        #expect(model.text == "two")
        #expect(model.hasUnsavedChanges == false)
    }

    @Test func localEditsSurviveAConcurrentExternalChange() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .milliseconds(900))
        model.autosaves = true
        try await Task.sleep(for: .milliseconds(150))
        model.updateText("mine")
        try Data("theirs".utf8).write(to: file)
        try await Task.sleep(for: .milliseconds(500))
        #expect(model.text == "mine")
        try await eventually { try contents(of: file) == "mine" }
        #expect(try contents(of: file) == "mine")
    }

    @Test func externalChangeUnderUnsavedEditsAsksAndCanReload() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .milliseconds(300))
        model.autosaves = true
        var asked: [String] = []
        model.externalChangeResolver = { name in
            asked.append(name)
            return .reload
        }
        try await Task.sleep(for: .milliseconds(150))
        model.updateText("mine")
        try Data("theirs".utf8).write(to: file)
        try await eventually { asked == ["doc.md"] && model.text == "theirs" }
        #expect(asked == ["doc.md"])
        #expect(model.text == "theirs")
        #expect(model.hasUnsavedChanges == false)
        #expect(model.pendingExternalChange == nil)
        #expect(try contents(of: file) == "theirs")
    }

    /// While the question is open the file can change again, even back to the text it had: Reload
    /// adopts what the file holds when the answer comes, not what it held when the question was asked.
    @Test func reloadAdoptsTheFileAsItIsWhenAnswered() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .seconds(5))
        model.externalChangePolicy = .ask
        var answer: CheckedContinuation<ExternalChangeChoice, Never>?
        model.externalChangeResolver = { _ in await withCheckedContinuation { answer = $0 } }
        try await Task.sleep(for: .milliseconds(150))
        model.updateText("mine")
        try Data("theirs".utf8).write(to: file)
        try await eventually { model.pendingExternalChange == "theirs" }
        #expect(model.pendingExternalChange == "theirs")
        try Data("one".utf8).write(to: file)
        try await eventually { model.pendingExternalChange == "one" }
        #expect(model.pendingExternalChange == "one")
        answer?.resume(returning: .reload)
        try await eventually { model.text == "one" }
        #expect(model.text == "one")
        #expect(model.hasUnsavedChanges == false)
        #expect(try contents(of: file) == "one")
    }

    @Test func keptEditsAreWrittenOnlyAfterTheAnswer() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .milliseconds(50))
        model.autosaves = true
        model.externalChangeResolver = { _ in
            try? await Task.sleep(for: .milliseconds(400))
            return .keepLocal
        }
        try await Task.sleep(for: .milliseconds(150))
        model.updateText("mine")
        try Data("theirs".utf8).write(to: file)
        try await eventually { model.pendingExternalChange == "theirs" }
        // The question is open: the pending save is held, the file keeps the other program's text.
        #expect(model.pendingExternalChange == "theirs")
        #expect(model.text == "mine" && model.hasUnsavedChanges == true && model.needsSavePrompt == true)
        #expect(try contents(of: file) == "theirs")
        // The answer comes 400 ms after the question; the write follows it (waited for, not timed: the
        // main actor is shared with other suites' tests).
        for _ in 0..<30 where model.hasUnsavedChanges {
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(model.pendingExternalChange == nil)
        #expect(try contents(of: file) == "mine")
        #expect(model.hasUnsavedChanges == false && model.needsSavePrompt == false)
    }

    @Test func saveChecksTheFileBeforeWriting() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .seconds(5))
        var asked = 0
        model.externalChangeResolver = { _ in
            asked += 1
            return .keepLocal
        }
        model.updateText("mine")
        // Written behind the watcher's back: the save must not land before the question is asked.
        try Data("theirs".utf8).write(to: file)
        model.saveNow()
        #expect(try contents(of: file) == "theirs")
        #expect(model.pendingExternalChange == "theirs")
        try await eventually { asked == 1 && model.pendingExternalChange == nil }
        #expect(asked == 1)
        #expect(model.pendingExternalChange == nil && model.text == "mine" && model.hasUnsavedChanges == true)
        model.saveNow()
        #expect(try contents(of: file) == "mine")
    }

    @Test func silentPoliciesKeepOrReloadWithoutAsking() async throws {
        for policy in [ExternalChangePolicy.keepLocal, .reload] {
            let file = try temporaryFile("one")
            let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .seconds(5))
            model.externalChangePolicy = policy
            var asked = 0
            model.externalChangeResolver = { _ in
                asked += 1
                return .reload
            }
            try await Task.sleep(for: .milliseconds(150))
            model.updateText("mine")
            try Data("theirs".utf8).write(to: file)
            try await Task.sleep(for: .milliseconds(500))
            #expect(asked == 0, "\(policy)")
            #expect(model.text == (policy == .reload ? "theirs" : "mine"), "\(policy)")
            #expect(model.hasUnsavedChanges == (policy == .keepLocal), "\(policy)")
        }
    }

    @Test func remoteContentIsDisarmedUnlessAllowed() async throws {
        let markdown = "![a](https://x.test/a.png)"
        let file = try temporaryFile(markdown)
        let model = DocumentViewModel(fileURL: file, initialText: markdown, renderDelay: .milliseconds(20))
        try await eventually { model.body.contains("data-blocked-src=\"https://x.test/a.png\"") }
        #expect(model.body.contains("data-blocked-src=\"https://x.test/a.png\""))
        model.remoteContent = true
        try await eventually { model.body.contains("<img src=\"https://x.test/a.png\"") }
        #expect(model.body.contains("<img src=\"https://x.test/a.png\""))
    }

    /// The page says how much it held back, which is what the window's bar goes by, and the reader's
    /// word for this document brings it in: the page is rendered again with its references as written.
    @Test func countsWhatWasBlockedUntilTheReaderLoadsIt() async throws {
        let markdown = "![a](https://x.test/a.png) ![b](https://x.test/b.png) [link](https://x.test)"
        let file = try temporaryFile(markdown)
        let model = DocumentViewModel(fileURL: file, initialText: markdown, renderDelay: .milliseconds(20))
        try await eventually { model.blockedRemoteReferences == 2 }
        #expect(model.blockedRemoteReferences == 2 && !model.loadsRemoteContentForThisDocument && !model.remoteContent)
        model.loadRemoteContentForThisDocument()
        #expect(model.loadsRemoteContentForThisDocument && model.remoteContent)
        try await eventually { model.blockedRemoteReferences == 0 }
        #expect(model.blockedRemoteReferences == 0 && model.body.contains("<img src=\"https://x.test/a.png\""))
        // A document that names nothing on the web has nothing to say.
        let plain = DocumentViewModel(fileURL: try temporaryFile("# Plain"), initialText: "# Plain", renderDelay: .milliseconds(20))
        try await eventually { !plain.body.isEmpty }
        #expect(plain.blockedRemoteReferences == 0)
    }

    @Test func reloadAdoptsDiskAndDropsPendingEdits() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .seconds(5))
        model.updateText("mine")
        try Data("disk".utf8).write(to: file)
        model.reload()
        #expect(model.text == "disk")
        #expect(model.hasUnsavedChanges == false)
        try await Task.sleep(for: .milliseconds(300))
        #expect(try contents(of: file) == "disk")
    }

    /// A failed save or reload is reported for the window in every mode: the save error used to show
    /// only under the editor, and a reload error only in place of an empty page.
    @Test func reportsSaveAndReloadProblems() async throws {
        let file = try temporaryFile("# a")
        let model = DocumentViewModel(fileURL: file, initialText: "# a", renderDelay: .milliseconds(20), saveDelay: .seconds(5))
        try await eventually { !model.body.isEmpty }
        #expect(model.problem == nil)
        try FileManager.default.removeItem(at: file)
        model.reload()
        #expect(model.problem?.hasPrefix("Couldn't reload: ") == true)
        try FileManager.default.removeItem(at: file.deletingLastPathComponent())
        model.updateText("# b")
        #expect(model.saveNow() == .failed)
        #expect(model.saveError != nil && model.hasUnsavedChanges == true)
        #expect(model.problem?.hasPrefix("Couldn't save: ") == true)
    }

    /// A document renamed or moved while open is saved, and watched, where it is now; the old path
    /// is not brought back.
    @Test func followsTheFileWhenItMoves() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .seconds(5))
        let renamed = file.deletingLastPathComponent().appendingPathComponent("renamed.md")
        try FileManager.default.moveItem(at: file, to: renamed)
        model.relocate(to: renamed)
        #expect(model.fileURL == renamed)
        #expect(model.title == "renamed.md")
        model.updateText("two")
        #expect(model.saveNow() == .written)
        #expect(try contents(of: renamed) == "two")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        try await Task.sleep(for: .milliseconds(300))
        try Data("three".utf8).write(to: renamed)
        try await eventually { model.text == "three" }
        #expect(model.text == "three")
    }

    /// A legacy-encoded file is written back in its own encoding, so only the edited characters
    /// change; a character that encoding cannot hold makes the file UTF-8, every character kept.
    @Test func savesInTheFilesOwnEncoding() throws {
        let latin1 = Data([0x23, 0x20, 0x43, 0x61, 0x66, 0xE9, 0x0A])
        let file = try temporaryFile("")
        try latin1.write(to: file)
        let decoded = MarkdownText.read(latin1)
        let model = DocumentViewModel(fileURL: file, initialText: decoded.text, encoding: decoded.encoding, saveDelay: .seconds(5))
        model.updateText(decoded.text + "x")
        #expect(model.saveNow() == .written)
        #expect(try Data(contentsOf: file) == latin1 + Data([0x78]))
        model.updateText(model.text + "日")
        #expect(model.saveNow() == .written)
        #expect(try Data(contentsOf: file) == Data("# Café\nx日".utf8))
    }

    /// Text read with replacement characters is never written back silently: the bytes they stand
    /// for would be lost.
    @Test func doesNotWriteALossyRead() throws {
        let bytes = Data([0x23, 0x20, 0xFF, 0x0A])
        let file = try temporaryFile("")
        try bytes.write(to: file)
        let model = DocumentViewModel(fileURL: file, initialText: String(decoding: bytes, as: UTF8.self), encoding: .utf8, isLossy: true, saveDelay: .seconds(5))
        model.updateText("# edited\n")
        #expect(model.saveNow() == .failed)
        #expect(model.saveError != nil)
        #expect(try Data(contentsOf: file) == bytes)
    }

    /// A write that fails under automatic saving leaves edits nothing will write: closing and
    /// quitting must ask. Reloading drops the edits and the stale error with them.
    @Test func failedAutomaticSaveNeedsThePrompt() throws {
        let file = try temporaryFile("one")
        let directory = file.deletingLastPathComponent()
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .seconds(5))
        model.autosaves = true
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: directory.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.path) }
        model.updateText("two")
        #expect(model.saveNow() == .failed)
        #expect(model.saveError != nil)
        #expect(model.needsSavePrompt == true)
        model.reload()
        #expect(model.saveError == nil)
        #expect(model.needsSavePrompt == false)
    }

    /// Saving says what it did, so a closing window can tell a write from a save that waits for an
    /// answer. Before closing, a change on disk is left for the window to ask about.
    @Test func saveReportsWhatItDid() async throws {
        let file = try temporaryFile("one")
        let model = DocumentViewModel(fileURL: file, initialText: "one", saveDelay: .seconds(5))
        var asked = 0
        model.externalChangeResolver = { _ in
            asked += 1
            return .keepLocal
        }
        #expect(model.saveNow() == .unchanged)
        model.updateText("mine")
        #expect(model.saveNow() == .written)
        model.updateText("mine again")
        try Data("theirs".utf8).write(to: file)
        #expect(model.saveBeforeClosing() == .needsDecision)
        #expect(model.pendingExternalChange == "theirs")
        try await Task.sleep(for: .milliseconds(200))
        #expect(asked == 0)
        #expect(try contents(of: file) == "theirs")
        model.resolveExternalChange(.keepLocal)
        #expect(model.saveBeforeClosing() == .written)
        #expect(try contents(of: file) == "mine again")
        try await Task.sleep(for: .milliseconds(200))
        model.externalChangePolicy = .reload
        model.updateText("edited")
        try Data("theirs 2".utf8).write(to: file)
        #expect(model.saveBeforeClosing() == .adopted)
        #expect(model.text == "theirs 2")
    }

    @Test func savesOnlyOnRequestByDefault() async throws {
        let file = try temporaryFile("a")
        let model = DocumentViewModel(fileURL: file, initialText: "a", saveDelay: .milliseconds(50))
        #expect(model.autosaves == false)
        #expect(model.needsSavePrompt == false)
        model.updateText("ab")
        try await Task.sleep(for: .milliseconds(400))
        #expect(try contents(of: file) == "a")
        #expect(model.hasUnsavedChanges == true)
        #expect(model.needsSavePrompt == true)
        model.saveIfAutomatic()
        #expect(try contents(of: file) == "a")
        model.saveNow()
        #expect(try contents(of: file) == "ab")
        #expect(model.needsSavePrompt == false)
    }

    @Test func saveIfAutomaticWritesOnlyWhenAutosaving() throws {
        let file = try temporaryFile("a")
        let model = DocumentViewModel(fileURL: file, initialText: "a", saveDelay: .seconds(5))
        model.autosaves = true
        model.updateText("b")
        #expect(model.needsSavePrompt == false)
        model.saveIfAutomatic()
        #expect(try contents(of: file) == "b")
    }

    @Test func changingTheSavePolicySettlesTheFile() async throws {
        let file = try temporaryFile("a")
        let model = DocumentViewModel(fileURL: file, initialText: "a", saveDelay: .seconds(5))
        model.updateText("manual")
        model.autosaves = true
        #expect(try contents(of: file) == "manual")
        model.updateText("pending")
        model.autosaves = false
        #expect(try contents(of: file) == "pending")
        model.updateText("later")
        try await Task.sleep(for: .milliseconds(300))
        #expect(try contents(of: file) == "pending")
        #expect(model.hasUnsavedChanges == true)
    }

    // MARK: Untitled documents

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    /// An untitled document on a scratch file of its own, in an untitled folder of this test's.
    private func untitledModel(starts: Bool = true) throws -> (model: DocumentViewModel, scratch: URL, untitled: UntitledDocuments) {
        let untitled = UntitledDocuments(folder: directory.url("untitled", isDirectory: true))
        let scratch = try untitled.makeScratch()
        let model = DocumentViewModel(fileURL: scratch, initialText: "", renderDelay: .milliseconds(20), saveDelay: .milliseconds(50), starts: starts, untitled: untitled)
        return (model, scratch, untitled)
    }

    /// Nothing writes an untitled document on its own, with automatic saving either: its text is in the
    /// window only, so it needs the prompt as soon as it has any, and every save answers that it needs a
    /// place first (an empty one's too: ⌘S in a new window asks where).
    @Test(arguments: [false, true])
    func anUntitledDocumentIsNeverSavedByItself(autosaves: Bool) async throws {
        let (model, scratch, untitled) = try untitledModel()
        model.autosaves = autosaves
        #expect(model.isUntitled && model.title == "Untitled")
        #expect(!model.needsSavePrompt)
        #expect(model.saveNow() == .needsLocation)
        model.updateText("typed")
        #expect(model.needsSavePrompt)
        model.saveIfAutomatic()
        // Past the automatic save's delay.
        try await Task.sleep(for: .milliseconds(300))
        #expect(model.saveNow() == .needsLocation)
        #expect(model.saveBeforeClosing() == .needsLocation)
        model.autosaves.toggle()
        #expect(try contents(of: scratch) == "")
        #expect(model.needsSavePrompt && model.saveError == nil && model.text == "typed")
        model.updateText("")
        #expect(!model.needsSavePrompt)
        // A file called Untitled.md anywhere else is an ordinary document.
        let named = DocumentViewModel(fileURL: try directory.file("notes/Untitled.md", "a"), initialText: "a", starts: false, untitled: untitled)
        #expect(!named.isUntitled && named.title == "Untitled.md")
        named.updateText("b")
        #expect(named.saveNow() == .written)
    }

    /// The first save writes the text where the user chose and the document is that file from then on:
    /// its title, its saves, the changes on disk it follows. The scratch folder goes.
    @Test func savingAnUntitledDocumentMovesItToItsPlace() async throws {
        let (model, scratch, _) = try untitledModel()
        model.updateText("# Notes")
        let place = try directory.folder("notes").appendingPathComponent("first.md")
        #expect(model.save(to: place) == .written)
        #expect(try contents(of: place) == "# Notes")
        #expect(model.fileURL == place && !model.isUntitled && model.title == "first.md")
        #expect(!model.needsSavePrompt && !model.hasUnsavedChanges && model.saveError == nil)
        #expect(!exists(scratch.deletingLastPathComponent()))
        model.updateText("# Notes\n\nMore")
        #expect(model.needsSavePrompt)
        #expect(model.saveNow() == .written)
        #expect(try contents(of: place) == "# Notes\n\nMore")
        try Data("# Changed".utf8).write(to: place)
        try await eventually { model.text == "# Changed" }
        #expect(model.text == "# Changed")
        try await eventually { model.body.contains("Changed") }
        #expect(model.body.contains("Changed"))
    }

    /// A file at the chosen place is replaced (the save panel asked), and a second `save(to:)` is an
    /// ordinary save: the document has its place.
    @Test func theFirstSaveReplacesAFileAtTheChosenPlace() throws {
        let (model, _, _) = try untitledModel(starts: false)
        model.updateText("new")
        let place = try directory.file("notes/taken.md", "old")
        #expect(model.save(to: place) == .written)
        #expect(try contents(of: place) == "new")
        model.updateText("newer")
        let elsewhere = directory.url("notes/elsewhere.md")
        #expect(model.save(to: elsewhere) == .written)
        #expect(try contents(of: place) == "newer")
        #expect(!exists(elsewhere) && model.fileURL == place)
    }

    /// A first save that fails loses nothing: the document is still untitled, with its text, its scratch
    /// file and the prompt, and says why. The untitled folder itself is no place to save to: it goes
    /// with the document.
    @Test func aFailedFirstSaveKeepsTheUntitledDocument() throws {
        let (model, scratch, untitled) = try untitledModel(starts: false)
        model.updateText("kept")
        #expect(model.save(to: directory.url("missing/folder/note.md")) == .failed)
        #expect(model.isUntitled && model.text == "kept" && model.needsSavePrompt && model.saveError != nil)
        #expect(exists(scratch))
        let inside = scratch.deletingLastPathComponent().appendingPathComponent("inside.md")
        #expect(model.save(to: inside) == .failed)
        #expect(model.save(to: untitled.folder.appendingPathComponent("other/inside.md")) == .failed)
        #expect(model.isUntitled && model.saveError != nil && !exists(inside) && exists(scratch))
        let place = try directory.folder("notes").appendingPathComponent("note.md")
        #expect(model.save(to: place) == .written)
        #expect(model.saveError == nil && model.problem == nil)
        #expect(try contents(of: place) == "kept")
    }

    /// What was pasted or dropped into an untitled document sits next to its scratch file; the first
    /// save moves it next to the document, and a link to a file that had to take another name (another
    /// file has it there) follows.
    @Test func theFirstSaveTakesAttachmentsAlong() throws {
        let (model, scratch, _) = try untitledModel(starts: false)
        let home = scratch.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: home.appendingPathComponent("attachments"), withIntermediateDirectories: true)
        try Data("mine".utf8).write(to: home.appendingPathComponent("attachments/shot.png"))
        try Data("kept".utf8).write(to: home.appendingPathComponent("attachments/kept.png"))
        model.updateText("![shot](attachments/shot.png) and ![kept](attachments/kept.png)")
        let notes = try directory.folder("notes")
        try directory.file("notes/attachments/shot.png", "theirs")
        #expect(model.save(to: notes.appendingPathComponent("note.md")) == .written)
        #expect(model.text == "![shot](attachments/shot%202.png) and ![kept](attachments/kept.png)")
        #expect(try contents(of: notes.appendingPathComponent("note.md")) == model.text)
        #expect(try contents(of: notes.appendingPathComponent("attachments/shot 2.png")) == "mine")
        #expect(try contents(of: notes.appendingPathComponent("attachments/shot.png")) == "theirs")
        #expect(try contents(of: notes.appendingPathComponent("attachments/kept.png")) == "kept")
        #expect(!exists(home) && !model.hasUnsavedChanges && model.saveError == nil)
    }

    /// A Markdown file dropped into an untitled document is linked where it is, by a path that climbs
    /// out of the scratch folder. The first save writes the link from the document's own place; a link
    /// the user typed that leads nowhere stays as typed.
    @Test func theFirstSaveWritesLinksFromTheDocumentsPlace() throws {
        let (model, scratch, _) = try untitledModel(starts: false)
        let other = try directory.file("notes/other one.md", "# Other")
        let link = AttachmentImporter.markdown(for: other, relativeTo: scratch.deletingLastPathComponent())
        #expect(link.hasPrefix("[other one.md](../"))
        model.updateText("See \(link) and [nothing](../nothing.md).")
        let place = try directory.folder("notes/drafts").appendingPathComponent("new.md")
        #expect(model.save(to: place) == .written)
        #expect(model.text == "See [other one.md](../other%20one.md) and [nothing](../nothing.md).")
        #expect(try contents(of: place) == model.text)
        #expect(!model.hasUnsavedChanges)
    }

    /// A window that closes on an untitled document takes the scratch folder with it, and so does
    /// quitting with one still open (the quit review asked about it); a document that was saved keeps
    /// its file, and quitting writes what saves on its own.
    @Test func closingAnUntitledDocumentRemovesItsScratch() throws {
        let (unsaved, scratch, _) = try untitledModel()
        unsaved.updateText("given up")
        unsaved.close()
        #expect(!exists(scratch.deletingLastPathComponent()))
        let (open, left, _) = try untitledModel()
        open.autosaves = true
        open.updateText("given up at the quit")
        open.prepareForTermination()
        #expect(!exists(left.deletingLastPathComponent()))
        let file = try temporaryFile("a")
        let ordinary = DocumentViewModel(fileURL: file, initialText: "a", saveDelay: .seconds(5), starts: false)
        ordinary.autosaves = true
        ordinary.updateText("b")
        ordinary.prepareForTermination()
        #expect(try contents(of: file) == "b")
        let (saved, other, _) = try untitledModel()
        saved.updateText("kept")
        let place = try directory.folder("notes").appendingPathComponent("kept.md")
        #expect(saved.save(to: place) == .written)
        saved.close()
        #expect(try contents(of: place) == "kept")
        #expect(!exists(other.deletingLastPathComponent()))
    }
}
