import AppIntents
import AppKit
import PDFKit
import Testing
import UncialCore
import UniformTypeIdentifiers
@testable import Uncial

/// The Shortcuts actions, run the way the Shortcuts app runs them: `perform()` on an intent with its
/// parameters set. (Running them from Shortcuts itself is tried by hand.)
@MainActor
@Suite(.serialized) struct ShortcutsActionsTests {
    private let directory = TemporaryDirectory()

    /// A note with a picture next to it.
    private func note() throws -> URL {
        try directory.file("notes/dot.gif", Data(base64Encoded: "R0lGODlhAQABAAAAACw=")!)
        return try directory.file("notes/note.md", "# Title\n\nSome *words*.\n\n![dot](dot.gif)")
    }

    private func convertFolders() -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)) ?? []
        return Set(names.filter { $0.hasPrefix("uncial-convert-") })
    }

    /// Convert Markdown makes the export's PDF of a file and names it after the file; nothing is left
    /// in the temporary folder.
    @Test func convertsAMarkdownFileToAPDF() async throws {
        let before = convertFolders()
        let intent = ConvertMarkdownIntent()
        intent.file = IntentFile(fileURL: try note())
        intent.format = .pdf
        intent.outsideImages = false
        let file = try #require(try await intent.perform().value)
        #expect(file.filename == "note.pdf" && file.type == .pdf)
        let document = try #require(PDFDocument(data: file.data))
        #expect(document.string?.contains("Some words.") == true)
        #expect(document.documentAttributes?[PDFDocumentAttribute.titleAttribute] as? String == "note")
        #expect(document.page(at: 0)?.string?.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("1") == true)
        #expect(convertFolders().subtracting(before).isEmpty)
    }

    /// The HTML page is the export's too: on its own, with the picture next to the file inlined, in the
    /// theme and with the remote-content choice of the app's settings.
    @Test func convertsToAStandaloneHTMLPageWithTheAppsSettings() async throws {
        let suites = PreferenceSuites()
        defer { suites.removeAll() }
        let settings = AppSettings(defaults: suites.make(), applyAppearance: false)
        settings.theme = .solarized
        settings.loadRemoteContent = false
        let file = try await ConvertMarkdownIntent.convert(IntentFile(fileURL: try note()), to: .html, settings: settings)
        #expect(file.filename == "note.html" && file.type == .html)
        let html = String(decoding: file.data, as: UTF8.self)
        #expect(html.contains("<title>note</title>") && html.contains("Some <em>words</em>."))
        #expect(html.contains("data-theme=\"solarized\""))
        #expect(html.contains("src=\"data:image/gif;base64,"))
        #expect(html.contains(HTMLDocument.offlinePolicy))
        settings.loadRemoteContent = true
        let open = try await ConvertMarkdownIntent.convert(IntentFile(fileURL: try note()), to: .html, settings: settings)
        #expect(String(decoding: open.data, as: UTF8.self).contains(HTMLDocument.exportPolicy))
    }

    /// A shortcut runs with nobody to ask: a picture from outside the file's folder stays out of the
    /// result unless the action's switch lets it in.
    @Test func leavesOutsidePicturesOutUnlessTheActionSaysSo() async throws {
        let suites = PreferenceSuites()
        defer { suites.removeAll() }
        let settings = AppSettings(defaults: suites.make(), applyAppearance: false)
        let secret = try directory.file("pictures/secret.gif", Data(base64Encoded: "R0lGODlhAQABAAAAACw=")!)
        let file = try directory.file("notes/outside.md", "# Title\n\n![s](\(secret.path))\n")
        let held = try await ConvertMarkdownIntent.convert(IntentFile(fileURL: file), to: .html, settings: settings)
        #expect(!String(decoding: held.data, as: UTF8.self).contains("data:image/gif;base64,"))
        let carried = try await ConvertMarkdownIntent.convert(IntentFile(fileURL: file), to: .html, settings: settings, embedsOutsideImages: true)
        #expect(String(decoding: carried.data, as: UTF8.self).contains("src=\"data:image/gif;base64,"))
    }

    /// Text that comes as data, another action's output, converts under the name it came with; a file
    /// in a legacy encoding is read as the app reads it.
    @Test func convertsTextThatHasNoFile() async throws {
        let suites = PreferenceSuites()
        defer { suites.removeAll() }
        let settings = AppSettings(defaults: suites.make(), applyAppearance: false)
        let clip = IntentFile(data: Data("# Clipped\n\nWords.".utf8), filename: "clip.markdown", type: .plainText)
        let file = try await ConvertMarkdownIntent.convert(clip, to: .html, settings: settings)
        #expect(file.filename == "clip.html")
        #expect(String(decoding: file.data, as: UTF8.self).contains("<title>clip</title>"))
        let latin = IntentFile(data: try #require("Café crème à la carte, déjà vu".data(using: .isoLatin1)), filename: "menu.md")
        let menu = try await ConvertMarkdownIntent.convert(latin, to: .html, settings: settings)
        #expect(String(decoding: menu.data, as: UTF8.self).contains("Café crème"))
    }

    /// A file that is no text gives an error that names it, not a page of garbage.
    @Test func refusesAFileThatIsNotText() async throws {
        let suites = PreferenceSuites()
        defer { suites.removeAll() }
        let settings = AppSettings(defaults: suites.make(), applyAppearance: false)
        let png = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="))
        let picture = try directory.file("picture.png", png)
        await #expect(throws: ShortcutsActionError.notText("picture.png")) {
            _ = try await ConvertMarkdownIntent.convert(IntentFile(fileURL: picture), to: .pdf, settings: settings)
        }
        let intent = ConvertMarkdownIntent()
        intent.file = IntentFile(data: png, filename: "pasted.png", type: .png)
        intent.format = .html
        await #expect(throws: ShortcutsActionError.notText("pasted.png")) {
            _ = try await intent.perform()
        }
        #expect(String(localized: ShortcutsActionError.notText("pasted.png").localizedStringResource).contains("pasted.png"))
    }

    /// Open in Uncial opens every file, in order; input without a file (data from another action) has
    /// nothing the app could open and edit.
    @Test func opensFilesInOrderAndNeedsAFile() async throws {
        let first = try directory.file("first.md", "# One")
        let second = try directory.file("second.md", "# Two")
        var opened: [URL] = []
        try await OpenInUncialIntent.open([IntentFile(fileURL: first), IntentFile(fileURL: second)]) { opened.append($0) }
        #expect(opened.map(\.lastPathComponent) == ["first.md", "second.md"])
        await #expect(throws: ShortcutsActionError.noFile("clip.md")) {
            try await OpenInUncialIntent.open([IntentFile(data: Data("# Clip".utf8), filename: "clip.md")]) { opened.append($0) }
        }
        #expect(opened.count == 2)
    }

    /// The actions' names and what starts the app in front: a conversion runs in the background.
    @Test func declaresTheActionsShortcutsLists() {
        #expect(String(localized: ConvertMarkdownIntent.title) == "Convert Markdown" && !ConvertMarkdownIntent.openAppWhenRun)
        #expect(String(localized: OpenInUncialIntent.title) == "Open in Uncial" && OpenInUncialIntent.openAppWhenRun)
        #expect(ConversionFormat.allCases == [.pdf, .html])
    }

    /// A launch in the background to run an action brings SwiftUI's Open panel up like any launch; a
    /// conversion closes it. Not a panel the user may be looking at: the app was in front since it
    /// launched, or a document is showing.
    @Test func closesTheOpenPanelOnlyAfterALaunchNobodySaw() async throws {
        // A conversion another test ran is still closing panels in this host, itself never in front.
        await LaunchOpenPanel.pending?.value
        let panel = NSOpenPanel()
        var answer: NSApplication.ModalResponse?
        panel.begin { answer = $0 }
        await eventually { panel.isVisible }
        #expect(panel.isVisible)
        #expect(!LaunchOpenPanel.dismissAfterBackgroundLaunch(wasActive: true, showsDocument: false))
        #expect(!LaunchOpenPanel.dismissAfterBackgroundLaunch(wasActive: false, showsDocument: true))
        #expect(panel.isVisible && answer == nil)
        #expect(LaunchOpenPanel.dismissAfterBackgroundLaunch(wasActive: false, showsDocument: false))
        await eventually { answer != nil }
        #expect(!panel.isVisible && answer == .cancel)
        #expect(!LaunchOpenPanel.dismissAfterBackgroundLaunch(wasActive: false, showsDocument: false))
    }
}
