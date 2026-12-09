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

- **GitHub-flavored Markdown** - tables, task lists, footnotes, raw HTML, LaTeX math and Mermaid diagrams
- **Four modes per window** - Read Only, Live Preview, Split View and Raw Editor
- **Quick Look** - rendered previews and thumbnails for Markdown files in Finder
- **No script runs** - pages render without running any script, and loading from the web can be turned off
- **Syntax highlighting** - about 50 languages, in the page, in Quick Look and in the editor
- **Three themes** - macOS, GitHub and Solarized, each light and dark
- **Markdown-aware editor** - auto-closing pairs, list and quote continuation, find and replace, scroll sync
- **Live reload** - re-renders when the file changes on disk, scroll position kept
- **Export** - a PDF with page numbers, or a single HTML file that carries its pictures and styles
- **Terminal command** - `uncial notes.md` opens the note, and creates it first if it does not exist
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

⇧⌘E cycles through the four, ⌘S saves and ⌘P exports to PDF or HTML.

Learn more about editing, saving and export here: https://github.com/vflame6/uncial/wiki/Usage

## Development

Learn about the make targets, releases and the project structure here: https://github.com/vflame6/uncial/wiki/Development

## Contributing

Feel free to open an issue if something does not work, or if you have any ideas to improve the application.