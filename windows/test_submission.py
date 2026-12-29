"""Check submission ZIPs in disposable projects. The menu test uses the Windows bundle."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import services as svc


class ProjectTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.base = Path(tmp.name)
        self.root = self.base / "Paper.v2"
        self.root.mkdir()
        self.enterContext(patch.object(svc, "DATA", self.base / "data"))
        self.enterContext(patch.object(svc, "LEGACY_DATA", self.base / "legacy"))
        self.enterContext(patch.dict(os.environ))
        self.enterContext(patch.object(tempfile, "tempdir", None))
        svc.prepare_storage()

    def write(self, name, data):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
        return path


class ArchiveTests(ProjectTest):
    def test_full_project_and_filtered_outputs(self):
        included = [
            "main.tex", "main.pdf", "main.bbl", "refs.bib", "layout.cls", "style.sty",
            "figures/图 1.png", "数据/appendix.tex", "data/table.csv", "attachments/raw.zip",
            "source/code.py", "custom.bst", "support/other.BBL", "format.sty", ".latexmkrc",
        ]
        excluded = [
            "main.AUX", "main.log", "main.synctex.gz", "main.blg", "main.run.xml", "main.bcf",
            "cache.fdb_latexmk", "source/__pycache__/code.pyc", ".git/config", ".history/old.tex",
            ".lumentex/history/old.zip", "数据/appendix.aux", "paper.tex~", "Thumbs.db",
        ]
        for name in included + excluded:
            self.write(name, name.encode())
        (self.root / "empty").mkdir()
        dest = self.write("投稿.ZIP", b"previous")
        self.assertEqual(svc.export_zip(self.root, dest), dest)
        with ZipFile(dest) as z:
            self.assertIsNone(z.testzip())
            self.assertCountEqual(z.namelist(), included + ["empty/"])
            for name in included:
                self.assertEqual(z.read(name), name.encode())

    def test_skip_storage_and_unmatched_bibliographies(self):
        self.root = self.base
        svc.data_dir("history", "project").joinpath("old.zip").write_bytes(b"old")
        svc.LEGACY_DATA.mkdir()
        (svc.LEGACY_DATA / "old.pdf").write_bytes(b"private")
        main = self.write("src/paper.tex", b"source")
        self.write("src/paper.pdf", b"final")
        dest = self.root / "export.zip"
        stage = svc.data_dir("builds", svc.project_id(self.root), "a" * 32, "src")
        (stage / "paper.pdf").write_bytes(b"old pdf")
        (stage / "paper.bbl").write_bytes(b"shadow")
        svc.export_zip(self.root, dest, main)
        with ZipFile(dest) as z:
            self.assertEqual(set(z.namelist()), {"Paper.v2/", "src/paper.tex", "src/paper.pdf"})
        (stage / "paper.pdf").write_bytes(b"final")
        svc.export_zip(self.root, dest, main)
        with ZipFile(dest) as z:
            self.assertEqual(z.read("src/paper.bbl"), b"shadow")
        self.write("src/paper.bbl", b"authored")
        svc.export_zip(self.root, dest, main)
        with ZipFile(dest) as z:
            self.assertEqual(z.read("src/paper.bbl"), b"authored")
            self.assertEqual(z.namelist().count("src/paper.bbl"), 1)

    def test_cancel_and_failure_preserve_existing_destination(self):
        self.write("main.tex", b"source")
        dest = self.base / "existing.zip"
        dest.write_bytes(b"old copy")
        stop = threading.Event()
        stop.set()
        self.assertIsNone(svc.export_zip(self.root, dest, stop=stop))
        self.assertEqual(dest.read_bytes(), b"old copy")
        with patch.object(ZipFile, "write", side_effect=PermissionError("blocked")):
            with self.assertRaises(PermissionError):
                svc.export_zip(self.root, dest)
        self.assertEqual(dest.read_bytes(), b"old copy")
        self.assertFalse(list(self.base.glob(".lumentex-*.tmp")))
        with self.assertRaises(ValueError):
            svc.export_zip(self.root, self.root / "main.tex")
        self.assertEqual((self.root / "main.tex").read_bytes(), b"source")


class CompileTests(ProjectTest):
    @unittest.skipUnless(shutil.which("pdflatex.exe") and shutil.which("bibtex.exe"), "Requires TeX Live")
    def test_recompile_extracted_submission(self):
        main = self.write("main.tex", br"""\documentclass{sample}
