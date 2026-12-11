import Testing
@testable import UncialCore

@Suite struct FrontMatterTests {
    @Test func splitsLeadingBlock() {
        let (frontMatter, body) = FrontMatter.split("---\ntitle: X\ntags: [a]\n---\n# Hi\n")
        #expect(frontMatter == "title: X\ntags: [a]")
        #expect(body == "# Hi\n")
    }

    @Test func ignoresWithoutClosingDelimiter() {
        let text = "---\nnot front matter\n# Hi"
        let (frontMatter, body) = FrontMatter.split(text)
        #expect(frontMatter == nil)
        #expect(body == text)
    }

    @Test func ignoresWhenNotAtStart() {
        #expect(FrontMatter.split("# Hi\n---\nx: 1\n---\n").frontMatter == nil)
    }

    @Test func acceptsDotsClosingAndCRLF() {
        let (frontMatter, body) = FrontMatter.split("---\r\na: 1\r\n...\r\nBody")
        #expect(frontMatter == "a: 1")
        #expect(body == "Body")
    }

    /// A delimiter starts in the line's first column: an indented `---` is YAML (a block scalar's text,
    /// say) and does not end the block, which used to leave the rest of the YAML in the body.
    @Test func delimitersStartInTheFirstColumn() {
        let markdown = "---\nnote: |\n  ---\n  more\n---\nbody"
        let (frontMatter, body) = FrontMatter.split(markdown)
        #expect(frontMatter == "note: |\n  ---\n  more")
        #expect(body == "body")
        #expect(FrontMatter.bodyLineOffset(of: markdown) == 5)
        #expect(FrontMatter.split(" ---\nx: 1\n---\nbody").frontMatter == nil)
        #expect(FrontMatter.split("---  \nx: 1\n...\t\nbody").frontMatter == "x: 1")
    }

    @Test func stripsBOM() {
        #expect(FrontMatter.split("\u{FEFF}---\na: 1\n---\n").frontMatter == "a: 1")
    }

    /// The page shows front matter as a folded table, one row per top-level key, everything escaped;
    /// a block of nothing shows nothing.
    @Test func rendersAFoldedTableOfTheTopLevelKeys() {
        let html = FrontMatter.renderBlock("title: Notes & <drafts>\ndate: 2026-01-02\n")
        #expect(html == """
        <details class="front-matter"><summary>Front Matter</summary><table><tbody>
        <tr><th scope="row">title</th><td>Notes &amp; &lt;drafts&gt;</td></tr>
        <tr><th scope="row">date</th><td>2026-01-02</td></tr>
        </tbody></table></details>

        """)
        #expect(!html.contains("<details open") && !html.contains(" open>"))
        #expect(FrontMatter.renderBlock("  \n") == "")
        // An editor asks whether the block is the folded one.
        #expect(FrontMatter.folds("title: Notes\ndate: 2026-01-02\n") && !FrontMatter.folds("just text") && !FrontMatter.folds("  \n"))
    }

    /// Text that is no mapping of keys (prose, a list, a stray line among the keys) stays as written and
    /// in sight, the block open: a note that starts with a rule, a paragraph and a rule has no metadata
    /// to fold away.
    @Test(arguments: ["just <some> text", "- a\n- b", "title: x\nstray line", "key:value", "[a, b]"])
    func keepsWhatIsNoMappingAsWritten(_ yaml: String) {
        #expect(FrontMatter.entries(in: yaml) == nil)
        let escaped = yaml.replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
        #expect(FrontMatter.renderBlock(yaml) == "<details class=\"front-matter\" open><summary>Front Matter</summary><pre>\(escaped)</pre></details>\n")
    }

    /// What a value shows as: a scalar without its quotes and comment, a list as its items, a block
    /// scalar or a nested mapping as written with its line breaks.
    @Test(arguments: [
        ("title: \"Quoted: yes\" # said twice", [["title", "Quoted: yes"]]),
        ("title: 'It''s'", [["title", "It's"]]),
        ("title: \"a \\\"b\\\" c\"", [["title", "a \"b\" c"]]),
        ("time: 12:30\nurl: https://example.com/#top", [["time", "12:30"], ["url", "https://example.com/#top"]]),
        ("# a comment\n\ntitle: x # trailing\ndraft:", [["title", "x"], ["draft", ""]]),
        ("tags: [a, \"b, c\", 'd']\nempty: []", [["tags", "a, b, c, d"], ["empty", ""]]),
        ("tags:\n  - a\n  - \"b\"\n  # not this\n  - c # nor this", [["tags", "a, b, c"]]),
        ("tags:\n- a\n- b\ntitle: x", [["tags", "a, b"], ["title", "x"]]),
        ("summary: |\n  line one\n\n    indented\n  # kept\nnext: 1", [["summary", "line one\n\n  indented\n# kept"], ["next", "1"]]),
        ("summary: >-\n  folded\n  text", [["summary", "folded\ntext"]]),
        ("author:\n  name: X\n  # skipped\n  url: y", [["author", "name: X\nurl: y"]]),
        ("items:\n  - name: a\n    v: 1\n  - name: b", [["items", "- name: a\n  v: 1\n- name: b"]]),
        ("description: first\n  second", [["description", "first second"]]),
        ("my key: v\n\"a: b\": c", [["my key", "v"], ["a: b", "c"]]),
        ("a: 1\na: 2", [["a", "1"], ["a", "2"]]),
    ] as [(String, [[String]])])
    func readsTopLevelKeys(_ yaml: String, _ expected: [[String]]) {
        #expect(FrontMatter.entries(in: yaml)?.map { [$0.key, $0.value] } == expected)
    }

    @Test func bodyLineOffsetCountsRemovedLines() {
        #expect(FrontMatter.bodyLineOffset(of: "---\na: 1\nb: 2\n---\n# T") == 4)
        #expect(FrontMatter.bodyLineOffset(of: "# T") == 0)
        #expect(FrontMatter.bodyLineOffset(of: "\u{FEFF}---\na: 1\n...\nBody") == 3)
    }
}
