"""Windows portable updates. The swap runs from a private copy of Python, outside runtime/."""
import ast
import hashlib
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import time
import zipfile


LAUNCHER = "LumenTex.exe"
FILES = (LAUNCHER, "runtime", "NOTICES.md", "gpl-3.0.txt", "lgpl-3.0.txt", "XCharter-LICENSE.txt")
MAX_ZIP = 150_000_000
MAX_EXPANDED = 650_000_000


def inspect_package(package, version):
    """Accept only the portable layout. Never allow a release to populate data/."""
    names = set()
    size = 0
    if len(package.infolist()) > 10000:
        raise ValueError("Too many ZIP entries")
    for item in package.infolist():
        if item.orig_filename != item.filename:
            raise ValueError("Ambiguous ZIP path")
        parts = item.filename.removesuffix("/").split("/")
        if parts == ["LumenTex"] and item.is_dir():
            continue
        key = item.filename.rstrip("/").casefold()
        size += item.file_size
        if (len(parts) < 2 or parts[0] != "LumenTex" or parts[1] not in FILES
                or (parts[1] != "runtime" and (len(parts) != 2 or item.is_dir()))
                or any(not p or p in (".", "..") or p.endswith((".", " "))
                       or "\\" in p or ":" in p or os.path.isreserved(p) for p in parts)
                or key in names or size > MAX_EXPANDED or item.flag_bits & 1
                or stat.S_ISLNK(item.external_attr >> 16)):
            raise ValueError("Invalid Windows ZIP entry")
        names.add(key)
    required = (LAUNCHER, "runtime/python.exe", "runtime/lumentex.py",
                "runtime/services.py", "runtime/languages.json")
    for path in required:
        if package.getinfo("LumenTex/" + path).file_size <= 0:
            raise ValueError("Incomplete Windows package")
    with package.open("LumenTex/" + LAUNCHER) as exe:
        if exe.read(2) != b"MZ":
            raise ValueError("Invalid Windows launcher")
    source = package.read("LumenTex/runtime/services.py")
    versions = [node.value.value for node in ast.parse(source).body
                if isinstance(node, ast.Assign) and isinstance(node.value, ast.Constant)
                and any(isinstance(t, ast.Name) and t.id == "VERSION" for t in node.targets)]
    if versions != [version]:
        raise ValueError("Windows package version mismatch")
    return size


def prepare(archive, version, digest, root):
    """Check the cached file again and stage on the installation volume."""
    cache = root / "data/cache/updates"
    if (archive.resolve().parent.parent != cache or archive.name != f"LumenTex-{version}-Windows-x64.zip"
            or not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version)
            or archive.stat().st_size > MAX_ZIP):
        raise ValueError("Unexpected update path")
    with archive.open("rb") as stream:
        if "sha256:" + hashlib.file_digest(stream, "sha256").hexdigest() != digest:
            raise ValueError("Checksum mismatch")
        stream.seek(0)
        with zipfile.ZipFile(stream) as package:
            size = inspect_package(package, version)
            if shutil.disk_usage(cache).free < size + 64_000_000:
                raise OSError("Insufficient disk space")
            job = Path(tempfile.mkdtemp(prefix="install-", dir=cache))
            package.extractall(job)
    return job


def fingerprint(folder):
    digest = hashlib.sha256()
    for path in sorted(folder.rglob("*")):
        if path.is_symlink() or path.is_junction():
            raise ValueError("Link in update")
        if path.is_file():
            digest.update(path.relative_to(folder).as_posix().encode("utf-8") + b"\0")
            with path.open("rb") as source:
                digest.update(hashlib.file_digest(source, "sha256").digest())
    return digest.hexdigest()


def start_helper(root, job, current, language):
    # Running the installed interpreter in place would lock its DLLs during replacement.
    if (job.resolve().parent != root / "data/cache/updates"
            or not (root / LAUNCHER).is_file() or (root / "runtime").resolve() != root / "runtime"):
        raise ValueError("Unexpected installation path")
    runner = job / "runner"
    runner.mkdir()
    for path in (root / "runtime").iterdir():
        if path.is_file() and (path.suffix in (".dll", ".pyd", "._pth", ".zip")
                               or path.name in ("python.exe", "updater.py")):
            shutil.copy2(path, runner / path.name)
    checksum = fingerprint(job / "LumenTex")
    args = [runner / "python.exe", "-I", "-B", "-X", "utf8", runner / "updater.py",
            str(os.getpid()), current, checksum, language]
    with (job / "install.log").open("wb") as log:
        proc = subprocess.Popen(args, cwd=runner, stdin=subprocess.PIPE, stdout=log, stderr=log,
                                creationflags=subprocess.CREATE_NO_WINDOW)
    try:
        deadline = time.monotonic() + 12
        while not (job / "ready").exists():
            if proc.poll() is not None or time.monotonic() > deadline:
                raise RuntimeError(f"Installer unavailable: {job / 'install.log'}")
            time.sleep(0.05)
        return proc
    except BaseException:
        proc.stdin.close()
        raise


