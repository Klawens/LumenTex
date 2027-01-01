<p align="center">
  <img src="docs/images/icon.png" alt="" width="100">
</p>
<h1 align="center">LumenTex</h1>
<p align="center"><strong>A LaTeX editor for writing, reviewing and preparing research papers.</strong></p>
<p align="center">
  <a href="https://github.com/Klawens/LumenTex/releases/download/v3.0.3/LumenTex-3.0.3-macOS-arm64.zip"><strong>macOS · 3.0.3 ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/Klawens/LumenTex/releases/download/v3.0.2/LumenTex-3.0.2-Windows-x64.zip"><strong>Windows x64 · 3.0.2 ↓</strong></a> &nbsp; · &nbsp;
  <a href="https://github.com/Klawens/LumenTex/releases/tag/v3.0.3">What's new in 3.0.3</a> &nbsp; · &nbsp;
  <a href="docs/guide.md">User guide</a> &nbsp; · &nbsp;
  <a href="README.zh-CN.md">简体中文</a>
</p>

<picture>
  <source media="(prefers-color-scheme: light)" srcset="docs/images/workspace-light.png">
  <img src="docs/images/workspace-dark.png" width="100%" alt="LumenTex showing a project outline, highlighted LaTeX and the compiled two-page optics manuscript side by side">
</picture>
<p align="center"><a href="docs/images/workspace-dark.png">Nature Observatory</a> &nbsp; / &nbsp; <a href="docs/images/workspace-light.png">Nature Editorial</a></p>

Write beside the typeset page. **⌘-click a sentence in the PDF** to jump to its source, then press **⌘J** to see where your edit lands. Open a figure alongside the paper, preview an equation under the cursor, or follow a citation back to its bibliography entry.

Each [stable release](https://github.com/Klawens/LumenTex/releases/latest) includes both Mac and Windows downloads. Each platform keeps its version number until its build changes. [Release checklist](docs/releases.md)

## macOS 3.0.3

- **Choose your layout.** Use the two toolbar buttons to place source and PDF side by side or stack them vertically. Click the same button again to swap the panes. LumenTex remembers your choice.
- **Find and replace across files.** Press ⌘F in the source editor. Match case, find whole words, use regular expressions and preserve capitalization. Choose **Project…** to review matches by file and line, then replace only the checked items. Save All writes changes to disk.

[Search examples](docs/guide.md#macos-303) · Windows x64 stays on 3.0.2.

## macOS and Windows 3.0.2

- Click the online total to see counts by platform and version. Unidentified sessions are listed separately.
- Open the lightbulb panel to request a feature or report a bug. Choose the affected platform, Mac or Windows.
- Open **Release Notes** from an update prompt to read the matching GitHub release. Each platform checks for its own packages.
- The interface defaults to English and preserves saved language preferences.

### Windows portable edition

- Starting in 3.0.2, download and verify updates in the app, then choose **Install and restart**. The installer backs up the program and preserves `data/`. If upgrading from 3.0.1, extract the ZIP manually.
- Resize the file tree and outline independently. Press F10 to access the menus.
- Export a project through **File → Export as ZIP**. Launching again restores the existing window.
- [Klawens](https://github.com/Klawens) maintains LumenTex with Windows co-maintainer [ZhongWang](https://github.com/zhongwang-boy).

## Public feedback board

Click the **lightbulb beside the online count** to see pending feedback and completed requests. A green dot marks the version that shipped a change.

Enter up to 300 characters and press Return to review the message. **Confirming makes your message public.** You cannot edit or withdraw it. Leave out personal details and manuscript text. [How the board works](docs/guide.md#feature-requests)

## Stay with your paragraph

- **Read both ways.** Click the chain between the panes to link scrolling by relative position. Follow a PDF citation, then use the blue arrow to return at the same zoom.
- **Preview in place.** Hover over a reference such as `\ref{fig:results}` to inspect a figure, table or equation without leaving the source.
- **Edit one sentence at a time.** Use **Format** on a selection or the current file, then click a line number to select the whole line.

Choose English, Simplified Chinese, Japanese, Korean or German from the globe. Check for updates on launch, hourly or manually.

**Windows** · Extract the entire ZIP into a writable folder and launch LumenTex.exe. Keep the adjacent `data/` folder private because it may contain manuscript history. [Windows guide](windows/README.md)

## Get started

1. **Install** the [macOS app](https://github.com/Klawens/LumenTex/releases/tag/v3.0.3) and a TeX distribution. The download requires Apple silicon and macOS 14 or later. It is ad hoc signed and has not been notarized by Apple.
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
