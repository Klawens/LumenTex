"""Exercise startup and the sidebar with Qt from the extracted Windows bundle."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

import services as svc


@unittest.skipUnless(os.name == "nt" and (svc.BASE / "languages.json").is_file(), "Requires Windows bundle")
class WorkspaceTests(unittest.TestCase):
    def setUp(self):
        root = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(svc, "DATA", root / "data"))
        self.enterContext(patch.object(svc, "LEGACY_DATA", root / "old"))
        self.enterContext(patch.dict(os.environ))
        self.enterContext(patch.object(tempfile, "tempdir", None))
        svc.prepare_storage()
        import lumentex as lt

        self.lt = lt
        self.app = lt.app = lt.QApplication.instance() or lt.QApplication(["workspace-test"])
        self.app.setQuitOnLastWindowClosed(False)
        lt.worker = lt.Bridge()
        lt.prefs = lt.local_preferences()
        lt.prefs.setValue("share", False)
        lt.prefs.setValue("quit", True)
        self.enterContext(patch.object(lt.Window, "pulse"))
        self.enterContext(patch.object(lt.Window, "latest"))
        self.enterContext(patch.object(lt.QSystemTrayIcon, "show"))
        self.win = self.window()
        self.project = root / "Book"
        self.project.mkdir()

    def window(self):
        win = self.lt.Window()
        win.setAttribute(self.lt.Qt.WA_DontShowOnScreen)
        win.resize(1200, 800)
        win.show()
        self.app.processEvents()
        self.addCleanup(win.close)
        return win

    def test_second_launch_wakes_window_before_event_loop_starts(self):
        # Use a disposable instance name so the test cannot wake the real app.
        folder = self.project.resolve()
        owner = self.lt._WindowsInstance(folder)
        self.win.hide()
        probe = (
            "import runpy, sys, services as svc; from pathlib import Path;"
            "svc.BASE = Path(sys.argv[1]); svc.DATA = svc.BASE / 'data';"
            "runpy.run_module('lumentex', run_name='__main__')"
        )
        # The second process exits before the owner starts listening.
        result = subprocess.run([sys.executable, "-B", "-X", "utf8", "-c", probe, str(folder)], timeout=15)
        timer = self.lt.QTimer()
        timer.setSingleShot(True)
        timer.timeout.connect(lambda: self.app.exit(1))
        timer.start(5000)
        with patch.object(self.win, "activateWindow", side_effect=lambda: self.app.exit(0)) as activate:
            status = owner.run(self.app, self.win, self.lt.worker)
        timer.stop()
        self.assertEqual(result.returncode, 0)
        self.assertEqual(status, 0, "Timed out waiting for the launch notification")
        activate.assert_called_once_with()
        self.assertTrue(self.win.isVisible())
        self.assertFalse((folder / "data").exists())

    def test_independent_toggles_and_saved_split(self):
        from PySide6.QtCore import QEvent, QPointF, Qt
        from PySide6.QtGui import QMouseEvent

        win = self.win
        side = win.sidebar
        for header, files, outline in (
            (win.files_head, False, True), (win.outline_head, False, False),
            (win.files_head, True, False), (win.outline_head, True, True),
        ):
            header.click()
            self.app.processEvents()
            self.assertEqual((win.tree.isVisible(), win.outline.isVisible()), (files, outline))
            self.assertEqual(side.file_line.isEnabled(), files and outline)

        grip = side.file_line
        before = win.tree.height()
        origin = grip.mapToGlobal(grip.rect().center())

        def send(kind, delta, button, buttons):
            point = origin + self.lt.QPoint(0, delta)
            event = QMouseEvent(kind, QPointF(grip.mapFromGlobal(point)), QPointF(point),
                                button, buttons, Qt.NoModifier)
            self.app.sendEvent(grip, event)

        send(QEvent.MouseButtonPress, 0, Qt.LeftButton, Qt.LeftButton)
        send(QEvent.MouseMove, 48, Qt.NoButton, Qt.LeftButton)
        self.assertFalse(self.lt.prefs.contains(side.SPLIT_KEY))
        send(QEvent.MouseButtonRelease, 48, Qt.LeftButton, Qt.NoButton)
        self.assertEqual(win.tree.height(), before + 48)
        expected = win.tree.height() / (win.tree.height() + win.outline.height())
        self.lt.prefs = self.lt.local_preferences()
        self.assertAlmostEqual(self.lt.prefs.value(side.SPLIT_KEY, 0, float), expected)
        reopened = self.window()
        reopened.resize(1200, 700)
        self.app.processEvents()
        total = reopened.tree.height() + reopened.outline.height()
        self.assertEqual(reopened.tree.height(), round(expected * total))

    def test_nested_headings_and_source_navigation(self):
        (self.project / "main.tex").write_text(
            "\\documentclass{book}\n\\chapter{One}\n\\section{A}\n\\subsection{Details}\n"
            "\\chapter{One}\n\\section{B}\n", encoding="utf-8",
        )
        self.win.open_root(self.project)
        self.win.outline_update()
        tree = self.win.outline
        self.assertEqual(tree.topLevelItemCount(), 2)
        first, second = tree.topLevelItem(0), tree.topLevelItem(1)
        self.assertFalse(first.isExpanded() or second.isExpanded())
        tree.itemClicked.emit(first, 0)
        self.assertTrue(first.isExpanded())
        self.assertFalse(first.child(0).isExpanded())
        tree.itemClicked.emit(first.child(0), 0)
        self.assertTrue(first.child(0).isExpanded())
        self.assertEqual(self.win.current().textCursor().blockNumber(), 2)
        tree.itemClicked.emit(second, 0)
        tree.itemClicked.emit(first, 0)
        self.assertFalse(first.isExpanded())
        self.assertTrue(second.isExpanded())


if __name__ == "__main__":
    unittest.main(verbosity=2)
