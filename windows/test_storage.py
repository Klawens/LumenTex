"""Offline storage tests. Use the bundled interpreter for the Qt preferences check."""
import hashlib
import io
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import zipfile

import services as svc

# The embedded interpreter omits the script directory. Keep its runtime first.
if __name__ == "__main__":
    sys.path.append(str(Path(__file__).resolve().parent))
import import_storage as migrate


class StorageTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.data = self.root / "test install" / "data"
        self.legacy = self.root / "legacy"
        self.enterContext(patch.object(svc, "DATA", self.data))
        self.enterContext(patch.object(svc, "LEGACY_DATA", self.legacy))
        self.enterContext(patch.dict(os.environ))
        self.enterContext(patch.object(tempfile, "tempdir", None))
        svc.prepare_storage()

    def test_local_paths(self):
        for part in ("config", "history", "builds", "cache", "temp", "logs"):
            self.assertTrue((self.data / part).is_dir())
        self.assertEqual(Path(tempfile.gettempdir()), self.data / "temp")
        env = svc.tex_environment(openout_any="p")
        for key in ("TEMP", "TMP", "TMPDIR", "PAR_GLOBAL_TMPDIR"):
            self.assertEqual(Path(env[key]), self.data / "temp")
        self.assertEqual(env["openout_any"], "p")
        for key in ("TEXMFVAR", "TECTONIC_CACHE_DIR"):
            self.assertTrue(Path(env[key]).is_relative_to(self.data / "cache"))
        self.assertFalse(self.legacy.exists())
        if shutil.which("kpsewhich.exe"):
            for key in ("TEXMFVAR", "TEXMFCACHE"):
                path = subprocess.check_output(
                    ["kpsewhich.exe", "--var-value=" + key], env=env, text=True, timeout=15
                ).strip().split(os.pathsep)[0]
                self.assertEqual(Path(path), self.data / "cache" / "texlive")

    def test_disabled_fallback(self):
        blocker = self.root / "blocked"
        blocker.write_text("test")
        with patch.object(svc, "DATA", blocker), self.assertRaises(OSError):
            svc.prepare_storage()
        self.assertFalse(self.legacy.exists())

    def test_project_does_not_snapshot_own_data(self):
        main = self.root / "main.tex"
        main.write_text("sample")
        log = self.root / "main.log"
        log.write_text("output")
        (self.data / "builds" / "shadow.log").write_text("private")
        (self.data / "config" / "local.ini").write_text("private")
        self.legacy.mkdir()
        (self.legacy / "ignore.tex").write_text("private")
        self.assertEqual(list(svc.walk(self.root)), [main])
        self.assertEqual(list(svc.walk(self.root, auxiliary=True)), [log])
        self.assertEqual(list(svc.walk(self.data / "builds", auxiliary=True)), [])
        for _ in range(2):
            saved = svc.snapshot(self.root, "Original")
            self.assertTrue(saved.is_relative_to(self.data / "history"))
            with zipfile.ZipFile(saved) as z:
                self.assertEqual(z.namelist(), ["main.tex"])
                self.assertEqual(z.read("main.tex"), b"sample")

    @unittest.skipUnless(os.name == "nt" and (svc.BASE / "languages.json").is_file(), "Requires Windows bundle")
    def test_reopen_preferences(self):
        from lumentex import local_preferences, QSettings

        previous = QSettings(str(self.root / "previous.ini"), QSettings.IniFormat)
        previous.setValue("theme", "Nature Dark")
        previous.setValue("editorPx", 18)
        previous.setValue("recent", str(self.root / "示例工程"))
        previous.setValue("project/history", True)
        previous.sync()
        local = local_preferences()
        local.setValue("theme", "Apple White")
        self.assertEqual(migrate.import_preferences(previous, local), 3)
        self.assertEqual(migrate.import_preferences(previous, local), 0)
        self.assertEqual(previous.value("theme"), "Nature Dark")
        self.assertEqual(Path(local.fileName()), self.data / "config" / "LumenTex.ini")
        code = (
            "import sys, services as s; from pathlib import Path; s.DATA=Path(sys.argv[1]);"
            "import lumentex as lt; p=lt.prefs; assert not p.fallbacksEnabled();"
            "assert p.value('theme')=='Apple White' and p.value('editorPx',0,int)==18;"
            "assert p.value('project/history',False,bool) and p.value('recent')==sys.argv[2]"
        )
        subprocess.run(
            [sys.executable, "-B", "-X", "utf8", "-c", code, str(self.data), previous.value("recent")],
            check=True, timeout=15,
        )

    def test_import_never_replaces_existing_files(self):
        project = "a" * 24
        for name in (Path("builds") / project / ("b" * 32) / "main.tex",
                     Path("history") / project / "sample.zip"):
            source = self.legacy / name
            source.parent.mkdir(parents=True)
            source.write_bytes(b"old")
            (source.parents[1] / "ignore.tmp").write_bytes(b"ignore")
            target = self.data / name
            self.assertEqual(migrate.copy_files(self.legacy, self.data, name.parts[0]), 1)
            self.assertEqual(target.read_bytes(), b"old")
            target.write_bytes(b"current")
            self.assertEqual(migrate.copy_files(self.legacy, self.data, name.parts[0]), 0)
            self.assertEqual(source.read_bytes(), b"old")
            self.assertEqual(target.read_bytes(), b"current")
        self.assertFalse(list(self.data.rglob("ignore.tmp")))

    def test_local_update_cache(self):
        from threading import Event
        payload = b"test"
        name = "LumenTex-9.0.0-Windows-x64.zip"
        url = svc.REPO + "/releases/download/v9.0.0/" + name
        asset = dict(name=name, size=len(payload), browser_download_url=url,
                     digest="sha256:" + hashlib.sha256(payload).hexdigest())
        cancel = Event()
        cancel.set()
        with patch.object(svc.urllib.request, "urlopen", return_value=io.BytesIO(payload)):
            with self.assertRaises(InterruptedError):
                svc.download(asset, cancel)
            self.assertFalse(list(self.data.rglob(name)))
        with patch.object(svc.urllib.request, "urlopen", return_value=io.BytesIO(payload)) as get:
            path = svc.download(asset)
            self.assertEqual(svc.download(asset), path)
            get.assert_called_once()
        self.assertTrue(path.is_relative_to(self.data / "cache" / "updates"))
        self.assertEqual(path.read_bytes(), payload)
        path.write_bytes(b"bad!")
        with patch.object(svc.urllib.request, "urlopen", return_value=io.BytesIO(b"bad!")):
            with self.assertRaises(ValueError):
                svc.download(asset)


if __name__ == "__main__":
    unittest.main(verbosity=2)
