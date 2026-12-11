import Foundation
import Testing
@testable import UncialCore

@Suite struct EmojiShortcodesTests {
    /// The table is gemoji's: every name maps to an emoji, sequences of several code points included,
    /// and names GitHub draws as pictures of its own (`:octocat:`) are not in it.
    @Test func knowsGitHubsShortcodes() {
        #expect(EmojiShortcodes.count > 1800)
        #expect(EmojiShortcodes.emoji(for: "smile") == "😄")
        #expect(EmojiShortcodes.emoji(for: "+1") == "👍")
        #expect(EmojiShortcodes.emoji(for: "-1") == "👎")
        #expect(EmojiShortcodes.emoji(for: "e-mail") == "📧")
        #expect(EmojiShortcodes.emoji(for: "us") == "🇺🇸")
        #expect(EmojiShortcodes.emoji(for: "hash") == "#️⃣")
        #expect(EmojiShortcodes.emoji(for: "family_man_woman_girl_boy") == "👨‍👩‍👧‍👦")
        #expect(EmojiShortcodes.emoji(for: "octocat") == nil)
        #expect(EmojiShortcodes.emoji(for: "Smile") == nil)
        #expect(EmojiShortcodes.emoji(for: "") == nil)
    }

    /// `:name:` in the page's text becomes the emoji; a name the table lacks stays as written, and its
    /// closing colon may open the next shortcode.
    @Test(arguments: [
        ("<p>Done :tada:</p>", "<p>Done 🎉</p>"),
        ("<p>:+1::-1:</p>", "<p>👍👎</p>"),
        ("<p>:nope: and :smile</p>", "<p>:nope: and :smile</p>"),
        ("<p>:nope:smile:</p>", "<p>:nope😄</p>"),
        ("<p>10:30:45 and a::b</p>", "<p>10:30:45 and a::b</p>"),
        ("<li>:white_check_mark: <em>:x:</em></li>", "<li>✅ <em>❌</em></li>"),
        ("<p>:Smile: :smile :</p>", "<p>:Smile: :smile :</p>"),
        ("<p>&#58;smile&#58; &amp;:smile:</p>", "<p>&#58;smile&#58; &amp;😄</p>"),
        (":tada:", "🎉"),
        ("no colon here", "no colon here"),
    ] as [(String, String)])
    func replacesShortcodesInText(_ html: String, _ expected: String) {
        #expect(EmojiShortcodes.render(html) == expected)
    }

    /// Code, formulas, drawings and raw-text elements keep their text, and so does every attribute:
    /// a title, an alt text or a link with `:name:` in it is not the page's text.
    @Test(arguments: [
        "<pre><code>:tada: <span class=\"hljs-string\">:smile:</span></code></pre>",
        "<p><code>:tada:</code></p>",
        "<math><mi>a</mi><mo>:</mo><mi>b</mi><mo>:</mo><annotation>a:x:b</annotation></math>",
        "<svg viewBox=\"0 0 1 1\"><text>:tada:</text></svg>",
        "<script>var a = ':tada:';</script>",
        "<style>a:hover::after { content: ':x:'; }</style>",
        "<textarea>:tada: <b>:smile:</b></textarea>",
        "<a href=\"x:tada:y\" title=\":tada:\">link</a>",
        "<img alt=':tada: > :smile:' src=x>",
        "<p title=it's>a</p><pre>:tada:</pre><p title='>:tada:'>b</p>",
        "<!-- :tada: --><p>a</p>",
        "<PRE>:tada:</PRE>",
    ])
    func leavesCodeAndAttributesAlone(_ html: String) {
        #expect(EmojiShortcodes.render(html) == html)
    }

    /// Text goes on being replaced after the protected element closes, also a nested one.
    @Test func resumesAfterCodeCloses() {
        #expect(EmojiShortcodes.render("<p><code>:x:</code> :x:</p><pre><code>:x:</code>\n</pre><p>:x:</p>")
            == "<p><code>:x:</code> ❌</p><pre><code>:x:</code>\n</pre><p>❌</p>")
        #expect(EmojiShortcodes.render("<svg><svg/><text>:x:</text></svg>:x:") == "<svg><svg/><text>:x:</text></svg>❌")
        #expect(EmojiShortcodes.render("a < b :x: <3") == "a < b ❌ <3")
    }

    /// The editor's view of the same rule: where the known shortcodes of a plain text are, in UTF-16.
    @Test func findsShortcodesInPlainText() {
        let text = "é :tada: :nope: 😀:+1::x" as NSString
        let matches = EmojiShortcodes.matches(in: text)
        #expect(matches.map(\.name) == ["tada", "+1"])
        #expect(matches.map(\.emoji) == ["🎉", "👍"])
        #expect(matches.map { text.substring(with: $0.range) } == [":tada:", ":+1:"])
        #expect(EmojiShortcodes.matches(in: text, range: NSRange(location: 9, length: text.length - 9)).map(\.name) == ["+1"])
        #expect(EmojiShortcodes.matches(in: "" as NSString).isEmpty)
    }
}
