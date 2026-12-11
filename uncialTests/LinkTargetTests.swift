import Foundation
import Testing
@testable import Uncial

@Suite struct LinkTargetTests {
    /// What the status bar says of the link under the pointer: the destination as it is, a file by its
    /// path with `~` for the home folder, a place in the page by its name. No link, no text.
    @Test func saysWhereALinkLeads() {
        #expect(LinkTarget.display(nil) == nil)
        #expect(LinkTarget.display("  \n") == nil)
        #expect(LinkTarget.display("https://example.com/a%20b?c=d#e") == "https://example.com/a%20b?c=d#e")
        #expect(LinkTarget.display("mailto:me@example.com") == "mailto:me@example.com")
        #expect(LinkTarget.display("x-launch://run?cmd=1") == "x-launch://run?cmd=1")
        #expect(LinkTarget.display("file:///Users/me/notes/other%20note.md", home: "/Users/me") == "~/notes/other note.md")
        #expect(LinkTarget.display("file:///Users/me/notes/a.md#part", home: "/Users/me") == "~/notes/a.md#part")
        #expect(LinkTarget.display("file:///Users/me", home: "/Users/me") == "~")
        #expect(LinkTarget.display("file:///Users/meadow/a.md", home: "/Users/me") == "/Users/meadow/a.md")
        #expect(LinkTarget.display("file:///etc/hosts", home: "/Users/me") == "/etc/hosts")
    }

    /// A link into the page it stands on is shown as the place alone, on a page with a folder and on
    /// the blank page a document without one is loaded as.
    @Test func showsAPlaceInThePageByItsName() {
        #expect(LinkTarget.display("about:blank#part") == "#part")
        let page = URL(string: "file:///Users/me/notes/")
        #expect(LinkTarget.display("file:///Users/me/notes/#%D1%87%D0%B0%D1%81%D1%82%D1%8C", page: page) == "#часть")
        #expect(LinkTarget.display("file:///Users/me/notes/other.md#part", page: page, home: "/Users/me") == "~/notes/other.md#part")
    }

    /// The text cannot be made to read as another destination: a look-alike host arrives from WebKit
    /// in its ASCII form and stays so, and a path with a character that turns the text around (a file
    /// named to read `…exe.pdf` backwards) or a control stays in its encoded form.
    @Test func keepsWhatCouldDeceiveInItsEncodedForm() {
        #expect(LinkTarget.display("https://xn--pple-43d.com/login") == "https://xn--pple-43d.com/login")
        #expect(LinkTarget.display("file:///Users/me/invoice%E2%80%AEfdp.exe", home: "/Users/me") == "file:///Users/me/invoice%E2%80%AEfdp.exe")
        #expect(LinkTarget.display("file:///Users/me/a%0Ab.md", home: "/Users/me") == "file:///Users/me/a%0Ab.md")
        #expect(LinkTarget.display("about:blank#a%E2%80%AEb") == "#a%E2%80%AEb")
    }
}
