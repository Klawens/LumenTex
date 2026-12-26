# Building the portable Windows x64 preview

Use Python 3, LLVM tools on PATH (clang, llvm-dlltool, llvm-rc and lld-link), and TeX Live with XCharter. Use an empty build directory. Place the official Python 3.13.12 amd64 embeddable ZIP there as python.zip, GPL v3 and LGPL v3 from GNU as gpl-3.0.txt and lgpl-3.0.txt, and a 256px PNG copy of docs/images/icon.png as icon.png.

```sh
python3 -m pip download --dest "$BUILD" --platform win_amd64 --python-version 3.13 --only-binary=:all: PySide6_Essentials==6.9.2 shiboken6==6.9.2 pypdfium2==5.16.0
python3 windows/package.py "$BUILD" "$OUTPUT"
```

The packager checks pinned input hashes, compiles the GUI launcher and embeds the same five-language catalog as the Mac app. See [distribution notes](NOTICES.md). The archive is unsigned and has not been launched on Windows.

Run the offline regression suite with Python 3.13 from the repository root:

```sh
python3 -B -m unittest discover -s windows -v
```

The real equation test requires pdfLaTeX, standalone and the math packages used by the app. The Codex tests use simulated events only.
