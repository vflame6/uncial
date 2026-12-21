# Changelog

What changed for the people who use Uncial, newest first. `make release x.y.z` puts the section named after the version in front of the release's notes on GitHub, and refuses to release while notes still stand under Unreleased.

## 1.3.1

### Wide tables can be read to their end

A table too wide for the page scrolls sideways in a box of its own, but nothing said so, and in Live Preview nothing could: the table ended at the column's edge.

- On the page and in Quick Look such a table shows a scroll bar under it; so does an exported HTML file in Safari and Chrome.
- In Live Preview it scrolls under a two-finger swipe to the side, or the wheel with Shift held, with the same bar under it.

## 1.3.0

### Remote content is off until you say so

Uncial no longer loads images and other files from the web when you open a document. **If you never touched *Load images and other files from the web* in Settings ▸ General ▸ Privacy, that switch is off after this update**, in windows, in Live Preview and in Quick Look. A choice you made there stays as it is.

- A window that held something back says *Remote content blocked* above the text. **Load for This Document** loads it for that window only.
- Settings ▸ General ▸ Privacy ▸ **Trusted folders** lists the folders whose documents load from the web without asking, in windows and in Quick Look.
- Turning the switch on brings the old behavior back for every document.

### Exports ask before they carry pictures from elsewhere

A PDF or HTML export embeds the pictures in the document's folder and its attachments folders. When a document shows a picture from anywhere else on the disk, the export panel lists it and asks; it stays out unless you include it. Print asks the same. `uncial --export` leaves such pictures out, names them, and takes `--outside-images` to include them; the Shortcuts action has a switch for it.

### Links say where they go

While the pointer is over a link, in the rendered page or in Live Preview, the status bar names its destination, or the window's lower left corner when the status bar is hidden.

### New

- **Outline** (⇧⌘O): the document's headings beside the panes; a click goes to one.
- **Format menu**: bold, italic, strikethrough, code, link, headings, lists, tasks, indent and move line, each on a shortcut and one undo step. Pasting a URL over a selection makes a link.
- **Live Preview is laid out as the page**: the same column, fonts and spacing, with images, tables, formulas, diagrams, front matter, emoji and footnotes drawn in place. A click on a rendered link follows it; ⌥-click puts the caret into its text.
- **Command line**: `uncial -` reads standard input, `--wait` makes Uncial an `$EDITOR`, `--mode` and `--line` open a file in a mode at a line, `--export pdf|html` exports without a window.
- **File ▸ New** opens an untitled document; **File ▸ Print…** is back on ⌘P and Export… moved to ⌥⌘E.
- Front matter folds into a table of its keys, GitHub's emoji shortcodes render (`:tada:`), code blocks have a copy button, and your own CSS can be added after the theme's.
- `.mdx`, `.qmd` and `.rmd` files open as Markdown.
- **Shortcuts actions**: Convert Markdown and Open in Uncial.

### Also

- [SECURITY.md](SECURITY.md): what Uncial promises for a file you did not write, where the promises end, and how to report a hole.
- Quick Look's page allows no script by its own policy, with remote content on as well as off.
