# Security

Uncial treats every Markdown file as untrusted. Native Mac editor with live preview and Quick Look, no scripts, no silent network.

This page says what that means: what you can count on when you open a file you did not write, how each promise is kept, where the promises end, and how to report a hole in one.

## Reporting a vulnerability

Report it privately, through GitHub: **[Report a vulnerability](https://github.com/vflame6/uncial/security/advisories/new)** (the repository's Security tab ▸ Report a vulnerability). Please do not open a public issue for something that breaks one of the promises below.

A report is easiest to act on with:

- a Markdown file, or the shortest text, that shows the problem;
- the version of Uncial (Uncial ▸ About Uncial) and of macOS;
- what happened, and which promise it breaks.

The newest release is the one that gets fixes. A fix ships as a new release, and its advisory is published with it and names whoever reported it, unless they would rather not be named.

## The promises

Opening a file means any way a file reaches Uncial: a document window in any of its four modes, a Quick Look preview (Space in Finder), a thumbnail, `uncial FILE`, a Shortcuts action, an export.

### 1. No code from the file runs

- A rendered page is shown with JavaScript off. The only scripts in a window are the app's own: scroll sync, the copy button on code, and the name of the link under the pointer.
- `<script>`, `<style>`, `<iframe>` and the other tags of GitHub's tag filter are shown as text. An event handler on a tag the filter lets through (`onerror`, `onload`) has no JavaScript to run in.
- Formulas (KaTeX), syntax highlighting (highlight.js) and most diagrams (beautiful-mermaid) are drawn before the page exists, in JavaScriptCore contexts that have no document, no network and no files. The diagram types that need a browser are drawn by mermaid.js in a hidden web view of its own, with `securityLevel: "strict"`, no base URL and every load from the web blocked.
- Quick Look's page carries a Content-Security-Policy that allows no script, and Quick Look runs none in a preview anyway.
- A page that leaves the app as an HTML export carries a Content-Security-Policy with `script-src 'none'`, and every `<meta http-equiv>` in it is disarmed, so the browser that opens it runs nothing either.

### 2. Nothing is loaded from the web without your consent

A document can name images, media and style sheets on the web. Loading one tells its server that the file was opened, when, and from which address. Uncial does not load them until you say so.

- Remote content is off by default. A window that held something back says *Remote content blocked* above the text.
- Consent is one of three things: the switch in Settings ▸ General ▸ Privacy (every document), a **trusted folder** there (the documents below it), or **Load for This Document** in the window's bar (that window, until it closes).
- Three layers hold it. The renderer renames every reference to the web on a media or resource element (`data-blocked-src` and the like), reading values the way a browser reads them. The window's web view carries a content rule list that blocks `http`, `https`, `ftp`, `ws` and `wss`. Quick Look's page, which has no rule list, carries `Content-Security-Policy: default-src 'none'`, and so does an export made with remote content off.
- Live Preview follows the same answer. When it may fetch a picture, it takes `http` and `https` only, images only, 20 MB and 30 seconds at most, and keeps no cookies.
- Quick Look cannot show a button, so a preview loads from the web only with the switch on or for a file in a trusted folder.
- The app asks the web for nothing on its own: no telemetry and no update check.

### 3. Nothing opens without a click, and a click cannot start a program

- A document cannot send its window elsewhere or open another one: a refresh, a redirect or a new-window request is cancelled.
- A click on a web or mail link opens your browser or mail app. A link to a Markdown file opens it in Uncial. Any other file or URL scheme asks first and names the app that would open it.
- A link to a program, a script, an app or an installer never opens it. Uncial offers to show the file in Finder.
- A link's text says nothing about its destination. While the pointer is over a link, the status bar names where it leads, or the window's lower left corner when the bar is hidden: a web address with its host in ASCII form, so a look-alike name shows as `xn--…`, and a file by its path.

### 4. An export carries only the document's own pictures

A document can name any picture on the disk, by an absolute path or with `..`, and show it one pixel wide. In a window that harms nothing, because the page can send it nowhere. An export is handed to other people.

- A PDF or HTML export embeds the pictures in the document's folder and in its attachments folders. Symbolic links are followed first, so a link in the folder to a picture elsewhere is elsewhere.
- When a document shows a picture from anywhere else, the export panel lists it and asks. It stays out unless you include it. Print asks the same question.
- Where nothing can ask, such pictures stay out: `uncial --export` names the ones it left out and takes `--outside-images` to include them, and the Shortcuts action has a switch, off.

## What an untrusted file may try

| The file tries to | What stops it |
|---|---|
| run a script, in the window, in a preview or in an export | Promise 1 |
| report that it was opened (a tracking pixel, a remote style sheet, a font) | Promise 2 |
| redirect the window or open a site by itself | Promise 3 |
| start a program through a link (`[notes](run.command)`) | Promise 3 |
| pass a link off as another (`[your bank](https://evil.example)`, a look-alike host, a name that reads backwards) | Promise 3: the destination is shown as it is |
| ride along in an export with a picture of yours (`<img src="/Users/you/Desktop/scan.png" width="1">`) | Promise 4 |
| exhaust the app with a huge picture, an endless response or a pathological code block | size and time budgets on remote pictures, highlighting and diagram rendering |

Out of scope: someone who already runs code as you, another app on the Mac, and what a web site does once you chose to open it.

## Claims and the tests that prove them

Each claim names the tests that prove it (`Suite/test`, in `uncialTests` and `Packages/UncialCore/Tests`). `make test` runs them, and one more test checks that every name in this table is a test that exists.

| Claim | How it is kept | Proved by |
|---|---|---|
| No script from a document runs in a window | Page JavaScript is off in the web view, and the renderer shows `<script>` as text | `WebViewTests/aDocumentsScriptNeverRuns`, `MarkdownRendererTests/filtersDangerousRawHTMLButKeepsSafeHTML` |
| An exported page runs no script in any browser | The page carries a Content-Security-Policy with `script-src 'none'`, and every `<meta http-equiv>` is disarmed | `MarkdownRendererTests/exportPageKeepsTheDocumentsScriptOff` |
| A fresh install opens a file with a remote image and sends no request | Remote content is off by default; the renderer disarms references to the web, and a content rule list blocks the loads | `RemoteContentWindowTests/aFreshInstallAsksNoServerUntilTheReaderClicksForThatDocument`, `WebViewTests/theRuleListHoldsWithoutTheRenderersPass`, `AppSettingsTests/remoteContentIsOffUntilTheReaderTurnsItOn` |
| One click loads it, for that document only | The window's bar; the choice lives with the window and is stored nowhere | `RemoteContentWindowTests/aFreshInstallAsksNoServerUntilTheReaderClicksForThatDocument`, `WebViewTests/aRemoteImageIsAskedForOnlyOnceTheReaderAllowsIt` |
| Only the folders you trust load without asking | A file is judged by where it really is, symbolic links followed | `RemoteContentWindowTests/aTrustedFolderLoadsWithoutAsking`, `TrustedFoldersTests/asksWhereAFileReallyIs` |
| A Quick Look preview sends no request | The extension goes by the app's choice, off until made, and its page carries `default-src 'none'` | `SharedSettingsTests/previewsLoadFromTheWebOnlyWhenTheAppSaysSo`, `QuickLookPageTests/offlinePolicyKeepsThePageOffTheWeb` |
| Live Preview fetches no picture either | The editor's loader goes by the same answer as the page | `ThemedTextViewInlineTests/leavesRemoteImagesAloneUnlessAllowed` |
| Diagrams are drawn without the web | The hidden view that runs mermaid.js always carries the rule list | `DiagramWebRendererTests/stageLoadsNothingFromTheWeb` |
| A document cannot send its window elsewhere | Only the app's own loads pass the navigation policy | `WebViewTests/documentNavigationIsCancelled` |
| A link cannot start a program, and other files ask first | `LinkOpener` opens web and mail links, asks for the rest, and only shows programs in Finder | `LinkOpenerTests/asksBeforeOpeningAndNeverRunsPrograms`, `LinkOpenerTests/decidesWhatAClickDoes` |
| A link shows where it goes before the click | The page and the editor report the link under the pointer; a look-alike host shows as `xn--…` | `WebViewTests/thePageReportsTheLinkUnderThePointer`, `ThemedTextViewInlineTests/thePointerOverALinkSaysWhereItLeads`, `LinkTargetTests/keepsWhatCouldDeceiveInItsEncodedForm` |
| An export carries no picture from outside the document's folder unless you include it | Only the document's own pictures are embedded, and the print view reads no file a page names | `DocumentExporterTests/anHTMLExportCarriesAnOutsidePictureOnlyWithTheReadersWord`, `DocumentExporterTests/aPDFExportCarriesAnOutsidePictureOnlyWithTheReadersWord`, `ImageInlinerTests/leavesOutsidePicturesOutOfAPageThatLeavesTheApp`, `PDFExporterTests/thePrintViewReadsNoFileThePageNames` |
| A remote picture cannot fill the memory | Images only, 20 MB and 30 seconds at most | `RemoteImageLoaderTests/stopsAtTheSizeCap`, `RemoteImageLoaderTests/refusesWhatIsNotAPicture` |

## Limits

- **The app is not sandboxed.** It reads what you can read, so that a document's pictures work wherever the document lies. The promises are kept by how Uncial is built, and no sandbox contains a bug in it or in a library it bundles. The two Quick Look extensions are sandboxed and can read only the file they preview. Hardened Runtime is on for the app and both extensions.
- **It relies on WebKit and JavaScriptCore.** Pages are shown by the system's WebKit and the bundled libraries run in the system's JavaScriptCore. A vulnerability in either is one here. Both are updated with macOS, not with Uncial.
- **The bundled libraries read untrusted text.** KaTeX, highlight.js, beautiful-mermaid and mermaid.js parse formulas, code and diagrams from the document. They get no document, network or file access (mermaid.js runs in a web process of its own), and their input and time are bounded, but a bug in one can still hang or end a render.
- **A window shows local pictures from anywhere.** A document can show any picture you can read. It cannot send it anywhere, and an export leaves it out unless you include it.
- **Consent is coarse.** Once a document may load from the web, everything it names loads, and each server sees your address. A trusted folder trusts every file below it, including one that arrives there later, so trust a folder only you write to. Downloads is not one.
- **A link you click is yours.** Uncial shows where it leads. What the site does in your browser is the browser's to contain.
- **Your own stylesheet is trusted.** Custom CSS from Settings applies to every document. What it names on the web is blocked or loaded with the documents'.
- **Releases are not notarized.** They are signed with a development certificate, so Gatekeeper asks before the first launch. The Homebrew cask pins the archive's SHA-256, and the release script checks that GitHub serves that very file.
- **Some things stay on the Mac.** Recent documents, window places, and the drawings of diagrams in documents you saved, which Quick Look shows, are kept in the app's own folders.

## Bundled libraries

Everything that parses a document, in one place. The versions are the ones the license notices in the app record; `make highlight`, `make mermaid` and `make emoji` rebuild the bundles from pinned versions.

| Library | Version | Runs in | Reads |
|---|---|---|---|
| swift-cmark (cmark-gfm) | branch `gfm` at `7898f1b` | the app and both extensions, native | the Markdown text |
| KaTeX | 0.18.7 | JavaScriptCore | formulas |
| highlight.js | 11.12.0 | JavaScriptCore | code blocks |
| highlightjs-cobol | 0.3.3 | JavaScriptCore | COBOL code blocks |
| beautiful-mermaid | 1.1.3 | JavaScriptCore | Mermaid diagrams |
| elkjs | 0.11.1 | JavaScriptCore, inside beautiful-mermaid | diagram layout |
| entities | 7.0.1 | JavaScriptCore, inside beautiful-mermaid | text in diagrams |
| mermaid | 12.0.0 | a hidden web view of the app, off the web | the diagram types beautiful-mermaid lacks |
| Lucide icons | 1.47.0 | none, they are drawings | nothing |
| gemoji | `ee6e06c` | none, it is a table of names | nothing |
