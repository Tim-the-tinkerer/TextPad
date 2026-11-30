# TextPad Help

TextPad is a lightweight **64-bit** text editor for Windows. It handles everyday plain-text and rich-text editing, syntax highlighting, large files, and multi-tab workflows.

**Version 1.5.14**

---

## Getting started

- **New document** — File → New, or press **Ctrl+N** / **Ctrl+T**.
- **Open a file** — File → Open, drag files onto the window, or pass paths on the command line.
- **Save** — File → Save (**Ctrl+S**). Use **Save As** (**Ctrl+Shift+S**) to choose a new name or format.
- **Multiple tabs** — Each open document has its own tab. Switch with **Ctrl+Tab** / **Ctrl+Shift+Tab**, or **Ctrl+1** through **Ctrl+9** for the first nine tabs.

Only one TextPad window runs at a time. Opening TextPad again (or double-clicking files while it is running) sends those files to the existing window.

---

## File menu

| Command | Shortcut | Description |
|---------|----------|-------------|
| New | Ctrl+N | New untitled tab |
| New Tab | Ctrl+T | Same as New |
| Open | Ctrl+O | Open one or more files |
| Open with Encoding | — | Open a file using a specific character encoding |
| Open Recent | — | Recently opened files (up to 20) |
| Close Tab | Ctrl+W | Close the active tab (prompts if unsaved) |
| Close Window | Ctrl+Shift+W | Close the window (prompts for all dirty tabs) |
| Save | Ctrl+S | Save the active document |
| Save As | Ctrl+Shift+S | Save under a new name or format |
| Revert to Saved | — | Discard changes and reload from disk |
| Document Encoding | — | Change encoding for the current plain-text document |
| Print | Ctrl+P | Print the active document |
| Export as PDF | — | Export plain or rich text to PDF |
| Export as HTML | — | Write an HTML page through unchanged. A Markdown note is rendered. Other plain text becomes a simple page; rich text keeps formatting |
| Export as Markdown | — | Write a `.md` file. Plain text becomes Markdown. Rich text becomes Markdown |
| Exit | Alt+F4 | Quit TextPad |

### Supported formats

- **Plain text** — Any text file; encoding detected or chosen on open. Unrecognized encodings fall back to Windows Latin-1 (CP-1252) so unusual files can still be opened.
- **Rich text (RTF)** — Opened and edited with full formatting, including email receipts with tables and the fonts named in the document. The page and body text follow the current editor theme. Named fonts are kept; readable accents and table fills stay as they are. Use Format → Make Plain Text to convert to plain text.

### Character encodings

Plain-text documents support UTF-8, UTF-8 with BOM, UTF-16 LE/BE with or without a byte-order mark, ASCII, ISO Latin-1, and Windows Latin-1 (CP-1252). Use **Open with Encoding** when automatic detection is wrong, or **Document Encoding** to change the encoding of an open file (you may be prompted to reload).

### Line endings

The status bar shows **LF**, **CRLF**, **CR**, or **Mixed** for plain-text files. Pressing Return inserts that ending. A mixed file inserts LF. Set the default for new saves in **View → Preferences → Line endings on save** (Preserve, LF, or CRLF). A UTF-8 file that was opened with a byte-order mark is saved with that mark.

---

## Edit menu

| Command | Shortcut | Description |
|---------|----------|-------------|
| Undo | Ctrl+Z | Undo last edit |
| Redo | Ctrl+Y | Redo |
| Cut | Ctrl+X | Cut selection |
| Copy | Ctrl+C | Copy selection |
| Paste | Ctrl+V | Paste |
| Paste and Match Style | Ctrl+Shift+V | Paste using surrounding style (rich text) |
| Select All | Ctrl+A | Select entire document |
| Find | Ctrl+F | Show the find bar |
| Find and Replace | Ctrl+H | Open find/replace dialog |
| Find Next | Ctrl+G | Next match |
| Find Previous | Ctrl+Shift+G | Previous match |
| Go to Line | Ctrl+L | Jump to a line number |

### Find bar

When visible, type to search as you type. Use **Aa** for match case, **◀** / **▶** for previous/next match. Press **Enter** for next, **Shift+Enter** for previous, **Esc** to close.

### Find and Replace dialog

Supports **Match case**, **Whole word**, and **Regular expression**. Use **Find Next**, **Replace**, or **Replace All**.

---

## Format menu

