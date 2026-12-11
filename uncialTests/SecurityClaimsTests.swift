import Foundation
import Testing
@testable import Uncial

/// What the repository says about untrusted files, held to what it has: SECURITY.md's table of claims
/// names tests, and each of them is a test that exists; it lists the bundled libraries at the versions
/// their notices record. (The table stood in the README until the owner moved the README's details
/// out, 2026-12-11; it stays in the repository, where this test can read it, and not in the wiki.)
@Suite struct SecurityClaimsTests {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    }

    private func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The cells of every row of the Markdown table in `document` whose header row starts with `header`.
    private func rows(ofTableStarting header: String, in document: String) -> [[String]] {
        let lines = document.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix(header) }) else { return [] }
        return lines[(start + 2)...].prefix { $0.hasPrefix("|") }.map { line in
            line.split(separator: "|", omittingEmptySubsequences: false).dropFirst().dropLast().map { $0.trimmingCharacters(in: .whitespaces) }
        }
    }

    /// The source of every test file of the app and of the package.
    private func testSources() throws -> [String] {
        try ["uncialTests", "Packages/UncialCore/Tests/UncialCoreTests"].flatMap { folder -> [String] in
            let directory = root.appendingPathComponent(folder)
            return try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasSuffix(".swift") }
                .map { try String(contentsOf: directory.appendingPathComponent($0), encoding: .utf8) }
        }
    }

    /// Every claim SECURITY.md makes about a file from somewhere else says how it is kept and names at
    /// least one test as `Suite/test`, and every test it names is there: a suite of that name with a
    /// test function of that name. A claim without a test, or a test that was renamed away, fails here.
    @Test func everyClaimNamesTestsThatExist() throws {
        let claims = rows(ofTableStarting: "| Claim |", in: try text("SECURITY.md"))
        #expect(claims.count >= 10, "SECURITY.md's table of claims is gone or short: \(claims.count) rows")
        let sources = try testSources()
        let reference = try NSRegularExpression(pattern: #"`([A-Za-z0-9_]+)/([A-Za-z0-9_]+)`"#)
        for claim in claims {
            #expect(claim.count == 3, "a row of the claims table has \(claim.count) cells: \(claim)")
            guard claim.count == 3 else { continue }
            #expect(!claim[0].isEmpty && !claim[1].isEmpty, "a claim or its mechanism is blank: \(claim)")
            let cell = claim[2] as NSString
            let named = reference.matches(in: claim[2], range: NSRange(location: 0, length: cell.length)).map {
                (suite: cell.substring(with: $0.range(at: 1)), test: cell.substring(with: $0.range(at: 2)))
            }
            #expect(!named.isEmpty, "“\(claim[0])” names no test")
            for (suite, test) in named {
                let exists = sources.contains { source in
                    (source.contains("struct \(suite) ") || source.contains("class \(suite) ")) && source.contains("func \(test)(")
                }
                #expect(exists, "“\(claim[0])” names \(suite)/\(test), which is no test")
            }
        }
    }

    /// The one line that says what Uncial is stands in the README and at the top of SECURITY.md, and the
    /// README points at SECURITY.md, which says how to report a vulnerability in private.
    @Test func theClaimIsStatedAndReportingIsPrivate() throws {
        let line = "Uncial treats every Markdown file as untrusted."
        let readme = try text("README.md")
        let security = try text("SECURITY.md")
        #expect(readme.contains("**\(line)** Native Mac editor with live preview and Quick Look, no scripts, no silent network."))
        #expect(security.contains("\(line) Native Mac editor with live preview and Quick Look, no scripts, no silent network."))
        #expect(readme.contains("[SECURITY.md](SECURITY.md)"))
        #expect(security.contains("https://github.com/vflame6/uncial/security/advisories/new"))
        for promise in ["No code from the file runs", "Nothing is loaded from the web without your consent", "Nothing opens without a click", "not sandboxed", "WebKit and JavaScriptCore"] {
            #expect(security.contains(promise), "SECURITY.md no longer says “\(promise)”")
        }
    }

    /// SECURITY.md lists what parses a document, each at the version its license notice, its source or
    /// the resolved package records: a library updated in one place and not the other fails here.
    @Test func bundledLibrariesAreListedAtTheirVersions() throws {
        let listed = Dictionary(uniqueKeysWithValues: rows(ofTableStarting: "| Library |", in: try text("SECURITY.md")).compactMap { row in
            row.count >= 2 ? (row[0], row[1]) : nil
        })
        let resources = "Packages/UncialCore/Sources/UncialCore/Resources/"
        // Where each library's version is recorded, and how it is written there.
        let records: [(library: String, file: String, written: (String) -> String)] = [
            ("KaTeX", resources + "KATEX-LICENSE", { "KaTeX \($0) " }),
            ("highlight.js", resources + "HIGHLIGHT-LICENSE", { "highlight.js \($0) " }),
            ("highlightjs-cobol", resources + "HIGHLIGHT-LICENSE", { "highlightjs-cobol \($0) " }),
            ("beautiful-mermaid", resources + "BEAUTIFUL-MERMAID-LICENSE", { "beautiful-mermaid \($0) " }),
            ("elkjs", resources + "BEAUTIFUL-MERMAID-LICENSE", { "elkjs \($0) " }),
            ("entities", resources + "BEAUTIFUL-MERMAID-LICENSE", { "entities \($0);" }),
            ("mermaid", "uncial/Resources/MERMAID-LICENSE", { "mermaid \($0) " }),
            ("Lucide icons", "Packages/UncialCore/Sources/UncialCore/CalloutIcons.swift", { "Lucide \($0) icons" }),
        ]
        #expect(listed.count == records.count + 2, "SECURITY.md lists \(listed.keys.sorted()), the test knows \(records.map(\.library)) and two by commit")
        for record in records {
            let version = try #require(listed[record.library], "SECURITY.md does not list \(record.library)")
            #expect(try text(record.file).contains(record.written(version)), "\(record.file) does not record \(record.library) \(version)")
        }
        // Two are pinned by commit: the table shows the first seven digits in backticks.
        func commit(_ cell: String?) -> String {
            (cell ?? "").components(separatedBy: "`").dropFirst().first { $0.count == 7 } ?? "none"
        }
        #expect(try text("Packages/UncialCore/Package.resolved").contains("\"revision\" : \"\(commit(listed["swift-cmark (cmark-gfm)"]))"))
        #expect(try text("uncial.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved").contains("\"revision\" : \"\(commit(listed["swift-cmark (cmark-gfm)"]))"))
        #expect(try text(resources + "GEMOJI-LICENSE").contains("db/emoji.json at \(commit(listed["gemoji"]))"))
    }
}
