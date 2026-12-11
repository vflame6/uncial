import Foundation
import Testing
@testable import UncialCore

@Suite struct SharedSettingsTests {
    private let directory = TemporaryDirectory()

    /// What the app publishes is what the Quick Look extensions read: the theme, the remote-content
    /// choice, the System / Light / Dark appearance and the user's stylesheet, each time they are written.
    @Test func roundTripsEverySetting() throws {
        try SharedSettings.write(theme: .solarized, remoteContent: false, appearance: .dark, customCSS: "h1 { color: red; }\n/* é \u{0C}\u{1B} */", to: directory.url)
        #expect(SharedSettings.readTheme(from: directory.url) == .solarized)
        #expect(SharedSettings.readRemoteContent(from: directory.url) == false)
        #expect(SharedSettings.readAppearance(from: directory.url) == .dark)
        #expect(SharedSettings.readCustomCSS(from: directory.url) == "h1 { color: red; }\n/* é \u{0C}\u{1B} */")
        try SharedSettings.write(theme: .github, remoteContent: true, appearance: .light, customCSS: "", to: directory.url)
        #expect(SharedSettings.readTheme(from: directory.url) == .github)
        #expect(SharedSettings.readRemoteContent(from: directory.url) == true)
        #expect(SharedSettings.readAppearance(from: directory.url) == .light)
        #expect(SharedSettings.readCustomCSS(from: directory.url) == "")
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
        try (["theme": "neon", "appearance": "sepia"] as NSDictionary).write(to: directory.url("settings.plist"))
        #expect(SharedSettings.readTheme(from: directory.url) == nil)
        #expect(SharedSettings.readAppearance(from: directory.url) == nil)
    }

    @Test func groupIdentifierIsTeamPrefixed() {
        #expect(SharedSettings.groupIdentifier == "XWTLHG45H7.com.maksimradaev.uncial")
    }
}
