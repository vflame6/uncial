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
  <a href="https://github.com/vflame6/uncial/wiki">Wiki</a>
</p>

Created by Maksim Radaev/[@vflame6](https://github.com/vflame6)

---

`Uncial` renders Markdown files and edits them in place. It supports GitHub-flavored Markdown with math and diagrams, previews files in Finder with Quick Look, and never runs a script from the document.

![Uncial Demo](static/uncial_demo.png)

---

## Features

- **GitHub-flavored Markdown** - tables, task lists, footnotes, raw HTML, LaTeX math, Mermaid diagrams and emoji shortcodes
- **Four modes per window** - Read Only, Live Preview, Split View and Raw Editor
- **Live Preview that looks like the page** - the same column, fonts and spacing, with the Markdown shown only where the caret is
- **Quick Look** - rendered previews and thumbnails for Markdown files in Finder
- **No script runs** - pages render without running any script, and loading from the web can be turned off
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

⇧⌘E cycles through the four, ⌘S saves, ⌥⌘E exports to PDF or HTML and ⌘P prints the pages the PDF has.

⇧⌘O (View ▸ Show Outline, or the button in the toolbar) shows the outline: the document's headings in a column beside the panes, in every mode. A click on a heading scrolls the panes to it, and the heading you are reading is marked.

Learn more about editing, saving and export here: https://github.com/vflame6/uncial/wiki/Usage

### Live Preview

Live Preview is the rendered page with a caret in it. Away from the caret the text is set as the page sets it: the same column, fonts, sizes, spacing and colors, so a paragraph wraps at the same words in both and stays where it is when you switch modes (Settings ▸ Editor ▸ *Limit line width to a readable column*, on by default). The caret's line shows its Markdown, and so does the whole block when the caret is in a table, a code block, a callout or the front matter.

- Images, tables, formulas, Mermaid diagrams and the folded front matter are drawn in place, and so are emoji (`:tada:`) and the numbers of footnotes.
- A bare URL is a link. A click on a rendered link follows it, and a link into the document (`#heading`, a footnote's number) scrolls there. ⌥-click puts the caret into the link's text instead.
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

### Command line

The `uncial` command lives inside the app. Homebrew links it; for a copy built from source, Settings ▸ General ▸ Command Line installs it.

```sh
uncial notes.md                             # open the note, creating it if it does not exist
pbpaste | uncial -                          # open standard input as a temporary note
uncial --mode split --line 42 notes.md      # open in a mode (read, live, split or raw), at a line
uncial --wait notes.md                      # return when the note's window is closed
uncial --export pdf notes.md                # write notes.pdf next to the note, without a window
uncial --export html -o page.html notes.md  # or to a file of your choice
```

With `--wait` (`-w`) Uncial is an editor for other tools:

```sh
git config --global core.editor "uncial --wait"
```

### Shortcuts

The Shortcuts app has two Uncial actions. **Convert Markdown** turns a Markdown file into a PDF with page numbers or a single HTML page, in the theme chosen in Settings and without opening a window. **Open in Uncial** opens files in the app, each in its own window.

## Development

`make test` runs the package's tests and the app's. The app hosts its own tests and stays out of the way while it does: no Dock icon, no window to see, and it does not take the keyboard. `TEST_RUNNER_UNCIAL_TESTS_VISIBLE=1 make test` shows the windows. `make emoji` rebuilds the emoji table from GitHub's gemoji list.

Learn about the make targets, releases and the project structure here: https://github.com/vflame6/uncial/wiki/Development

## Contributing

Feel free to open an issue if something does not work, or if you have any ideas to improve the application.

### Translations

The interface is in English only so far. Its texts are in a String Catalog, `uncial/Localizable.xcstrings`: open the project in Xcode, select the catalog, add your language with the + button, translate, and open a pull request.
