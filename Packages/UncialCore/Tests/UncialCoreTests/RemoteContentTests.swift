import Testing
@testable import UncialCore

@Suite struct RemoteContentTests {
    @Test func blocksWebResourcesOnMediaElements() {
        #expect(RemoteContent.block(in: #"<img src="https://x.test/a.png" alt="a">"#) == #"<img data-blocked-src="https://x.test/a.png" alt="a">"#)
        #expect(RemoteContent.block(in: #"<IMG SRC='HTTP://x.test/a.png'>"#) == #"<IMG data-blocked-SRC='HTTP://x.test/a.png'>"#)
        #expect(RemoteContent.block(in: #"<img src=//x.test/a.png>"#) == #"<img data-blocked-src=//x.test/a.png>"#)
        #expect(RemoteContent.block(in: #"<video poster="https://x.test/p.jpg"><source src="https://x.test/v.mp4"></video>"#)
                == #"<video data-blocked-poster="https://x.test/p.jpg"><source data-blocked-src="https://x.test/v.mp4"></video>"#)
        #expect(RemoteContent.block(in: #"<object data="https://x.test/o.swf"></object><link href="https://x.test/s.css" rel="stylesheet">"#)
                == #"<object data-blocked-data="https://x.test/o.swf"></object><link data-blocked-href="https://x.test/s.css" rel="stylesheet">"#)
        #expect(RemoteContent.block(in: #"<svg><image xlink:href="https://x.test/i.svg"/><use href="https://x.test/d.svg#a"/></svg>"#)
                == #"<svg><image data-blocked-xlink:href="https://x.test/i.svg"/><use data-blocked-href="https://x.test/d.svg#a"/></svg>"#)
    }

    @Test func blocksASrcsetWithAnyWebCandidate() {
        #expect(RemoteContent.block(in: #"<img srcset="a.png 1x, https://x.test/a2.png 2x" src="a.png">"#)
                == #"<img data-blocked-srcset="a.png 1x, https://x.test/a2.png 2x" src="a.png">"#)
    }

    @Test(arguments: [
        #"<img src="a.png"><img src="data:image/png;base64,AAAA"><img src="/abs/a.png">"#,
        #"<a href="https://x.test">x</a> <a href="//x.test">y</a>"#,
        #"<p>see &lt;img src="https://x.test/a.png"&gt;</p>"#,
        #"<pre><code>&lt;link href="https://x.test"&gt;</code></pre>"#,
        #"<img src="httpbin.png">"#,
    ])
    func leavesLocalAndInlineContentAndLinks(_ html: String) {
        #expect(RemoteContent.block(in: html) == html)
    }

    @Test func disarmsStyleURLsAndMetaRefresh() {
        #expect(RemoteContent.block(in: #"<div style="background: url(https://x.test/b.png) no-repeat; color: red">"#)
                == #"<div style="background: none no-repeat; color: red">"#)
        #expect(RemoteContent.block(in: #"<div style="background:url( '//x.test/b.png' )">"#) == #"<div style="background:none">"#)
        #expect(RemoteContent.block(in: #"<div style="background: url(local.png)">"#) == #"<div style="background: url(local.png)">"#)
        #expect(RemoteContent.block(in: #"<meta http-equiv="refresh" content="0;url=https://x.test">"#)
                == #"<meta data-blocked-http-equiv="refresh" content="0;url=https://x.test">"#)
    }

