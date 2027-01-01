# LumenTex user guide

[Product overview](../README.md) · [中文介绍](../README.zh-CN.md) · [Releases](https://github.com/Klawens/LumenTex/releases)

## macOS 3.0.3

Click the left/right or top/bottom split button in the toolbar. Click the same button again to reverse the order. The sidebar stays on the left and the scroll link follows the divider.

Press **⌘F** in the source editor. **Aa** matches case, **ab** matches whole words, `.*` enables regular expressions, and **AB** preserves uppercase, lowercase or initial capitalization. **All** applies to the current file. The PDF search remains read-only.

For example, turn on regular expressions, search for `\\cite\{([^}]+)\}` and replace with `\citep{$1}`. The replacement preserves literal backslashes. Use `$0` for the entire match and `$$` for a literal dollar sign.

Choose **Project…** to review UTF-8 source files, including unsaved edits in open tabs. Click a line number to jump there or select matches by file or individually. An empty replacement deletes the selected matches. Check the preview before applying. If a selected file changes after preview, search again. Changes remain in tabs until saved. Use **⌥⌘S** to save all.

## macOS and Windows 3.0.2

Click the online total to see the Mac and Windows counts and version breakdown. Earlier clients with no identifiable platform appear under **Unknown platform**. Turn off sharing from this menu. New installations default to English. Choose another language using the globe.

On macOS and Windows 3.0.2, update checks look for the newest compatible stable package among the 30 most recent releases. **Release Notes** opens that release on GitHub without downloading it.

### Feature requests

Click the lightbulb beside the online count. Choose **Submit a feature request** or **Report a bug** and select the affected platform. The platform can differ from your own. Pending items have a gray dot. Completed items show a green dot and release version.

Enter up to 300 characters and press Return to review. Cancel keeps the draft. Confirmation sends the text, selected platform and type when available, and a random retry identifier to the public board. You cannot edit or retract your message. Leave out paper content and personal information. If a response is lost, retry with the same draft and selections before quitting. The online-count preference is independent.

## Version 2.3.6

Click an internal PDF citation to follow it. The viewer uses the destination and nearby text to highlight the entry. Click the blue arrow beside it or use the return arrow in the PDF toolbar to go back. Each tab remembers up to 64 jumps, including zoom. Scrolling and paging leave the stack intact. Highlights only appear in the viewer. Scans, unusual layouts and references spanning pages may have incomplete highlighting.

## Version 2.3.5

On macOS and Windows, keep the pointer over a reference or move it directly into the preview to read it. A short delay lets you cross the gap without closing the preview. Move away, press Esc or scroll to dismiss it. If you switch references before rendering finishes, the earlier result is discarded.

## Version 2.3.4

Hover over a label in `\ref`, `\eqref`, `\autoref`, `\cref` or `\Cref`. For a comma-separated list, point at the key you want. LumenTex follows literal `\input`, `\include` and `\subfile` paths from the main file and checks the active document. Unsaved text in open tabs takes precedence. Duplicate and missing labels produce a message.

A figure shows its first literal `\includegraphics` image, including project-relative `\graphicspath` directories and the first page of a PDF. Ordinary `tabular`, `tabular*`, `tabularx`, `equation`, `align`, `gather` and `multline` blocks render in an isolated temporary directory. Complicated macros, custom classes or unsupported environments can fall back to source. This quick preview may differ from the compiled page. Hover only in trusted projects. No Codex request is made.

The macOS release build is 2341. If using the earlier 2.3.4 trial, download the release ZIP manually.

Click a line number to select the whole source line including its line ending, even when it wraps on screen. On macOS the fold arrow and diagnostic marker keep their own actions.

In a .tex or .ltx tab, click **Format** in the toolbar or choose **Edit → Format**. Select a passage first to restrict the changes. With no selection, the command processes the current file, leaving included files alone. The command inserts source line breaks after sentence-ending periods and Chinese full stops. Existing paragraphs and line breaks are preserved. Undo reverts the whole command. Save normally when you are satisfied.

The formatter skips common scientific abbreviations, decimal points, brace groups, comments, math and common literal, table and drawing environments. It uses text rules. Unusual abbreviations and custom environments can need a manual check. For CJK text, inspect the output if your TeX setup treats a source newline as a visible space.

## Version 2.3.3

Choose reasoning effort in the Codex panel. Available settings depend on the local CLI and model. Both clients keep the writer between successful turns in the same panel. On macOS the bundled ChatGPT CLI takes priority unless a CLI was selected manually. A deleted branch can be reconnected to its original conversation without sending the draft.

**macOS handoff** · When another client holds an idle conversation, open the official ChatGPT desktop app. Choose **Manual handoff** and check the conversation before pressing ⇧⌘A in ChatGPT. Alternatively, **One-click handoff** requests macOS Accessibility permission. It attempts to verify the active chat by copying its deep link to the clipboard, replacing the previous clipboard contents. If the desktop menus or link cannot be matched, check the chat manually before using the shortcut. No Accessibility permission is required for manual handoff. Do not archive a different chat.

Both paths temporarily archive and restore the same local conversation. Its sidebar position may change. The app checks the latest turn and related threads first. The draft stays unsent. If restoration cannot be confirmed, use **Retry restoration** or check Archived Chats. After a successful handoff the connection stays open when the idle panel closes. Click the green status to release it. The UI automation depends on the ChatGPT version, menus and language.

**Windows** · Reasoning controls and writer reuse are available while the dialog is open. Close the dialog to release the writer. Desktop archive handoff is macOS-only. Windows users can retry or explicitly branch. Existing 2.3.3 Mac trial builds may require a manual download because the short version is identical. The release build is 2331.

## Version 2.3.2

Hover over a formula or place the cursor inside it and press **⌥⌘P** on Mac or **Ctrl+Alt+P** on Windows. Inline expressions use a compact preview. LumenTex follows ordinary math macro dependencies in the main and current source, including multiline definitions. A standalone preview may still need a package or macro supplied by a custom class. Use the full document build to check these cases.

If a Codex conversation is in use, the question stays in the editor. You can wait and retry or explicitly choose **Branch and send**. See [conversation selection](#connect-a-conversation).

## Version 2.3.1

The packaged Mac application now uses the same pinned HTTPS connection as the development build. Only the statistics host has a custom trust exception. Connections must still match the pinned certificate, host and port. If a request fails the status switches to **Reconnecting…**. Retries wait 5, 10, 20 and then 30 seconds. Click the indicator and choose **Retry now** between attempts. A successful request resets the interval to 30 seconds. Disabling sharing cancels the retry schedule.

## Version 2.3.0

- Choose a language with the globe in the lower left. Switching the interface leaves source, TeX output and Codex messages intact. Some technical messages remain in English.
- Use the link near the editor/PDF divider to scroll both panes by percentage. Blue indicates active following. A multi-file document, float or long equation can shift content considerably. Use SyncTeX for source positions.
- The green display counts **active application sessions**, including multiple launches by one person. Click for a version breakdown or turn off sharing. A random per-launch ID, version and (since 3.0.2) platform go to the presence endpoint over pinned TLS every 30 seconds. Entries expire after 90 seconds. The service holds counts in memory and stores no documents, device IDs, addresses or account names. Network connections inherently expose an address to the transport provider. Offline status is shown in gray. Earlier builds do not report.
- GitHub Releases is checked at launch and hourly. The app menu allows a manual check. Confirm before downloading. macOS verifies the release checksum, bundle ID, version, architecture and signature before offering a restart. The ad hoc signature does not establish a developer identity. If the bundle cannot be replaced, use the release page. Save edits and finish active tasks first.
- Closing the main window prompts for unsaved changes. Reopen from the Dock or use **Quit** or ⌘Q to exit. Settings also offers quit on close.

### Windows x64

Extract the entire archive. Run **LumenTex.exe** with its runtime folder alongside it. Install a TeX distribution and put the engines and SyncTeX on PATH. Use a dedicated project copy and compile only trusted sources. Ctrl+O opens a folder, Ctrl+B builds, Ctrl+J navigates to PDF, and Ctrl+K opens Codex. Use the notification area icon to reopen or quit. The optional Codex integration needs a signed-in executable. A whole-paper send asks for confirmation.

Windows 3.0.2 is the stable Qt/PDFium edition. See the [Windows guide](../windows/README.md) for portable storage, single-instance behavior and ZIP export. It uses file-level snapshot restore, unified changes, simpler completion, current-file word count and basic PDF page inspection. Mac-specific spell checking, full resource inspection, per-hunk history rejection, and built-in SyncTeX are not available there. Starting in 3.0.2, choose **Install and restart** after downloading an update. The installer backs up the old program and preserves `data/`. Users upgrading from 3.0.1 must extract the ZIP manually. The macOS instructions below describe the original native app.

## Editing long manuscripts

Version 2.2 maintains a shared line index for cursor positions, line numbers and diagnostics. The outline and fold parser understands nested braces in headings, Windows line endings and common literal environments. Command completion supports more than one key inside a reference. Closing a background source or figure tab preserves the active tab.

Word count follows local TeX inputs, includes and subfiles, counts each file once, and skips commented inputs and material after the document terminator. Counts use text patterns, so custom macros may require manual review. [Benchmark details](performance.md)

## Ask Codex

Select LaTeX source and press **⌘K**, right-click **Ask Codex**, or use the **Manuscript** menu. With no selection, the panel starts at the current paragraph. Use the scope picker for a section, the current file, or the whole paper. Click the eye to inspect the source before pressing **⌘Return**. The refresh button captures a new selection.

### Connect a conversation

Install the official Codex CLI and sign in on this Mac. The app uses the local [Codex App Server](https://learn.chatgpt.com/docs/app-server) over standard input and output. Use **Choose CLI** if your installation is outside the usual locations. The integration was tested with Codex CLI 0.154.0.

- **Continue** is the default. Select an idle conversation by name or paste its ID. Each request and structured response becomes part of that conversation. Avoid sending from the desktop and LumenTex at the same time. A server may not report work in a separate client. If another writer holds the conversation, LumenTex retries the connection briefly before submitting anything. Your draft stays in the input box if the conversation remains unavailable. Choose **Retry** to continue the original conversation or **Branch and send** to copy its context and send the current draft to the new branch. Follow-ups use that branch. LumenTex does not automatically resend a submitted turn.
- **Branch** copies context into a separate thread at first send and reuses that branch. **New conversation** creates a fresh thread at first send.
- **Remember for this project** stores conversation IDs and the mode in local preferences. Use **Manuscript → Connect Codex Conversation → Unlink** to forget the binding. This leaves the Codex conversation intact.
- LumenTex requests a read-only session with approvals disabled. Session settings may carry over to subsequent turns. When the saved model is unavailable in the CLI model list, LumenTex requests the account default. Use Branch to keep the original thread separate.

### Propose and review

Sending uses your Codex account and its usage allowance. Requests include the instruction, relative source names and selected text, including current edits. Existing Codex context still applies. Whole paper requires confirmation and follows literal project-local TeX inputs, includes and subfiles from the main file. It stops at a recognized document terminator in each file. Use the eye button to check the exact text, including comments, before sending. It excludes figures and bibliographies. The source limit is 150 UTF-8 TeX files and 240,000 UTF-16 units per request. The model context limit can be lower.

The panel expands as Codex replies. Inspect the original and proposed wording, step through suggestions or follow up in the same conversation. **Preview PDF** compiles a temporary project copy with pending edits. It leaves the published PDF alone. Use trusted projects and inspect suggested commands before compiling. Projects depending on symlinks, shell escape or custom latexmk configuration may need a normal build.

**Accept** applies a suggestion to the relevant editor buffer. **Reject** discards it. Use **All** for batch decisions. Save the current tab with **⌘S** or all edited tabs with **⌥⌘S**. Ambiguous, overlapping or stale replacements are blocked. If a document changes while you wait, refresh the selection and request a new edit.

## Editorial workspace

Nature Observatory is the default dark theme. Existing theme choices are preserved. The half-circle toolbar button switches the window between Nature Editorial and Nature Observatory. Choose Auto in the theme menu to follow macOS.

Files and Outline share the sidebar. When both lists fit, both expand. When space is limited, select one heading to expand its list and collapse the other. Resizing back restores both lists automatically. Short windows use the Files and Outline switcher. Review, History, References and Inspector are also available from the Manuscript menu.

## Sidebar navigation

The red **MAIN** icon follows the selected TeX entry point, regardless of filename. LumenTex follows literal `\input`, `\include` and `\subfile` paths to find **REF** bibliographies (purple) and **FIG** folders (green). It recognizes common BibTeX and biblatex commands, `\graphicspath` and paths in `\includegraphics`. Right-click a bibliography or folder to override a marker for the current main file or reset it to automatic detection. These choices stay on this Mac and do not change LaTeX source.

From 96 to 155 points the sidebar retains filenames and stacks markers below them. Below 96 points the sidebar keeps **MAIN**, **REF** and **FIG** badges under their icons. Other controls use icons only. Drag down to 52 points for the narrowest layout. The top icons open Files and Outline menus. Click a colored shortcut to open its target, or choose from a menu for multiple targets and folder contents. Hover for a path, or right-click a shortcut to change its destination.

## Manuscript review and history

Open a dedicated paper folder, save your changes, then choose **Manuscript → Review** (⌥⌘R). Select **Start History** once per project to use the saved files as the first review baseline. Start history before asking another editor to make changes. The regular editing and preview panes stay in place.

- **Review** shows changes to saved files since the last accepted version. Click Locate to jump to source, or filter for changed numbers. Accept updates the review baseline. Reject reverts the selected change on disk after confirmation. Rejecting an added file moves it to the Trash. Review compares contiguous line edits and highlights changed words. Matching table rows and paragraphs ending in `\par` can be reviewed separately. Whole-file comparisons cover binary and non-UTF-8 files. Formula rendering is optional and works best with self-contained math.
- **History** keeps snapshots of saved project files, including local figures. Successful builds also capture staged inputs, the main file, the engine and the resulting PDF. Use Milestone to name a version. Browse files, compare an older text file against disk, restore individual changes or restore inputs together. Restoring inputs leaves new files in place and excludes the selected revision's main PDF. Recompile after restoring. A recovery milestone precedes file changes. Inspect that milestone if an interrupted multi-file operation needs recovery.
- **PDF comparison** shows two saved editions of the same main document. Page numbers are aligned by position. The changed-page list uses rendered pixels and page geometry, so reflow can affect subsequent pages. An on-disk snapshot can contain an earlier PDF. Use successful build versions when matching source to output matters.
- **References** lists citation contexts and definitions across saved TeX and BibTeX files. Filter missing, duplicate, unused or incomplete entries, rename recognized keys or append an entry to a UTF-8 bibliography. Import DOI also accepts pasted BibTeX. Only an explicit DOI lookup sends the entered identifier to Crossref.
- **Inspector** checks common references, labels, file paths, placeholders and box warnings from the last build. Numbers groups common metric values and sample counts with their source lines for human review. PDF lists page size, possible blank pages, font resources and raster dimensions. The scan includes inactive files and uses syntax patterns. Macros, alternative paths or differences between experimental settings may require manual interpretation.

History lives under `~/Library/Application Support/LumenTex/History/`, keyed by project path. Files with identical content share one local copy per project. History retains the newest 60 automatic versions, the newest 10 successful builds, named and recovery milestones, and the review baseline. Moving a project starts a separate history. Hidden files, symbolic links, external dependencies and unsaved buffers are excluded. The archive includes common TeX sources, bibliography files, local styles, images, PDFs, fonts, text and tabular data. Keep an independent backup of the entire project.

## Automatic builds

Turn on **Auto-compile on save and external changes** in Settings. Automatic builds keep the current preview tab selected. If you are reading the main PDF, it refreshes in place. A failed build opens Issues or Build Log. The next automatic build dismisses a drawer opened for that failure. A log you opened yourself stays visible. Use **⇧⌘Y** to inspect the log at any time.

- Consecutive changes are coalesced. An updated input supersedes a running automatic build. Save outstanding edits before automatic compilation resumes.
- macOS file events monitor the project. Background indexing reuses unchanged citation and label records. Outline extraction, fold analysis and edit-time syntax matching run off the main thread. Local TeX edits update the affected lines, with a full refresh for spanning expressions.
- The direct TeX engines reuse successful local bibliography output when the control data, project bibliography inputs and output signature match. Use Clean & Recompile after changes to system-wide styles or bibliography databases.

- Save, quit and project switching check for unsaved edits and write failures. If a file changed on disk, save a separate copy or reload it.
- Only successful builds publish a PDF. Use **Build → Preview Failed Build PDF** to inspect partial output in a separate tab.
- Clean & Recompile resets the staging directory only. Explicit residual cleanup asks for confirmation and preserves bibliography output, index styles and backups.

### Biber on macOS

If the installed universal Biber launcher reports a specific lipo extraction failure, LumenTex asks the system tools to extract and verify its native architecture in a private temporary directory. It retries once and removes the copy after use. The installed TeX distribution is left intact.

## Editor and build features

- **iCloud Drive & Google Drive Shadow Compilation**
  - Incrementally mirrors your project into an ASCII-only, symbol-free local staging cache (`~/Library/Caches/LumenTex/builds/`), reducing build issues caused by `~` (`com~apple~CloudDocs`), spaces (`My Drive`), `@`, `#`, or cloud sync file locks.
  - Requests downloads for evicted iCloud files, remaps compiler errors and SyncTeX paths back to your real project folder, and atomically copies **only the compiled `.pdf`** back so your cloud folder stays spotless.
- **Multi-Engine & Bibliography Pipeline + 1-Click `tlmgr` Installer**
  - Supports `pdflatex`, `xelatex`, `lualatex` (with automatic `bibtex` / `biber` and multi-pass rerun detection), `latexmk`, and `tectonic`.
  - Automatically discovers TeX Live (`~/texlive/<year>/bin/...`, `/Library/TeX/texbin`, `/usr/local/texlive`, TinyTeX, Homebrew, and login-shell `PATH`), plus a custom TeX binary directory option in Settings (`⌘,`).
  - Detects missing `.sty`/`.cls` packages in build logs and offers a **1-click Install via `tlmgr` & Recompile** button directly in the Issues panel.
  - **Clean Residual Build Files (`⇧⌘K`)** asks for confirmation, then removes the shadow cache and matching `.aux`/`.log`/`.fdb_latexmk`/`.fls`/`.synctex.gz` files while preserving `.tex`, `.bib`, `.pdf`, `.sty`, `.cls`, and figures.
- **Editorial Source Editor (Left Pane)**
  - Multi-tab source editing with a slim custom line-number gutter, **code folding** (`\section`, `\subsection`, `\begin{...}...\end{...}`), matching bracket & `\begin`/`\end` highlighting, inline error/warning gutter markers, and async **LaTeX-aware spell checking**.
  - **Smart Autocomplete (`⌃Space` or automatic)** for LaTeX commands, `\cite{...}` keys from your `.bib` files (with author/year/title previews), `\ref{...}` / `\eqref{...}` labels across the project, `\includegraphics{...}` figure paths, `\input{...}` files, and `\begin{...}` environments—plus auto-closing brackets/math delimiters and automatic `\end{env}` insertion.
  - **Live Equation Hover Preview (`⌥⌘P` or hover)** renders `$...$`, `\[...\]`, `\begin{equation}`, and `\begin{align}` popovers with your own preamble macros without a full recompile.
  - Syntax highlighting for `.tex`/`.sty`/`.cls`, `.bib`, `.log`/`.aux`, `.md`, `.py`, `.json`, `.yaml`, and `.sh`.
  - Inline **Find (`⌘F`)** & **Find & Replace (`⌥⌘F`)** with case-sensitivity, regex, live match counter, and `⌘G`/`⇧⌘G` iteration.
- **PDF & Figure Viewer (Right Pane)**
  - Native Retina `PDFKit` viewer that preserves scroll position and zoom level across recompiles.
  - Open project figures (`.png`, `.jpg`, `.svg`, `.pdf`, `.webp`, `.tiff`, etc.) in right-pane tabs alongside the compiled PDF.
  - Full-document **PDF Search (`⌘F` when focused, or `⇧⌘F`)** with match highlights, counter, and `Enter` / `⌘G` / `⇧⌘G` iteration.
  - **Bidirectional SyncTeX:** `⌘+Click` in the PDF jumps straight to the matching `.tex` line; `⌘J` (or `⌘+Click` in the editor) jumps forward and highlights the target location in the PDF—backed by both the `synctex` CLI and a built-in native Swift `.synctex.gz` parser.
- **Editorial Studio (Themes & Typography)**
  - Top-right live-swatch **Editorial Studio** featuring 8 curated themes with live miniature manuscript previews (**Light:** *Nature Editorial*, *Apple Crisp White*, *Solarized Ivory*, *Catppuccin Latte*; **Dark:** *Nature Observatory*, *Tokyo Night*, *Catppuccin Mocha*, *Nord Polar*; plus *Auto (macOS)*).
  - Independent **Manuscript Font** (*Charter Serif*, *Apple New York Serif*, *SF Mono*, *Menlo*, *Georgia*, *PT Mono*) and **Interface Font** (*Editorial Serif* / *Apple Sans*) with live adjustable sizes.
  - Live LaTeX-aware **Word Count** in the status bar showing both **Selection** and **Whole Paper** (recursively following `\input`/`\include`).
  - **Symbols & Snippets Picker (`∑`, `⌥⌘I`)** for Greek letters, math operators, and ready-made Figure, Booktabs Table, Subfigure, Equation, Align, Matrix, and Theorem/Proof templates.

---

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘K | Ask Codex |
| ⌘Return | Send from the Codex panel |
| `⌘O` | Open LaTeX Project Folder or File |
| `⌘B` | Compile / Stop |
| `⌥⌘B` | Clean & Recompile |
| `⇧⌘K` | Clean Residual Build Files (`.aux`, `.log`, `.fdb_latexmk`, cache) |
| `⌘F` | Find in Active Pane (Left Editor or Right PDF) |
| `⌥⌘F` | Find & Replace in Source |
| `⇧⌘F` | Find in PDF |
| `⌘G` / `⇧⌘G` | Next / Previous Search Match |
| `⌘J` | Jump to PDF (SyncTeX Forward Search) |
| `⌘+Click` (PDF) | Jump to Source Line (SyncTeX Inverse Search) |
| `⌥⌘I` | Symbols & Snippets Picker (`∑`) |
| `⌥⌘P` | Preview Equation at Cursor |
| `⌃Space` | Trigger Autocomplete |
| `⌥⌘[` | Toggle Code Fold at Cursor |
| `⌘S` / `⇧⌘S` / `⌥⌘S` | Save / Save As / Save All |
| `⌘Z` / `⇧⌘Z` | Undo / Redo |
| `⌘/` | Toggle Comment (`% `) |
| `⌘L` | Go to Line |
| `⇧⌘L` | Toggle Project Sidebar |
| `⇧⌘Y` | Toggle Build Issues & Log Drawer |
| `⌘,` | Settings |

---

## Requirements for building from source

- **macOS 14.0+** (Apple Silicon or Intel)
- **Swift 6.0+** (Xcode Command Line Tools—no full Xcode installation required)
- A TeX distribution such as **TeX Live**, **MacTeX**, **BasicTeX**, **TinyTeX**, or **Tectonic**

---

## Build and test

```zsh
# Run the Swift Testing suite
swift test

# Build and package the standalone LumenTex.app bundle
chmod +x scripts/build_app.sh
./scripts/build_app.sh

# Launch the app
open LumenTex.app
```

---

## Project Structure

```text
LumenTex/
├── Package.swift
├── Resources/
│   └── AppIconSource.jpg
├── Sources/
│   ├── LumenTexCore/        # Models, ShadowBuildEngine, SyncTeX, SyntaxHighlighter,
│   │                        # LaTeXIntelligence, WordCounter, SpellChecker, EquationPreview
│   └── LumenTex/            # Native AppKit UI (MainWindow, Sidebar, Editor, Preview,
│                            # Editorial Studio, Autocomplete, Symbols, Settings)
├── Tests/
│   └── LumenTexTests/       # Swift Testing unit suite
└── scripts/
    └── build_app.sh         # Release build, Retina .icns generation, and code signing
```