def move(source, target):
    # Antivirus scans and DLL unloading can briefly hold files after process exit.
    for attempt in range(30):
        try:
            source.rename(target)
            return
        except PermissionError:
            if attempt == 29:
                raise
            time.sleep(0.1)


def launch(root):
    return subprocess.Popen([root / LAUNCHER], cwd=root, stdin=subprocess.DEVNULL,
                            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def check_start(process):
    """Wait for the new process's Qt main window; a launcher error box isn't success."""
    import ctypes
    from ctypes import wintypes as wt
    user = ctypes.windll.user32
    visible = []

    @ctypes.WINFUNCTYPE(wt.BOOL, wt.HWND, wt.LPARAM)
    def visit(hwnd, _):
        pid = wt.DWORD()
        handle = wt.HWND(hwnd)
        user.GetWindowThreadProcessId(handle, ctypes.byref(pid))
        if pid.value == process.pid and user.IsWindowVisible(handle):
            name = ctypes.create_unicode_buffer(256)
            user.GetClassNameW(handle, name, len(name))
            visible.append(name.value)
        return True

    deadline = time.monotonic() + 60
    while process.poll() is None:
        visible.clear()
        user.EnumWindows(visit, 0)
        if any(name.startswith("Qt") and "QWindow" in name for name in visible):
            return
        if time.monotonic() >= deadline:
            # Never terminate a potentially usable editor or a user-owned process.
            if any(name != "#32770" for name in visible):
                return
            process.terminate()
            process.wait(timeout=10)
            break
        time.sleep(0.2)
    raise RuntimeError("New application did not start")


def replace_program(root, job, current):
    """Move only program files. Leave data/ and unrelated files in place."""
    stage = job / "LumenTex"
    backups = root / "data/backups/updates"
    backups.mkdir(parents=True, exist_ok=True)
    if backups.resolve() != backups:
        raise ValueError("Invalid backup location")
    prefix = f"LumenTex-{current}-{time.strftime('%Y%m%d-%H%M%S')}-"
    backup = Path(tempfile.mkdtemp(prefix=prefix, dir=backups))
    print("Backup:", backup, flush=True)
    saved, installed = [], []
    process = None
    try:
        # Remove the launcher first and publish it last to avoid a mixed installation.
        for name in FILES:
            if (root / name).exists():
                move(root / name, backup / name)
                saved.append(name)
        for name in reversed(FILES):
            if (stage / name).exists():
                move(stage / name, root / name)
                installed.append(name)
        process = launch(root)
        check_start(process)
    except Exception:
        if process is not None and process.poll() is None:
            raise RuntimeError("Application still running; automatic restore unsafe")
        for name in reversed(installed):
            move(root / name, stage / name)
        for name in reversed(saved):
            move(backup / name, root / name)
        raise
    return backup


def main():
    import _winapi as win
    import ctypes
    import traceback

    job = Path(__file__).resolve().parents[1]
    root = job.parents[3]
    pid, current, checksum, language = sys.argv[1:]
    if job.parent != root / "data/cache/updates" or not job.name.startswith("install-"):
        raise ValueError("Unexpected update directory")
    parent = win.OpenProcess(0x00100000, False, int(pid))  # SYNCHRONIZE
    try:
        (job / "ready").touch()
        if sys.stdin.buffer.readline() != b"install\n":
            return
        if win.WaitForSingleObject(parent, 30000) != 0:
            print("Parent is still running. No files changed.", flush=True)
            return 1
    finally:
        win.CloseHandle(parent)
    try:
        if fingerprint(job / "LumenTex") != checksum:
            raise ValueError("Staged package changed")
        replace_program(root, job, current)
        print("Update complete", flush=True)
    except Exception:
        traceback.print_exc()
        sys.stderr.flush()
        text = ("安装未完成。请检查更新日志和 data\\backups\\updates 中的备份。"
                if language == "zh" else "Update failed. Check the log and data\\backups\\updates.")
        if (root / LAUNCHER).is_file() and (root / "runtime" / "services.py").is_file():
            try:
                launch(root)
            except OSError:
                traceback.print_exc()
        ctypes.windll.user32.MessageBoxW(None, text + "\n" + str(job / "install.log"), "LumenTex", 0x10)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