    /// Each of these reached the network from Quick Look: presentational `background`, an SVG
    /// filter image, a base URL, SMIL setting an `href`, and spellings of a URL the browser accepts
    /// (character references, controls, tabs and newlines inside it, backslashes, no gap before the
    /// attribute).
    @Test(arguments: [
        (#"<table background="http://x.test/t.png"><tr><td background="https://x.test/c.png">x</td></tr></table>"#,
         #"<table data-blocked-background="http://x.test/t.png"><tr><td data-blocked-background="https://x.test/c.png">x</td></tr></table>"#),
        (#"<svg><filter id="f"><feImage href="http://x.test/f.png"/></filter></svg>"#,
         #"<svg><filter id="f"><feImage data-blocked-href="http://x.test/f.png"/></filter></svg>"#),
        (#"<base href="http://x.test/">"#, #"<base data-blocked-href="http://x.test/">"#),
        (#"<img src="&#104;ttp://x.test/e.png">"#, #"<img data-blocked-src="&#104;ttp://x.test/e.png">"#),
        (#"<img src="&#x68;ttps://x.test/h.png">"#, #"<img data-blocked-src="&#x68;ttps://x.test/h.png">"#),
        (#"<img src="https&colon;//x.test/n.png">"#, #"<img data-blocked-src="https&colon;//x.test/n.png">"#),
        (#"<img/src="http://x.test/s.png">"#, #"<img/data-blocked-src="http://x.test/s.png">"#),
        (#"<img alt="a"src="http://x.test/g.png">"#, #"<img alt="a"data-blocked-src="http://x.test/g.png">"#),
        (#"<img src="&#1;http://x.test/c.png">"#, #"<img data-blocked-src="&#1;http://x.test/c.png">"#),
        (#"<img src="ht&#9;tp://x.test/t.png">"#, #"<img data-blocked-src="ht&#9;tp://x.test/t.png">"#),
        ("<img src=\"ht\ntp://x.test/l.png\">", "<img data-blocked-src=\"ht\ntp://x.test/l.png\">"),
        (#"<img src="\\x.test/b.png">"#, #"<img data-blocked-src="\\x.test/b.png">"#),
        (#"<svg><image><set attributeName="href" to="http://x.test/set.png"/></image></svg>"#,
         #"<svg><image><set attributeName="href" data-blocked-to="http://x.test/set.png"/></image></svg>"#),
        (#"<svg><image><animate attributeName="href" values="a.png;http://x.test/v.png"/></image></svg>"#,
         #"<svg><image><animate attributeName="href" data-blocked-values="a.png;http://x.test/v.png"/></image></svg>"#),
        (#"<meta/http-equiv="refresh" content="0;url=https://x.test">"#, #"<meta/data-blocked-http-equiv="refresh" content="0;url=https://x.test">"#),
    ])
    func blocksTheSpellingsBrowsersAccept(_ html: String, _ blocked: String) {
        #expect(RemoteContent.block(in: html) == blocked)
    }

    /// A style whose web URL hides behind a CSS escape, a character reference or `image-set()`'s
    /// plain strings loses the whole attribute.
    @Test(arguments: [
        (#"<div style="background-image: image-set('http://x.test/i.png' 1x)">"#,
         #"<div data-blocked-style="background-image: image-set('http://x.test/i.png' 1x)">"#),
        (#"<div style="background: url(ht\74p://x.test/e.png)">"#, #"<div data-blocked-style="background: url(ht\74p://x.test/e.png)">"#),
        (#"<div style="background: url(&#104;ttp://x.test/r.png)">"#, #"<div data-blocked-style="background: url(&#104;ttp://x.test/r.png)">"#),
        (#"<div style="background: url(local.png); color: red">"#, #"<div style="background: url(local.png); color: red">"#),
    ])
    func blocksWebURLsHiddenInStyles(_ html: String, _ blocked: String) {
        #expect(RemoteContent.block(in: html) == blocked)
    }

    /// Quick Look has no content rule list: with remote content off its page carries a policy that
    /// allows no load from the web at all, whatever the HTML says, and with it on one that still lets
    /// no script of the document run. The window's page has the web view's own settings instead.
    @Test func quickLooksPageCarriesAContentSecurityPolicy() {
        let renderer = MarkdownRenderer()
        let offline = renderer.renderDocument("# T", title: "t")
        #expect(offline.contains(#"<meta http-equiv="Content-Security-Policy" content="\#(HTMLDocument.offlinePolicy)">"#))
        #expect(HTMLDocument.offlinePolicy.contains("default-src 'none'") && HTMLDocument.offlinePolicy.contains("base-uri 'none'"))
        let online = renderer.renderDocument("# T", title: "t", remoteContent: true)
        #expect(online.contains(#"<meta http-equiv="Content-Security-Policy" content="\#(HTMLDocument.exportPolicy)">"#))
        #expect(HTMLDocument.exportPolicy.contains("script-src 'none'"))
        #expect(!HTMLDocument.wrap(body: "", title: "t").contains("Content-Security-Policy"))
    }

    @Test func rendererAppliesItUnlessAllowed() {
        let renderer = MarkdownRenderer()
        let markdown = "![a](https://x.test/a.png) [l](https://x.test)"
        let blocked = renderer.renderBody(markdown)
        #expect(blocked.contains(#"<img data-blocked-src="https://x.test/a.png" alt="a" />"#))
        #expect(blocked.contains(#"<a href="https://x.test">l</a>"#))
        #expect(renderer.renderBody(markdown, remoteContent: true).contains(#"<img src="https://x.test/a.png" alt="a" />"#))
        #expect(renderer.renderDocument(markdown, title: "t", remoteContent: true).contains(#"<img src="https://x.test/a.png""#))
        #expect(renderer.renderDocument(markdown, title: "t").contains("data-blocked-src"))
    }

    /// The window says that remote content was blocked when the count is above zero: every renamed
    /// attribute and every style that named the web counts, links and local files do not, and neither
    /// does a refresh, which loads nothing.
    @Test func countsWhatItDisarms() {
        #expect(RemoteContent.blocking(in: "plain text").count == 0)
        #expect(RemoteContent.blocking(in: #"<img src="a.png"><a href="https://x.test">l</a><img src="data:image/png;base64,AAAA">"#).count == 0)
        #expect(RemoteContent.blocking(in: #"<img src="https://x.test/a.png">"#).count == 1)
        #expect(RemoteContent.blocking(in: #"<img src="https://x.test/a.png" srcset="https://x.test/b.png 2x"><video poster="//x.test/p.jpg"></video>"#).count == 3)
        let styles = #"<div style="background: url(https://x.test/b.png)"></div><div style="background: url(ht\74p://x.test/e.png)"></div><div style="color: red"></div>"#
        #expect(RemoteContent.blocking(in: styles).count == 2)
        #expect(RemoteContent.blocking(in: #"<meta http-equiv="refresh" content="0;url=https://x.test">"#).count == 0)
        let blocked = RemoteContent.blocking(in: #"<img src="https://x.test/a.png">"#)
        #expect(blocked.html == RemoteContent.block(in: #"<img src="https://x.test/a.png">"#))
    }

    /// The renderer hands the count on with the page, and it is zero for a page that may load.
    @Test func rendererReportsWhatItBlocked() {
        let renderer = MarkdownRenderer()
        let markdown = "![a](https://x.test/a.png) ![b](https://x.test/b.png) [l](https://x.test) ![c](local.png)"
        #expect(renderer.render(markdown).blockedRemoteReferences == 2)
        #expect(renderer.render(markdown, remoteContent: true).blockedRemoteReferences == 0)
        #expect(renderer.render("# Nothing remote").blockedRemoteReferences == 0)
        #expect(renderer.render(markdown).html == renderer.renderBody(markdown))
    }

    /// A page leaving the app keeps its resources, but a refresh (or a cookie or policy header) loses
    /// its power: browsers obey what the app's web view never does.
    @Test func disarmsMetaEquivAlone() {
        #expect(RemoteContent.disarmMetaEquiv(in: #"<meta http-equiv="refresh" content="0;url=https://x.test"><img src="https://x.test/a.png">"#)
                == #"<meta data-blocked-http-equiv="refresh" content="0;url=https://x.test"><img src="https://x.test/a.png">"#)
        #expect(RemoteContent.disarmMetaEquiv(in: #"<META/HTTP-EQUIV='Set-Cookie' content="a=b">"#)
                == #"<META/data-blocked-http-equiv='Set-Cookie' content="a=b">"#)
        #expect(RemoteContent.disarmMetaEquiv(in: "<p>http-equiv</p>") == "<p>http-equiv</p>")
    }

    /// The tag ends where a browser ends it, not at the first `>`: a `>` inside a quoted value, or a quote
    /// inside an unquoted one, hid the `http-equiv` after it from a `[^>]*` pattern, and the exported page
    /// redirected its reader.
    @Test func disarmsMetaEquivWhateverTheValuesBeforeItHold() {
        #expect(RemoteContent.disarmMetaEquiv(in: #"<meta content="0;url=https://x.test/#>" http-equiv="refresh">"#)
                == #"<meta content="0;url=https://x.test/#>" data-blocked-http-equiv="refresh">"#)
        #expect(RemoteContent.disarmMetaEquiv(in: #"<meta content='a>b' http-equiv=refresh>"#)
                == #"<meta content='a>b' data-blocked-http-equiv=refresh>"#)
        #expect(RemoteContent.disarmMetaEquiv(in: #"<meta content=a"b http-equiv=refresh>"#)
                == #"<meta content=a"b data-blocked-http-equiv=refresh>"#)
        #expect(RemoteContent.disarmMetaEquiv(in: "<meta\nname=x\thttp-equiv =refresh/>")
                == "<meta\nname=x\tdata-blocked-http-equiv =refresh/>")
        // Text and code that merely mention the attribute stay as written.
        let prose = #"<meta charset="utf-8"><p>set http-equiv="refresh"</p><pre><code>&lt;meta http-equiv="refresh"&gt;</code></pre>"#
        #expect(RemoteContent.disarmMetaEquiv(in: prose) == prose)
    }
}
