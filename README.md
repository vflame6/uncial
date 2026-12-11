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

`Uncial` renders Markdown files and edits them in place. It supports GitHub-flavored Markdown with math and diagrams, previews files in Finder with Quick Look, and never runs a script from the document.

![Uncial Demo](static/uncial_demo.png)

---

## Features

- **GitHub-flavored Markdown** - tables, task lists, footnotes, raw HTML, LaTeX math, Mermaid diagrams and emoji shortcodes
- **Four modes per window** - Read Only, Live Preview, Split View and Raw Editor
- **Live Preview that looks like the page** - the same column, fonts and spacing, with the Markdown shown only where the caret is
- **Quick Look** - rendered previews and thumbnails for Markdown files in Finder
- **Safe to open** - no script runs, nothing loads from the web until you allow it, and a link shows where it goes before you click
- **Syntax highlighting** - about 50 languages, in the page, in Quick Look and in the editor
- **Three themes** - macOS, GitHub and Solarized, each light and dark, and your own CSS on top
- **Markdown-aware editor** - formatting commands, auto-closing pairs, list and quote continuation, find and replace, scroll sync
- **Outline** - the document's headings beside the panes; a click goes to one
- **Live reload** - re-renders when the file changes on disk, scroll position kept
- **Export and print** - a PDF with page numbers, or a single HTML file that carries its pictures and styles
- **Terminal command** - `uncial notes.md` opens the note, and creates it first if it does not exist
- **Shortcuts actions** - Convert Markdown and Open in Uncial in the Shortcuts app
- **Obsidian-style callouts** - `[!note]`, `[!tip]`, `[!warning]` and the other default types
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

Right-click a Markdown file ▸ Open With ▸ Uncial, drop it on the Dock icon, or run `uncial README.md`.

Every document window has a mode:

| Mode | Shows | Shortcut |
|---|---|---|
| Read Only | The rendered document | ⌥⌘1 |
| Live Preview | One editor with the Markdown rendered in place | ⌥⌘2 |
| Split View | Markdown source on the left, rendered document on the right | ⌥⌘3 |
| Raw Editor | Markdown source only | ⌥⌘4 |

⇧⌘E cycles through the four, ⌘S saves, ⌥⌘E exports to PDF or HTML and ⌘P prints.

Learn more about editing, formatting, saving, export and the command line here: https://github.com/vflame6/uncial/wiki/Usage

## Security

Opening or previewing a file runs no code from it, loads nothing from the web until you say so, and opens nothing you did not click. Uncial is written by a penetration tester, with the defaults a tester sets before opening a file from someone else. [SECURITY.md](SECURITY.md) has the promises, their limits and how to report a vulnerability.

Learn more about remote content, trusted folders and exports here: https://github.com/vflame6/uncial/wiki/Security

## Development

Learn about the make targets, tests, releases, translations and the project structure here: https://github.com/vflame6/uncial/wiki/Development

## Contributing

Feel free to open an issue if something does not work, or if you have any ideas to improve the application.
