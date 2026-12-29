# LumenTex for Windows x64

Extract the complete archive to a writable folder and open `LumenTex.exe`.
Keep the `runtime` folder beside the launcher. Click the LumenTex wordmark
or press **F10** to open the menus. Use **Ctrl+O** to open a project folder,
**Ctrl+B** to build and **Ctrl+Q** to quit, including the tray process.
The editor and PDF preview share a workspace with a theme and type panel.
Minimize, maximize/restore and close are in the upper right.

Launching `LumenTex.exe` again brings the existing window or its active
dialog forward, even if the window was minimized or hidden in the tray.
Each installation runs one instance per Windows session. To start a
fresh instance, quit with **Ctrl+Q** or choose **Quit LumenTex** in the
tray menu.

## Portable storage

The app saves preferences in `data/config/LumenTex.ini` beside the launcher.
History, build copies, caches and temporary files live under `data/` too.
Keep this folder private. It can contain complete copies of manuscripts.
Source files and the final build PDF stay in the project. Temporary paths
and TeX cache overrides apply only to the app and its child processes.
If the folder is read-only, move the installation to a writable location.

The app leaves earlier registry settings and `%LOCALAPPDATA%\LumenTex` in place.
To copy missing preferences, snapshots and build files, close all instances,
back up `data/` and run the optional script from the source checkout. Set
`$app` to the extracted folder containing `LumenTex.exe`.

```powershell
& "$app\runtime\python.exe" -B -X utf8 .\windows\import_storage.py
```

## Files and Outline

Click either heading to toggle its list. With both lists open, drag the
divider up or down. The app remembers the height ratio across launches.
The outline initially shows the highest-level headings in the current file.
Click a heading to jump to its source and toggle its children.

## Submission ZIPs

Build first if you want the latest PDF. **File → Export as ZIP…** uses
the existing PDF and prompts you to save any modified tabs. Choose a
destination and filename. The default is `<project>.zip` beside the project.

The archive keeps project-relative paths, sources, figures, attachments
and bibliography files. When a main `.bbl` is missing, the exporter can
use a cached copy if that build's PDF matches the project PDF byte for byte.
It skips auxiliary files, app storage, links and dotfiles except `.latexmkrc`.
Check the archive before sharing it. Other files in the project, including
unrelated attachments and previous ZIPs, may be included.

## Online counts and feedback

Click the online total to see counts by platform and version or to turn
sharing off. Older responses that only include version counts still work.
When sharing is enabled, the client sends the platform, version and a
random session ID. Inactive sessions expire after 90 seconds.

Open the feedback board with the light bulb. Choose **Submit a feature
request** or **Report a bug**, then select Mac or Windows. Review the
platform, category and message before confirming. Submissions are public
and cannot be edited or withdrawn. Leave out personal details and paper text.

## Updating a portable installation

**Check for Updates** looks for a newer stable Windows x64 package.
**Release Notes** opens the matching GitHub release. **Download update**
caches the ZIP under `data/cache/updates/` and checks its size and SHA-256
against the release metadata. A verified cached download can be reused.
If the release has no digest, download it manually from its release page.

Save your edits and finish active tasks before choosing **Install and
restart**. The installer checks the ZIP layout and version, waits for the
old process to exit and moves the current program to a dated folder under
`data/backups/updates/`. It replaces the launcher, runtime and bundled
notices. Local program customizations are replaced. The existing `data/`
folder remains in place.

The installer attempts to restore the previous files if replacement or
startup fails. For manual recovery, close LumenTex, preserve `data/` and
check the installation log under `data/cache/updates/install-*/install.log`.
Restore a complete backup into a separate writable folder before copying
your existing `data/` there. The Windows archive is unsigned.

## Building the portable Windows release

Use Python 3, LLVM tools on PATH (clang, llvm-dlltool, llvm-rc and lld-link), and TeX Live with XCharter. Use an empty build directory. Place the official Python 3.13.12 amd64 embeddable ZIP there as python.zip, GPL v3 and LGPL v3 from GNU as gpl-3.0.txt and lgpl-3.0.txt, and a 256px PNG copy of docs/images/icon.png as icon.png.

```sh
python3 -m pip download --dest "$BUILD" --platform win_amd64 --python-version 3.13 --only-binary=:all: PySide6_Essentials==6.9.2 shiboken6==6.9.2 pypdfium2==5.16.0
python3 windows/package.py "$BUILD" "$OUTPUT"
```

The packager checks pinned input hashes, compiles the GUI launcher and embeds the same five-language catalog as the Mac app. See [distribution notes](NOTICES.md). The archive is unsigned.

## Regression tests

Run the offline regression suite with Python 3.13 from the repository root.

```sh
python3 -B -m unittest discover -s windows -v
```

The real equation test requires pdfLaTeX, standalone and the math packages used by the app. The Codex tests use simulated events only.

Tests that need the packaged Qt runtime skip during source-only discovery.
To exercise those checks against a newly extracted Windows build, run the
following commands from the checkout. The ZIP round trip uses pdfLaTeX
and BibTeX when available.

```powershell
& "$app\runtime\python.exe" -B -X utf8 .\windows\test_storage.py
& "$app\runtime\python.exe" -B -X utf8 .\windows\test_workspace.py
& "$app\runtime\python.exe" -B -X utf8 .\windows\test_submission.py
```
