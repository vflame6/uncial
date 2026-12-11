![Uncial Social Preview](static/uncial-social-preview.png)

<p align="center">
<a href="https://github.com/vflame6/uncial/releases"><img src="https://img.shields.io/github/release/vflame6/uncial"></a>
<a href="https://github.com/vflame6/uncial/blob/main/LICENSE"><img src="https://img.shields.io/github/license/vflame6/uncial"></a>
<a href="https://github.com/vflame6/uncial/issues"><img src="https://img.shields.io/badge/contributions-welcome-brightgreen.svg?style=flat"></a>
<a href="https://t.me/vflame6"><img src="https://img.shields.io/badge/Follow-@vflame6-33a3e1?style=flat&logo=telegram"></a>
</p>

<p align="center">
  <a href="#features">Features</a> •
  <a href="#installation">Install</a> •
  <a href="#quick-look">Quick Look</a> •
  <a href="#usage">Usage</a> •
  <a href="#security">Security</a> •
  <a href="https://github.com/vflame6/uncial/wiki">Wiki</a>
</p>

Created by Maksim Radaev/[@vflame6](https://github.com/vflame6)

---

**Uncial treats every Markdown file as untrusted.** Native Mac editor with live preview and Quick Look, no scripts, no silent network.

`Uncial` renders Markdown files and edits them in place. It supports GitHub-flavored Markdown with math and diagrams and previews files in Finder with Quick Look. A file from anywhere is safe to open: nothing in it runs, nothing is loaded from the web until you say so, and nothing opens without a click. [Security](#security) says how, and where that ends.

![Uncial Demo](static/uncial_demo.png)

---

## Features

- **GitHub-flavored Markdown** - tables, task lists, footnotes, raw HTML, LaTeX math, Mermaid diagrams and emoji shortcodes
- **Four modes per window** - Read Only, Live Preview, Split View and Raw Editor
- **Live Preview that looks like the page** - the same column, fonts and spacing, with the Markdown shown only where the caret is
- **Quick Look** - rendered previews and thumbnails for Markdown files in Finder
- **Safe to open** - no script from a document runs, nothing loads from the web until you allow it, a link shows where it goes before you click, and an export carries only the document's own pictures
- **Syntax highlighting** - about 50 languages, in the page, in Quick Look and in the editor, with a copy button on code blocks
- **Three themes** - macOS, GitHub and Solarized, each light and dark, and your own CSS on top
- **Markdown-aware editor** - formatting commands, auto-closing pairs, list and quote continuation, find and replace, scroll sync
- **Outline** - the document's headings beside the panes; a click goes to one
- **Live reload** - re-renders when the file changes on disk, scroll position kept
- **Export and print** - a PDF with page numbers, a single HTML file that carries its pictures and styles, or the same pages on paper
- **Terminal command** - `uncial notes.md` opens the note, and creates it first if it does not exist; it also reads standard input, waits as your `$EDITOR` and exports without a window
- **Shortcuts actions** - Convert Markdown and Open in Uncial in the Shortcuts app
- **Obsidian-style callouts** - `[!note]`, `[!tip]`, `[!warning]` and the other default types
- **Front matter** - YAML front matter folds into a table of its keys above the text
- **Attachments** - paste or drop files and pictures; images are also found in an `attachments` folder

Learn more about each feature here: https://github.com/vflame6/uncial/wiki

## Installation

Uncial needs macOS 14 Sonoma or later.

Homebrew:

```sh
brew tap vflame6/uncial https://github.com/vflame6/uncial
brew trust vflame6/uncial
brew install --cask uncial
```

From source, with Xcode 26:

```sh
git clone https://github.com/vflame6/uncial.git
cd uncial
make install
```

Learn about ad hoc signing and the `uncial` command here: https://github.com/vflame6/uncial/wiki/Install

### Quick Look

Select a `.md` file in Finder and press Space to see it rendered. If you still see plain text, enable **Uncial Quick Look** and **Uncial Thumbnails** in System Settings ▸ General ▸ Login Items & Extensions ▸ Quick Look. Learn more here: https://github.com/vflame6/uncial/wiki/Install#enabling-the-quick-look-extensions

## Usage

Right-click a Markdown file ▸ Open With ▸ Uncial, drop it on the Dock icon, or run `uncial README.md`. Besides `.md` and `.markdown` files, Uncial opens `.mdx`, `.qmd` and `.rmd` as Markdown. File ▸ New (⌘N) opens an untitled document; its first save asks where it goes.

Every document window has a mode:

| Mode | Shows | Shortcut |
|---|---|---|
| Read Only | The rendered document | ⌥⌘1 |
| Live Preview | One editor with the Markdown rendered in place | ⌥⌘2 |
| Split View | Markdown source on the left, rendered document on the right | ⌥⌘3 |
| Raw Editor | Markdown source only | ⌥⌘4 |

⇧⌘E cycles through the four, ⌘S saves, ⌥⌘E exports to PDF or HTML and ⌘P prints the pages the PDF has. An export embeds the pictures in the document's folder and its attachments folders; pictures from anywhere else are listed in the panel and stay out unless you include them.

⇧⌘O (View ▸ Show Outline, or the button in the toolbar) shows the outline: the document's headings in a column beside the panes, in every mode. A click on a heading scrolls the panes to it, and the heading you are reading is marked.

Learn more about editing, saving and export here: https://github.com/vflame6/uncial/wiki/Usage

### Live Preview

Live Preview is the rendered page with a caret in it. Away from the caret the text is set as the page sets it: the same column, fonts, sizes, spacing and colors, so a paragraph wraps at the same words in both and stays where it is when you switch modes (Settings ▸ Editor ▸ *Limit line width to a readable column*, on by default). The caret's line shows its Markdown, and so does the whole block when the caret is in a table, a code block, a callout or the front matter.

- Images, tables, formulas, Mermaid diagrams and the folded front matter are drawn in place, and so are emoji (`:tada:`) and the numbers of footnotes.
- A bare URL is a link. A click on a rendered link follows it, and a link into the document (`#heading`, a footnote's number) scrolls there. ⌥-click puts the caret into the link's text instead. While the pointer is over a link, the window names where it leads.
- Pictures from the web are fetched only when the document may load remote content (see [Security](#security)).
- Footnotes written at the end of the document, where the page sets them, look as they do there: numbered, small, under a rule. A footnote written anywhere else is hidden where it stands, as are link reference definitions and footnotes nothing refers to, until the caret is on its line; a click on its number in the text takes the caret there.
- With *Show line numbers*, the numbers stand in the page's own gutter.
- A line of code longer than the column is cut at the edge of its box, as on the page; with the caret in the block it wraps and shows whole.

What the page does on a click or a scroll is not there: nothing folds open, and code and tables do not scroll sideways. Raw HTML blocks beyond inline tags and alignment show as their text, and Live Preview does not read custom CSS.

### Formatting

The Format menu works on the selection, or on the caret's word or line, in every mode that has an editor:

| Command | Shortcut |
|---|---|
| Bold | ⌘B |
| Italic | ⌘I |
| Strikethrough | ⇧⌘X |
| Inline Code | ⇧⌘C |
| Link | ⌘K |
| Increase / Decrease Heading Level | ⌥⌘] / ⌥⌘[ |
| Bulleted List | ⇧⌘7 |
| Numbered List | ⇧⌘9 |
| Task List | ⇧⌘L |
| Mark as Done | ⇧⌘U |
| Indent / Outdent | ⌘] / ⌘[ |
| Move Line Up / Down | ⌃⌘↑ / ⌃⌘↓ |

The styles, the link and the list commands are toggles: the same command takes its markers off again. Every command is one undo step. Pasting a URL over selected text makes the text a link to it. Settings ▸ Shortcuts lists every shortcut of the app.

### The rendered page

- YAML front matter folds into a **Front Matter** block above the text: a table of its keys, or the text as written when it is no list of keys.
- GitHub's emoji shortcodes become emoji: `:tada:` is 🎉. Code and formulas are left alone.
- A code block in the app has a copy button, which shows when the pointer is over the block.
- Settings ▸ General ▸ *Custom CSS* adds your own rules after the theme's, in windows, exports and Quick Look.
- While the pointer is over a link, the status bar names its destination (View ▸ Show Status Bar), or the window's lower left corner when the bar is hidden. A link's text can say anything; this is where a click goes.

### Command line

The `uncial` command lives inside the app. Homebrew links it; for a copy built from source, Settings ▸ General ▸ Command Line installs it.

```sh
uncial notes.md                             # open the note, creating it if it does not exist
pbpaste | uncial -                          # open standard input as a temporary note
uncial --mode split --line 42 notes.md      # open in a mode (read, live, split or raw), at a line
uncial --wait notes.md                      # return when the note's window is closed
uncial --export pdf notes.md                # write notes.pdf next to the note, without a window
uncial --export html -o page.html notes.md  # or to a file of your choice
uncial --export pdf --outside-images notes.md  # embed pictures from outside the note's folder too
```

Without `--outside-images` an export leaves out pictures that lie outside the note's folder and its attachments folders, and names them on standard error.

With `--wait` (`-w`) Uncial is an editor for other tools:

```sh
git config --global core.editor "uncial --wait"
```

### Shortcuts

The Shortcuts app has two Uncial actions. **Convert Markdown** turns a Markdown file into a PDF with page numbers or a single HTML page, in the theme chosen in Settings and without opening a window; pictures from outside the file's folder go along only when the action's switch says so. **Open in Uncial** opens files in the app, each in its own window.

## Security

Uncial treats every Markdown file as untrusted: a download, a cloned repository, an attachment. Opening or previewing one runs no code from it, sends nothing to the web without your word, and opens nothing you did not click. Uncial is written by a penetration tester ([@vflame6](https://github.com/vflame6)), and its defaults are the ones a tester sets before opening a file from someone else.

[SECURITY.md](SECURITY.md) has the promises in full, their limits, the bundled libraries, and how to report a vulnerability privately.

### Web content

A document can name images, media and style sheets on the web, and loading one tells its server that the file was opened, when, and from which address. Uncial does not load them until you say so:

- A window that held something back says *Remote content blocked* above the text. **Load for This Document** loads it for that window alone.
- Settings ▸ General ▸ Privacy has the switch for every document, *Load images and other files from the web* (off), and **Trusted folders**, whose documents load without asking.
- Quick Look cannot show a button: a preview loads from the web only with the switch on, or for a file in a trusted folder.

Links are yours to follow. A click opens a web link in your browser; any other file or URL scheme asks first, and a program never opens from a link.

### Claims

Each claim names the tests that prove it (`Suite/test`, in `uncialTests` and `Packages/UncialCore/Tests`); `make test` runs them, and one more test checks that every name in this table is a test that exists.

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

## Development

`make test` runs the package's tests and the app's. The app hosts its own tests and stays out of the way while it does: no Dock icon, no window to see, and it does not take the keyboard. `TEST_RUNNER_UNCIAL_TESTS_VISIBLE=1 make test` shows the windows. `make emoji` rebuilds the emoji table from GitHub's gemoji list.

Learn about the make targets, releases and the project structure here: https://github.com/vflame6/uncial/wiki/Development

## Contributing

Feel free to open an issue if something does not work, or if you have any ideas to improve the application.

### Translations

The interface is in English only so far. Its texts are in a String Catalog, `uncial/Localizable.xcstrings`: open the project in Xcode, select the catalog, add your language with the + button, translate, and open a pull request.
