import Foundation
import Testing
@testable import UncialCore

@Suite struct SharedSettingsTests {
    private let directory = TemporaryDirectory()

    /// What the app publishes is what the Quick Look extensions read: the theme, the remote-content
    /// choice, the System / Light / Dark appearance and the user's stylesheet, each time they are written.
    @Test func roundTripsEverySetting() throws {
        let trusted = TrustedFolders(paths: ["/Users/me/Notes", "/Volumes/Work/Docs é"])
        try SharedSettings.write(theme: .solarized, remoteContent: false, appearance: .dark, customCSS: "h1 { color: red; }\n/* é \u{0C}\u{1B} */",
                                 trustedFolders: trusted, to: directory.url)
        #expect(SharedSettings.readTrustedFolders(from: directory.url) == trusted)
        #expect(SharedSettings.readTheme(from: directory.url) == .solarized)
        #expect(SharedSettings.readRemoteContent(from: directory.url) == false)
        #expect(SharedSettings.readAppearance(from: directory.url) == .dark)
        #expect(SharedSettings.readCustomCSS(from: directory.url) == "h1 { color: red; }\n/* é \u{0C}\u{1B} */")
        try SharedSettings.write(theme: .github, remoteContent: true, appearance: .light, customCSS: "", to: directory.url)
        #expect(SharedSettings.readTheme(from: directory.url) == .github)
        #expect(SharedSettings.readRemoteContent(from: directory.url) == true)
        #expect(SharedSettings.readAppearance(from: directory.url) == .light)
        #expect(SharedSettings.readCustomCSS(from: directory.url) == "")
        #expect(SharedSettings.readTrustedFolders(from: directory.url) == TrustedFolders())
    }

    /// What Quick Look goes by, which can show no button: nothing loads from the web for a preview
    /// until the app has published a setting that lets it, or the file lies in a trusted folder. A
    /// fresh install (no container, or an empty one) loads nothing.
    @Test func previewsLoadFromTheWebOnlyWhenTheAppSaysSo() throws {
        let notes = try directory.folder("notes")
        let inside = try directory.file("notes/a.md")
        let outside = try directory.file("downloads/b.md")
        let container = directory.url("group", isDirectory: true)
        #expect(!SharedSettings.loadsRemoteContent(for: inside, from: nil))
        #expect(!SharedSettings.loadsRemoteContent(for: inside, from: container))
        try SharedSettings.write(theme: .macOS, remoteContent: false, appearance: .system, customCSS: "", to: container)
        #expect(!SharedSettings.loadsRemoteContent(for: inside, from: container))
        try SharedSettings.write(theme: .macOS, remoteContent: false, appearance: .system, customCSS: "",
                                 trustedFolders: TrustedFolders().adding([notes]), to: container)
        #expect(SharedSettings.loadsRemoteContent(for: inside, from: container))
        #expect(!SharedSettings.loadsRemoteContent(for: outside, from: container))
        try SharedSettings.write(theme: .macOS, remoteContent: true, appearance: .system, customCSS: "", to: container)
        #expect(SharedSettings.loadsRemoteContent(for: outside, from: container))
    }

    @Test func createsMissingDirectory() throws {
        let nested = directory.url("nested/deeper", isDirectory: true)
        try SharedSettings.write(theme: .macOS, remoteContent: true, appearance: .system, customCSS: "", to: nested)
        #expect(SharedSettings.readTheme(from: nested) == .macOS)
    }

    /// Nothing published yet, or a value this version does not know, reads as nil: the extension
    /// falls back to its own default.
    @Test func missingOrUnknownValuesReadAsNil() throws {
        #expect(SharedSettings.readTheme(from: directory.url) == nil)
        #expect(SharedSettings.readRemoteContent(from: directory.url) == nil)
        #expect(SharedSettings.readAppearance(from: directory.url) == nil)
        #expect(SharedSettings.readCustomCSS(from: directory.url) == nil)
        #expect(SharedSettings.readTrustedFolders(from: directory.url) == nil)
        try (["theme": "neon", "appearance": "sepia"] as NSDictionary).write(to: directory.url("settings.plist"))
        #expect(SharedSettings.readTheme(from: directory.url) == nil)
        #expect(SharedSettings.readAppearance(from: directory.url) == nil)
    }

    @Test func groupIdentifierIsTeamPrefixed() {
        #expect(SharedSettings.groupIdentifier == "XWTLHG45H7.com.maksimradaev.uncial")
    }
}
