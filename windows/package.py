"""Build a portable Windows x64 ZIP using LLVM and pinned wheels."""

from pathlib import Path
import hashlib
import json
import shutil
import subprocess
import sys
import zipfile

root = Path(__file__).resolve().parents[1]
build = Path(sys.argv[1]).resolve()
dest = Path(sys.argv[2]).resolve()
out = build / "LumenTex"
runtime = out / "runtime"
runtime.mkdir(parents=True, exist_ok=True)
pins = {
    "python.zip": "76f238f606250c87c6beac75dccd35ee99070a13490555936abb6cb64ecce3d0",
    "pypdfium2": "20b6c37a2e88c2f8a446f4c64fa782fb55851202026bff743583be7ea7be47dc",
    "pyside6": "b2f746f795138ac63eb173f9850a6db293461a1b6ce22cf6dafac7d194a38951",
    "shiboken6": "68c33d565cd4732be762d19ff67dfc53763256bac413d392aa8598b524980bc4",
}
for prefix, digest in pins.items():
    file = next(build.glob(prefix + ("*whl" if prefix != "python.zip" else "")))
    if hashlib.sha256(file.read_bytes()).hexdigest() != digest:
        raise ValueError(file.name)
    with zipfile.ZipFile(file) as archive:
        for name in archive.namelist():
            if name.startswith("PySide6/") and not (
                name.startswith(
                    (
                        "PySide6/plugins/platforms/qwindows.",
                        "PySide6/plugins/imageformats/",
                        "PySide6/plugins/styles/",
                        "PySide6/support/",
                    )
                )
                or name.split("/")[-1]
                in (
                    "QtCore.pyd",
                    "QtGui.pyd",
                    "QtWidgets.pyd",
                    "Qt6Core.dll",
                    "Qt6Gui.dll",
                    "Qt6Widgets.dll",
                    "Qt6Svg.dll",
                    "Qt6Network.dll",
                    "Qt6OpenGL.dll",
                    "Qt6PrintSupport.dll",
                    "pyside6.abi3.dll",
                    "__init__.py",
                    "_config.py",
                    "_git_shiboken_module_version.py",
                )
                or (name.count("/") == 1 and not name.startswith("PySide6/Qt") and name.endswith(".dll"))
            ):
                continue
            if name.endswith(("qpdf.dll", ".lib", ".pyi")):
                continue
            archive.extract(name, runtime)
for name in (
    "lumentex.py", "editorial.py", "workspace.py", "sheets.py", "updater.py",
    "services.py", "equations.py", "formatting.py", "references.py", "pdflinks.py",
):
    source = (root / "windows" / name).read_bytes()
    compile(source, name, "exec")
    (runtime / name).write_bytes(source)
for name in ("gpl-3.0.txt", "lgpl-3.0.txt"):
    shutil.copyfile(build / name, out / name)
shutil.copyfile(root / "windows/NOTICES.md", out / "NOTICES.md")
for style in ("Roman", "Italic", "Bold", "BoldItalic"):
    name = "XCharter-" + style + ".otf"
    shutil.copyfile(subprocess.check_output(["kpsewhich", name], text=True).strip(), runtime / name)
texmf = Path(subprocess.check_output(["kpsewhich", "-var-value=TEXMFDIST"], text=True).strip())
shutil.copyfile(texmf / "doc/fonts/xcharter/README", out / "XCharter-LICENSE.txt")
shutil.copyfile(root / "docs/images/icon.png", runtime / "icon.png")
s = (root / "Sources/LumenTexCore/Services/InterfaceLanguage.swift").read_text()
lines = s.split('let rows = """\n')[1].split('\n"""')[0].splitlines()
(runtime / "languages.json").write_text(
    json.dumps({line.split("|")[0]: line.split("|") for line in lines})
)
for dll, functions in [
    ("kernel32", "GetModuleFileNameW LoadLibraryExW GetProcAddress ExitProcess"),
    ("user32", "MessageBoxW"),
]:
    (build / (dll + ".def")).write_text(
        "LIBRARY " + dll + ".dll\nEXPORTS\n" + "\n".join(functions.split()) + "\n"
    )
    subprocess.run(
        ["llvm-dlltool", "-m", "i386:x86-64", "-d", dll + ".def", "-l", dll + ".lib"],
        cwd=build,
        check=True,
    )
img = (build / "icon.png").read_bytes()
(build / "icon.ico").write_bytes(
    bytes.fromhex("0000010001000000000001002000")
    + len(img).to_bytes(4, "little")
    + bytes.fromhex("16000000")
    + img
)
(build / "app.rc").write_text('1 ICON "icon.ico"\n')
subprocess.run(["llvm-rc", "/FO", "app.res", "app.rc"], cwd=build, check=True)
subprocess.run(
    [
        "clang",
        "--target=x86_64-pc-windows-msvc",
        "-Oz",
        "-fno-stack-protector",
        "-c",
        str(root / "windows/launcher.c"),
        "-o",
        "app.obj",
    ],
    cwd=build,
    check=True,
)
subprocess.run(
    [
        "lld-link",
        "/entry:start",
        "/subsystem:windows",
        "/nodefaultlib",
        "/machine:x64",
        "/out:LumenTex/LumenTex.exe",
        "app.obj",
        "app.res",
        "kernel32.lib",
        "user32.lib",
    ],
    cwd=build,
    check=True,
)
shutil.make_archive(str(dest / "LumenTex-3.0.1-Windows-x64"), "zip", build, "LumenTex")