\usepackage{demo}
\begin{document}
\input{sections/intro}
\includegraphics[width=1cm]{images/logo.png}
\bibliographystyle{plain}
\bibliography{refs}
\end{document}
""")
        self.write("sample.cls", br"\ProvidesClass{sample}\LoadClass{article}")
        self.write("demo.sty", br"\ProvidesPackage{demo}\RequirePackage{graphicx}")
        self.write("sections/intro.tex", br"\section{Test}Example \cite{sample}.")
        self.write("refs.bib", b"@book{sample, author={A. Writer}, title={Sample}, year={2025}, publisher={Press}}")
        self.write("images/logo.png", (Path(__file__).resolve().parents[1] / "docs/images/icon.png").read_bytes())
        logs = []
        try:
            stage, pdf = svc.compile_project(self.root, main, "pdflatex", {}, threading.Event(), logs.append)
        except RuntimeError:
            self.fail("\n".join(logs)[-850:])
        self.assertFalse(main.with_suffix(".bbl").exists())
        target = self.base / "submission.zip"
        svc.export_zip(self.root, target, main)
        extracted = self.base / "extracted"
        with ZipFile(target) as z:
            self.assertIsNone(z.testzip())
            self.assertEqual(z.read("main.bbl"), (stage / "main.bbl").read_bytes())
            self.assertEqual(z.read("main.pdf"), pdf.read_bytes())
            z.extractall(extracted)
        (extracted / "main.pdf").unlink()
        for _ in range(2):
            p = subprocess.run(
                ["pdflatex.exe", "-no-shell-escape", "-interaction=nonstopmode", "-halt-on-error", "main.tex"],
                cwd=extracted, env=svc.tex_environment(), stdin=subprocess.DEVNULL,
                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, creationflags=svc.NO_WINDOW, timeout=60,
            )
            self.assertEqual(p.returncode, 0, p.stdout[-640:])
        self.assertNotIn(b"undefined references", p.stdout)
        self.assertTrue((extracted / "main.pdf").read_bytes().startswith(b"%PDF"))


@unittest.skipUnless(os.name == "nt" and (svc.BASE / "languages.json").is_file(), "Requires Windows bundle")
class ExportMenuTests(ProjectTest):
    def test_windows_menu_and_save_flow(self):
        import lumentex as lt

        app = lt.app = lt.QApplication.instance() or lt.QApplication(["zip-test"])
        app.setQuitOnLastWindowClosed(False)
        lt.worker = lt.Bridge()
        lt.prefs = lt.local_preferences()
        lt.prefs.setValue("share", False)
        lt.prefs.setValue("quit", True)
        lt.language = "zh"
        self.enterContext(patch.object(lt.Window, "pulse"))
        self.enterContext(patch.object(lt.Window, "latest"))
        self.enterContext(patch.object(lt.QSystemTrayIcon, "show"))
        show = lt.QProgressDialog.show

        def show_hidden(dialog):
            dialog.setAttribute(lt.Qt.WA_DontShowOnScreen)
            show(dialog)

        self.enterContext(patch.object(lt.QProgressDialog, "show", show_hidden))
        errors = []
        self.enterContext(patch.object(sys, "excepthook", lambda t, e, tb: errors.append(str(e))))
        reports = self.enterContext(patch.object(lt, "report"))
        question = self.enterContext(patch.object(lt.QMessageBox, "question"))
        chooser = self.enterContext(patch.object(lt.QFileDialog, "getSaveFileName"))
        win = lt.Window()
        win.setAttribute(lt.Qt.WA_DontShowOnScreen)
        win.show()
        app.processEvents()
        menus = win.menu.actions()
        file_menu = menus[0].menu()
        self.assertEqual(file_menu.title(), "文件")
        action, = [a for a in file_menu.actions() if a.text() == "导出为 ZIP…"]
        action.trigger()
        reports.assert_called_once_with("No project open")
        reports.reset_mock()
        main = self.write("main.tex", br"\documentclass{article}")
        ref = self.write("refs.bib", b"existing")
        win.open_root(self.root)
        editor = win.current()
        editor.appendPlainText("latest text")
        bib = win.open(ref)
        bib.appendPlainText("latest reference")
        question.return_value = lt.QMessageBox.Cancel
        action.trigger()
        question.assert_called_once()
        chooser.assert_not_called()
        self.assertTrue(editor.document().isModified() and bib.document().isModified())
        self.assertNotIn(b"latest", main.read_bytes())
        question.return_value = lt.QMessageBox.Save
        old = main.read_bytes()
        main.write_bytes(b"external change")
        action.trigger()
        reports.assert_called_once_with("The file has changed on disk.")
        self.assertEqual(main.read_bytes(), b"external change")
        chooser.assert_not_called()
        main.write_bytes(old)
        reports.reset_mock()
        chooser.return_value = (str(self.base / "投稿稿件"), "ZIP (*.zip)")
        target = self.base / "投稿稿件.zip"
        action.trigger()
        self.assertFalse(errors, errors)
        self.assertEqual(Path(chooser.call_args.args[2]), self.base / "Paper.v2.zip")
        self.assertEqual(chooser.call_args.args[3], "ZIP (*.zip)")
        end = time.monotonic() + 10
        while str(target) not in win.status.text() and time.monotonic() < end:
            app.processEvents()
            time.sleep(0.01)
        self.assertFalse(errors, errors)
        reports.assert_not_called()
        self.assertTrue(target.is_file())
        with ZipFile(target) as z:
            self.assertIn(b"latest text", z.read("main.tex"))
            self.assertIn(b"latest reference", z.read("refs.bib"))
        self.assertFalse(editor.document().isModified() or bib.document().isModified())
        question.reset_mock()
        original_zip = target.read_bytes()
        question.return_value = lt.QMessageBox.Cancel
        action.trigger()
        question.assert_called_once()
        self.assertIn(str(target), question.call_args.args[2])
        self.assertEqual(target.read_bytes(), original_zip)
        question.reset_mock()
        chooser.return_value = ("", "")
        action.trigger()
        question.assert_not_called()
        chooser.return_value = (str(self.base / "error.zip"), "ZIP (*.zip)")
        with patch.object(svc, "export_zip", side_effect=OSError("test failure")):
            action.trigger()
            end = time.monotonic() + 5
            while not reports.called and time.monotonic() < end:
                app.processEvents()
                time.sleep(0.01)
        reports.assert_called_once_with("ZIP 导出失败。\ntest failure")
        self.assertFalse((self.base / "error.zip").exists())
        self.assertFalse(errors, errors)
        win.close()
        app.processEvents()
        lt.prefs.sync()


if __name__ == "__main__":
    unittest.main(verbosity=2)
