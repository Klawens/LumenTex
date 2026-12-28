<p align="center">
  <img src="docs/images/icon.png" alt="" width="100">
</p>
<h1 align="center">LumenTex</h1>
<p align="center"><strong>A LaTeX editor for writing, reviewing and preparing research papers.</strong></p>
<p align="center">
  <a href="https://github.com/Klawens/LumenTex/releases/download/v2.3.6/LumenTex-2.3.6-macOS-arm64.zip"><strong>Download for Apple silicon ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/Klawens/LumenTex/releases/download/v2.3.6/LumenTex-2.3.6-Windows-x64.zip"><strong>Windows x64 preview ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/Klawens/LumenTex/releases/tag/v2.3.6">What's new in 2.3.6</a> &nbsp; · &nbsp;
  <a href="docs/guide.md">User guide</a> &nbsp; · &nbsp;
  <a href="README.zh-CN.md">简体中文</a>
</p>

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/workspace-light.png">
  <img src="docs/images/workspace-dark.png" width="100%" alt="LumenTex showing a project outline, highlighted LaTeX and the compiled two-page optics manuscript side by side">
</picture>
<p align="center"><a href="docs/images/workspace-dark.png">Nature Observatory</a> &nbsp; / &nbsp; <a href="docs/images/workspace-light.png">Nature Editorial</a></p>

Write beside the typeset page. **⌘-click a sentence in the PDF** to jump to its source, then press **⌘J** to see where your edit lands. Open a figure alongside the paper, preview an equation under the cursor, or follow a citation back to its bibliography entry.

**New in 2.3.6** · Click a PDF citation to highlight the reference. Use the blue return arrow beside it to restore your reading position and zoom.

**New in 2.3.5** · Figure, table and equation previews stay open as you move across a reference or into the preview on macOS and Windows. Press Esc or scroll to dismiss.

**New in 2.3.4** · Hover over `\ref` to see a figure, table or equation. Click a line number to select the entire source line. Use **Format** for one sentence per line in a selection or the current file. [How it works](docs/guide.md#version-234)

**New in 2.3.3** · Set reasoning effort inside the editor and keep a Codex connection across turns. Accepting a revision now preserves syntax colors outside the edited passages. macOS also offers optional desktop handoff. [Handoff and platform notes](docs/guide.md#version-233)

**New in 2.3.2** · Preview inline math and multiline macros without importing unrelated definitions. If Codex is busy, keep the draft and retry in the original conversation or send in a separate branch. Failed connections no longer leave duplicate messages.

**2.3.1 fix** · Restores online counts in packaged macOS builds. Both platforms now retry automatically after a failed heartbeat. Click the status to retry manually.

**New in 2.3.0** · Choose English, Simplified Chinese, Japanese, Korean or German from the globe. Couple editor and PDF scrolling, see active sessions by version or turn off sharing from the status bar. Check for updates at launch, hourly or manually. Closing the window prompts for unsaved edits and keeps the app available.

**Platform note** · Screenshots and shortcuts below are from macOS. Windows is an initial Qt port, untested on Windows. Extract the complete ZIP and open LumenTex.exe. Try a project copy first. [Platform differences and privacy](docs/guide.md#version-230)

## Get started

1. **Install** the [macOS app](https://github.com/Klawens/LumenTex/releases/latest) and a TeX distribution. The download requires Apple silicon and macOS 14 or later. It is ad hoc signed and has not been notarized by Apple.
2. **Open a project** with <kbd>⌘</kbd> <kbd>O</kbd>. Check the **MAIN** file, choose your engine and press <kbd>⌘</kbd> <kbd>B</kbd>. Enable automatic builds in Settings if you want to compile on save.
3. **Save a starting point** before a revision. Choose **Manuscript → Review → Start History**. Name a milestone to keep the exact draft you sent to a coauthor.

The editor, compiler integration and local history work independently of Codex. [Build from source](docs/guide.md#build-and-test) · [Keyboard shortcuts](docs/guide.md#keyboard-shortcuts)

## Try a rewrite before you commit to it

<table>
<tr>
<td width="53%" valign="top">
<h3>Ask Codex with ⌘K</h3>
<p>Select a sentence or choose a paragraph, section, file or whole paper. The eye button shows the source you are about to send.</p>
<p><strong>Continue</strong> keeps the conversation you already use for this project. <strong>Branch</strong> lets you explore a different approach in a separate conversation.</p>
<p>Read the streamed reply, compare the wording and select <strong>Preview PDF</strong> to typeset a temporary copy. Accept one edit, reject another, or ask a follow-up.</p>
<p>Accepted edits enter the editor. Save when you are ready to write them to disk.</p>
</td>
<td width="47%" align="center">
<img src="docs/images/ask-codex.png" alt="Illustrative Codex conversation with the original sentence in red, proposed text in green and controls for previewing, rejecting or accepting it">
<br><em>Example conversation in the LumenTex panel.</em>
</td>
</tr>
</table>

Ask Codex requires a signed-in Codex CLI. Sending shares your instruction and chosen source with Codex and uses your account allowance. Whole-paper requests require confirmation. [Conversation settings and scope limits](docs/guide.md#ask-codex)

## See what changed on the page

A wider figure can push a caption onto the next page. **PDF comparison** places two saved editions side by side and takes you straight to pages where the rendered output changed. In the example below, the same three panels grow from 62% of the text width to the full line.

![Two editions of the Prism manuscript with a wider figure and the resulting shift in the next section](docs/images/compare.png)

## Review the source behind each change

If a coauthor or another editor changes several files, open **Review** to compare the saved text against your last accepted version. Filter for changed numbers, jump to a line, or restore an earlier passage from **History**.

![Manuscript Review highlighting a rewritten opening sentence and listing changes across paper.tex and sampling.tex](docs/images/review.png)

## Follow a citation through the paper

**References** puts the BibTeX definition and the lines that cite it in one view. Rename a key across recognized uses, filter duplicate or missing entries, or import a reference by DOI. **Inspector** groups metric values and sample counts with their source lines so you can check them against the experiment they describe.

![The References panel showing a BibTeX definition and two linked citation contexts in a second TeX file](docs/images/references.png)

## Built for real LaTeX projects

| While you work | What LumenTex does |
| --- | --- |
| Writing across files | Completes commands, labels, citation keys and figure paths. **MAIN**, **REF** and **FIG** remain within reach even in the narrowest sidebar. |
| Working in iCloud Drive or Google Drive | Builds a local copy, maps diagnostics back to your files and copies the successful PDF back to the project. Auxiliary files stay in the build cache. |
| Changing toolchains | Supports pdfLaTeX, XeLaTeX, LuaLaTeX, latexmk and Tectonic, with BibTeX and Biber support. |
| Checking the final draft | Surfaces unresolved references, duplicate labels, box warnings, possible blank pages, font resources and image dimensions. |

[Full guide](docs/guide.md) · [All releases](https://github.com/Klawens/LumenTex/releases) · [Report an issue](https://github.com/Klawens/LumenTex/issues)
