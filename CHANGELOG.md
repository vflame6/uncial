# Changelog

What changed for the people who use Uncial, newest first. `make release x.y.z` puts the section named after the version in front of the release's notes on GitHub, and refuses to release while notes still stand under Unreleased.

## 1.3.2

### Large documents open faster and show whole in Live Preview

- A long table is drawn, and so is everything after it. A table of some 25,000 characters and more left Live Preview blank from its place on.
- Tables no longer appear a few words wide while a window opens, and they are in place within a fraction of a second instead of several seconds. Diagrams and formulas arrive the same way.
- A table that is still being drawn keeps its room free instead of showing its source, so the text below it stays where it is. The tables in view are drawn first, wherever they are in the document.
- While tables, diagrams and formulas arrive, the window stays responsive: scrolling and typing no longer stutter.
- Typing no longer slows down as a document grows, in Live Preview, Split View and Raw Editor: a keystroke takes a few milliseconds in a document of a million characters. The colors and the rendered look of what was typed follow a moment later in a long document.
- Documents of more than 200,000 characters are colored, and rendered in Live Preview, like any other; they used to stay plain text. Live Preview now renders documents of up to two million characters and shows a longer one as Raw Editor does; Markdown is colored up to five million characters, and a longer document is plain text. The status bar says so when it happens (Settings ▸ Editor ▸ *Show status bar*).
- Typing in a document too long to color is as quick as in any other; it used to get slower with every megabyte.
- A long document opens without holding the window: the text is there at once in Raw Editor and Split View, and in Live Preview the page appears as soon as it is worked out, a fraction of a second later.
- A very large table is sharp on every screen and takes a fraction of the memory: only the part in view is kept at full sharpness.
- Changing the mode is quicker. Coming back from Read Only, the editor is where you left it, with its undo history; it used to start over at the top.

### Wide tables can take the window's width

A table too wide for the text's column was squeezed into it, its cells wrapped down to a word a line, and scrolled sideways there however wide the window was.

- Settings ▸ Editor ▸ *Let wide tables use the window's width*, off by default: such a table grows past the column, centered on it, up to the window's edges, in Read Only, in Split View's preview and in Live Preview. The text keeps its column, and a table that fits it stays where it is.
- A table wider than the window still scrolls sideways, now across the window's width.
- With line numbers shown, the table keeps the column's left edge and grows to the right.
- Tables inside a list, a quote or a callout, and the tables of Quick Look and of exported files, are as before.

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
