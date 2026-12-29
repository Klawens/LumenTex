import unittest
from unittest.mock import patch, Mock
from pathlib import Path
import tempfile
import hashlib
import zipfile
import services
import updater


def release(version, platform="Windows-x64"):
    name = f"LumenTex-{version}-{platform}.zip"
    url = f"{services.REPO}/releases/download/v{version}/{name}"
    return dict(tag_name="v"+version, draft=False, prerelease=False,
                assets=[dict(name=name, browser_download_url=url)])


class UpdateTests(unittest.TestCase):
    def test_skip_mac_and_preview(self):
        items = [release("3.0.2", "macOS-arm64"), release("3.0.1"),
                 dict(release("3.1.0"), prerelease=True), dict(release("3.2.0"), draft=True)]
        self.assertIsNone(services.windows_update(items))

    def test_select_highest_windows_version(self):
        items = [release("3.2.0", "macOS-arm64"), release("3.1.10"), release("3.1.9")]
        self.assertEqual(services.windows_update(items)[0], "v3.1.10")
        items[1]["assets"][0]["browser_download_url"] = "https://example.invalid"
        self.assertEqual(services.windows_update(items)[0], "v3.1.9")


class PortableUpdateTests(unittest.TestCase):
    def setUp(self):
        self.root = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve()
        self.folder = self.root / "data/cache/updates/package"
        self.folder.mkdir(parents=True)
        self.archive = self.folder / "LumenTex-9.0.0-Windows-x64.zip"
        (self.root / "runtime").mkdir()
        (self.root / "LumenTex.exe").write_bytes(b"old")
        (self.root / "runtime/services.py").write_bytes(b"old code")
        (self.root / "data/private").write_bytes(b"keep")
        (self.root / "paper.tex").write_bytes(b"paper")

    def package(self, extra=None, version="9.0.0"):
        with zipfile.ZipFile(self.archive, "w") as z:
            z.writestr("LumenTex/LumenTex.exe", b"MZtest")
            z.writestr("LumenTex/runtime/services.py", f'VERSION = "{version}"')
            for name in ("python.exe", "lumentex.py", "languages.json"):
                z.writestr("LumenTex/runtime/" + name, b"test")
            if extra:
                info = zipfile.ZipInfo()
                info.filename = extra
                z.writestr(info, b"bad")
        digest = "sha256:" + hashlib.sha256(self.archive.read_bytes()).hexdigest()
        return updater.prepare(self.archive, "9.0.0", digest, self.root)

    def assert_preserved(self):
        self.assertEqual((self.root / "data/private").read_bytes(), b"keep")
        self.assertEqual((self.root / "paper.tex").read_bytes(), b"paper")

    def test_invalid_layout_and_version(self):
        for path in ["LumenTex/data/private", "LumenTex/runtime/../../escape", "other/file",
                     "LumenTex/runtime/a:b", "LumenTex/runtime/CON", "LumenTex/runtime\\a"]:
            with self.subTest(path=path), self.assertRaises(ValueError):
                self.package(path)
        with self.assertRaises(ValueError):
            self.package(version="8.0.0")
        self.assert_preserved()

    def test_backup_and_swap(self):
        with patch.object(updater, "launch"), patch.object(updater, "check_start"):
            backup = updater.replace_program(self.root, self.package(), "3.0.1")
        self.assertEqual((backup / "LumenTex.exe").read_bytes(), b"old")
        self.assertEqual((backup / "runtime/services.py").read_bytes(), b"old code")
        self.assertEqual((self.root / "LumenTex.exe").read_bytes(), b"MZtest")
        self.assert_preserved()

    def test_failed_restart_restores_old_installation(self):
        with patch.object(updater, "launch", return_value=Mock(poll=lambda: 1)), \
                patch.object(updater, "check_start", side_effect=RuntimeError("failed")), \
                self.assertRaises(RuntimeError):
            updater.replace_program(self.root, self.package(), "3.0.1")
        self.assertEqual((self.root / "LumenTex.exe").read_bytes(), b"old")
        self.assertEqual((self.root / "runtime/services.py").read_bytes(), b"old code")
        self.assert_preserved()

    def test_locked_runtime_restores_launcher(self):
        move = updater.move
        def locked(source, target):
            if source == self.root / "runtime":
                raise PermissionError()
            move(source, target)
        with patch.object(updater, "move", side_effect=locked), self.assertRaises(PermissionError):
            updater.replace_program(self.root, self.package(), "3.0.1")
        self.assertEqual((self.root / "LumenTex.exe").read_bytes(), b"old")
        self.assert_preserved()