**Bold** (Ctrl+B), **Italic** (Ctrl+I), **Underline** (Ctrl+U), and **Strikethrough** work on the open document.

On a plain-text document, the command wraps the selection. With the caret in a word and nothing selected, it wraps that word. On a blank spot, it inserts a pair of markers and leaves the caret between them. Choosing the command again removes that wrapping. The document stays plain text, and Save keeps its encoding and line endings.

- **Bold** wraps with `**`
- **Italic** wraps with `*`
- **Strikethrough** wraps with `~~`
- **Underline** wraps with `<u>` and `</u>`

A `*` that belongs to `**` stays with bold.

On a rich-text document, these commands change the font style of the selection.

**Text Color**, **Highlight Color**, alignment (Left, Center, Right, Justify), and **Increase / Decrease Indent** (Ctrl+] / Ctrl+[) format rich text. Using one of them on a plain-text document converts that document to rich text.

- **Make Rich Text** converts plain text to rich text.
- **Make Plain Text** removes formatting from a rich-text document.

---

## View menu

| Option | Description |
|--------|-------------|
| Zoom In / Out | Ctrl++ / Ctrl+- |
| Word Wrap | Ctrl+\\ — wrap lines at the window edge, including long lines |
| Line Numbers | Show or hide the gutter |
| Show Invisibles | Display spaces, tabs, and line endings |
| Highlight Current Line | Shade the line containing the caret |
| Markdown Preview | Ctrl+Shift+M — render the Markdown note beside the editor |
| Syntax Highlighting | Auto-detect or pick a language manually |
| Themes | Light, Dark, Solarized, Sepia, or System |
| Preferences | Editor settings (see below) |

### Syntax highlighting languages

Auto, Plain Text, C#, JavaScript, Python, HTML, CSS, JSON, Markdown, Shell, C/C++, and more. Language is chosen from the file extension when set to **Auto**.

---

## Window menu

| Command | Shortcut | Description |
|---------|----------|-------------|
| New Tab | Ctrl+T | New tab |
| Close Tab | Ctrl+W | Close active tab |
| Reopen Closed Tab | Ctrl+Shift+T | Restore last closed tab |
| Next Tab | Ctrl+Tab | Next tab |
| Previous Tab | Ctrl+Shift+Tab | Previous tab |

---

## Preferences

Open via **View → Preferences**.

| Setting | Description |
|---------|-------------|
| Theme | Light, Dark, Solarized, Sepia, or follow Windows (System) |
| Font | Editor font family (plain text). |
| Font size | 8–72 pt |
| Tab width | Spaces per tab when converting tabs |
| Line endings on save | Preserve, LF, or CRLF |
| Word wrap | Wrap lines at the window edge, including long lines |
| Show line numbers | Gutter on/off |
| Highlight current line | Current-line highlight on/off |
| Show invisible characters | Whitespace markers on/off |
| Auto-save | Periodically save recovery snapshots |
| Auto-save interval | 15–600 seconds (default 60) |

Preferences are stored in:

`%APPDATA%\com.textpad.editor\settings.json`

---

## Large files

- Files over **256 MB** cannot be opened.
- Word wrap, when enabled, wraps at the window edge, including extremely long lines.
- Syntax highlighting is disabled for documents over **500,000 characters** to keep the UI responsive.
- Markdown preview is unavailable above that same size and shows a short notice instead.
- Very large single-line files (for example multi-megabyte JSON or data exports) open without freezing the UI. Plain-text files load on a background thread; the tab title shows a loading indicator until content is ready.

---

## Auto-save and recovery

When auto-save is enabled, TextPad saves recovery snapshots of open documents to:

`%APPDATA%\com.textpad.editor\Autosave\`

If TextPad closes unexpectedly, you are prompted on the next launch to recover unsaved work. You can replace the open tab, keep the current version, or dismiss recovery for that snapshot.

Auto-save is limited to documents under **500,000 characters** to avoid excessive disk use.

---

## External file changes

If a file open in TextPad is modified, deleted, or moved on disk, you are notified. Deleted files are marked **(missing)** in the tab title; use **Save As** to keep your changes.

---

## Export and print

- **Print** — Sends the document to the system print dialog.
- **Export as PDF** — Plain text is rendered to PDF; rich text keeps formatting where possible.
- **Export as Markdown** — Writes a `.md` file without changing the open document. Plain text becomes Markdown that shows the same words and line breaks. Characters Markdown would treat as formatting, headings, or lists are escaped, and the file keeps the document's encoding and line endings. Set the syntax language to Markdown when the note is already Markdown; TextPad then writes it as typed. Rich text becomes Markdown: bold, italic, strikethrough, lists, links, and tables. Underline is written as `<u>…</u>`. Font, color, and alignment are left out. A rich-text Markdown file is UTF-8 without a byte-order mark.
- **Export as HTML** — Rich text exports as formatted HTML on a white page. A plain-text Markdown note is rendered: headings, lists, links, tables, and fenced code become a page, and tags typed in the note stay visible as text. Other plain text that is not an HTML page exports as a simple page: the text sits in a preformatted block, and `<`, `>`, `&`, and quotes are escaped. Plain text that is already an HTML page is written unchanged, so a browser runs it. That page may start with blank lines, comments, or an XML declaration, and then `<!DOCTYPE html>` or `<html>`. A note that only mentions those tags later, or a fragment that starts with another element such as `<div>`, still exports as escaped text. The Windows file is UTF-8 with a byte-order mark. Saving the document is separate from this command. Use **Save** or **Save As** when you want the editor text written as a file. The rendered page uses a light background. Preview, under View → Markdown Preview, follows the editor theme.

---

## Status bar

The status bar shows:

- **Line and column** of the caret
- **Character count**
- **Encoding** (or RTF for rich text)
- **Line ending** style (plain text only)

---

## Drag and drop

Drop one or more files onto the TextPad window to open them in new tabs.

---

## Command line

```
TextPad.exe [file1] [file2] ...
```

Paths with spaces should be quoted. Additional launches forward files to the running instance.

---

## Data and log files

| Location | Purpose |
|----------|---------|
| `%APPDATA%\com.textpad.editor\settings.json` | Preferences and recent files |
| `%APPDATA%\com.textpad.editor\Autosave\` | Recovery snapshots |
| `%APPDATA%\com.textpad.editor\crash.log` | Error log for troubleshooting |

---

## Keyboard shortcuts (quick reference)

### File
- Ctrl+N / Ctrl+T — New tab
- Ctrl+O — Open
- Ctrl+S — Save
- Ctrl+Shift+S — Save As
- Ctrl+W — Close tab
- Ctrl+Shift+W — Close window
- Ctrl+P — Print

### Edit
- Ctrl+Z — Undo
- Ctrl+Y — Redo
- Ctrl+X / Ctrl+C / Ctrl+V — Cut / Copy / Paste
- Ctrl+Shift+V — Paste and match style
- Ctrl+A — Select all
- Ctrl+F — Find
- Ctrl+H — Find and replace
- Ctrl+G / Ctrl+Shift+G — Find next / previous
- Ctrl+L — Go to line

### Format (rich text)
- Ctrl+B / Ctrl+I / Ctrl+U — Bold / Italic / Underline

### View
- Ctrl++ / Ctrl+- — Zoom in / out
- Ctrl+\\ — Toggle word wrap
- Ctrl+Shift+M — Markdown preview

### Window
- Ctrl+Tab / Ctrl+Shift+Tab — Next / previous tab
- Ctrl+1 … Ctrl+9 — Switch to tab 1–9
- Ctrl+Shift+T — Reopen closed tab

### Help
- F1 — Open this help file

---

## Troubleshooting

**TextPad will not open a second window**  
This is intentional. Files are sent to the already-running instance.

**Garbled or wrong characters**  
Use File → Open with Encoding and pick the correct encoding, or File → Document Encoding on an open file. In the Open dialog, choose **All files (*.*)** if your file type is not listed.

**RTF text is faint or hard to read**  
Email receipts and similar RTF files often use light gray or near-black body text. TextPad remaps that ink to the current theme so it stays readable. Switch themes if a document still looks wrong.

**A pasted web page shows up as source code in the browser**  
**Export as HTML** used to wrap that source in another page. Export it again from plain text. The document needs to start with `<!DOCTYPE html>` or `<html>` (blank lines and comments before that are fine). A rich-text document still exports as formatted HTML, not as the original source.

**Slow or frozen on a huge file**  
Very large and single-line files stay in the standard editor. TextPad automatically disables expensive presentation features when needed.

**SmartScreen warning on the installer**  
The installer may be unsigned or signed with a development certificate. Only install from a source you trust.

**Report a problem**  
Check `%APPDATA%\com.textpad.editor\crash.log` for details after an error.

---

## About

See **Help → About TextPad** for the installed version number.

© TextPad
