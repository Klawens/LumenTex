"""Optional one-time import for the installed Windows copy. Never run by the app."""
import filecmp
from pathlib import Path
import re
import shutil
import tempfile


def import_preferences(source, destination):
    from PySide6.QtCore import QSettings

    source.setFallbacksEnabled(False)
    keys = source.allKeys()
    if source.status() != QSettings.NoError or destination.status() != QSettings.NoError:
        raise OSError("Cannot read preferences")
    added = 0
    for key in keys:
        if not destination.contains(key):
            destination.setValue(key, source.value(key))
            added += 1
    destination.sync()
    if destination.status() != QSettings.NoError:
        raise OSError("Cannot write portable preferences")
    return added


def linked(path):
    return path.is_symlink() or path.is_junction()


def copy_files(old, data, category):
    """Only import regular project snapshots or build runs. Ignore other application profiles."""
    source = old / category
    if linked(old) or linked(source) or not source.is_dir():
        return 0
    count = 0
    for project in source.iterdir():
        if linked(project) or not re.fullmatch("[0-9a-f]{24}", project.name) or not project.is_dir():
            continue
        for root, folders, files in project.walk():
            folders[:] = [
                name for name in folders
                if category == "builds" and not linked(root / name)
                and (root != project or re.fullmatch("[0-9a-f]{32}", name))
            ]
            for name in files:
                if category == "builds" and root == project:
                    continue
                if category == "history" and not name.lower().endswith(".zip"):
                    continue
                item = root / name
                if linked(item) or not item.is_file():
                    continue
                target = data / item.relative_to(old)
                if not target.resolve().is_relative_to(data.resolve()) or linked(target):
                    raise OSError("Destination points outside the data folder")
                if target.exists():
                    continue
                target.parent.mkdir(parents=True, exist_ok=True)
                with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as tmp:
                    pending = Path(tmp.name)
                try:
                    shutil.copy2(item, pending)
                    if not filecmp.cmp(item, pending, shallow=False):
                        raise OSError("Source changed during import")
                    pending.rename(target)  # On Windows rename refuses to replace an existing file.
                    count += 1
                finally:
                    pending.unlink(missing_ok=True)
    return count


def main():
    import winreg
    from lumentex import QSettings, prefs, svc

    svc.prepare_storage()
    registry_key = r"Software\LumenTex\LumenTex"
    try:
        key = winreg.OpenKey(winreg.HKEY_CURRENT_USER, registry_key, 0, winreg.KEY_READ)
    except FileNotFoundError:
        print("No former settings")
    else:
        key.Close()
        old = QSettings(QSettings.NativeFormat, QSettings.UserScope, "LumenTex", "LumenTex")
        print("Settings imported:", import_preferences(old, prefs))
        print("All source settings match:", all(
            old.value(k) == prefs.value(k) for k in old.allKeys()
        ))
    for category in ("history", "builds"):
        print(category, "imported:", copy_files(svc.LEGACY_DATA, svc.DATA, category))
    print("Local settings:", prefs.fileName())


if __name__ == "__main__":
    main()
