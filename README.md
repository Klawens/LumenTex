# LumenTex

A fast, native macOS LaTeX editor and compiler built with Swift, AppKit, and PDFKit—designed for scientific writing with an Apple + *Nature* editorial aesthetic and first-class iCloud Drive & Google Drive support.

---

## Version 1.1

- Enable auto-compilation in Settings to rebuild after saves and external input changes. Consecutive changes are coalesced. An updated input supersedes a running automatic build. Save outstanding edits before automatic compilation resumes.
- macOS file events monitor the project. Background indexing reuses unchanged citation and label records. Outline extraction, fold analysis and edit-time syntax matching run off the main thread. Local TeX edits update the affected lines, with a full refresh for spanning expressions.
- The direct TeX engines reuse successful local bibliography output when the control data, project bibliography inputs and output signature match. Use Clean & Recompile after changes to system-wide styles or bibliography databases.

- Save, quit and project switching check for unsaved edits and write failures. If a file changed on disk, save a separate copy or reload it.
- Only successful builds publish a PDF. Use **Build → Preview Failed Build PDF** to inspect partial output in a separate tab.
- Clean & Recompile resets the staging directory only. Explicit residual cleanup asks for confirmation and preserves bibliography output, index styles and backups.

## Highlights

- **iCloud Drive & Google Drive Shadow Compilation**
  - Incrementally mirrors your project into an ASCII-only, symbol-free local staging cache (`~/Library/Caches/LumenTex/builds/`), completely eliminating compilation failures caused by `~` (`com~apple~CloudDocs`), spaces (`My Drive`), `@`, `#`, or cloud sync file locks.
  - Materializes evicted iCloud files before building, remaps compiler errors and SyncTeX paths back to your real project folder, and atomically copies **only the compiled `.pdf`** back so your cloud folder stays spotless.
- **Multi-Engine & Bibliography Pipeline + 1-Click `tlmgr` Installer**
  - Supports `pdflatex`, `xelatex`, `lualatex` (with automatic `bibtex` / `biber` and multi-pass rerun detection), `latexmk`, and `tectonic`.
  - Automatically discovers TeX Live (`~/texlive/<year>/bin/...`, `/Library/TeX/texbin`, `/usr/local/texlive`, TinyTeX, Homebrew, and login-shell `PATH`), plus a custom TeX binary directory option in Settings (`⌘,`).
  - Detects missing `.sty`/`.cls` packages in build logs and offers a **1-click Install via `tlmgr` & Recompile** button directly in the Issues panel.
  - **One-Click Clean Residual Build Files (`⇧⌘K`)** removes both the shadow cache and any residual `.aux`/`.log`/`.fdb_latexmk`/`.fls`/`.synctex.gz` files while strictly preserving `.tex`, `.bib`, `.pdf`, `.sty`, `.cls`, and figures.
- **Editorial Source Editor (Left Pane)**
  - Multi-tab source editing with a slim custom line-number gutter, zero-loss **code folding** (`\section`, `\subsection`, `\begin{...}...\end{...}`), matching bracket & `\begin`/`\end` highlighting, inline error/warning gutter markers, and async **LaTeX-aware spell checking**.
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

## Keyboard Shortcuts

| Shortcut | Action |
|---|---|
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

## Requirements

- **macOS 14.0+** (Apple Silicon or Intel)
- **Swift 6.0+** (Xcode Command Line Tools—no full Xcode installation required)
- A TeX distribution such as **TeX Live**, **MacTeX**, **BasicTeX**, **TinyTeX**, or **Tectonic**

---

## Building & Testing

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
