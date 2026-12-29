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
        self.check_update = lt.Window.latest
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

    def feedback(self):
        lt = self.lt
        self.enterContext(patch.object(lt, "language", "zh"))
        board = self.win.board = lt.RequestBoard(self.win)
        board.setAttribute(lt.Qt.WA_DontShowOnScreen)
        board.show()
        self.addCleanup(board.close)
        self.app.processEvents()
        return board

    def test_feedback_choices_and_confirmation(self):
        b = self.feedback()
        lt = self.lt
        b.entry.setText("abc")
        self.assertFalse(b.send.isEnabled())
        b.platform.setCurrentIndex(b.platform.findData("windows"))
        b.kinds.button(1).click()
        self.assertIn("复现", b.entry.placeholderText())
        for text in ("  ", "a"*301, "a\u2028b"):
            b.entry.setText(text)
            self.assertFalse(b.send.isEnabled())
        b.entry.setText(" abc ")
        self.assertTrue(b.send.isEnabled())
        confirmed = []

        def choose(alert):
            confirmed.append(alert.informativeText())
            button = next(v for v in alert.buttons() if v.text() == "提交")
            button.click()

        sent = []
        def retry(work, done, error):
            self.assertFalse(b.platform.isEnabled())
            self.assertFalse(b.kinds.button(0).isEnabled())
            work()
            error("network")

        with patch.object(lt.worker, "run", side_effect=retry), \
                patch.object(svc, "submit_feature", side_effect=lambda *args: sent.append(args)):
            with patch.object(lt.QMessageBox, "exec", lambda alert: alert.reject()):
                b.confirm_submission()
                self.assertFalse(sent)
            with patch.object(lt.QMessageBox, "exec", choose):
                b.confirm_submission()
                b.confirm_submission()
                b.platform.setCurrentIndex(b.platform.findData("mac"))
                b.confirm_submission()
                b.kinds.button(0).click()
                b.confirm_submission()
        self.assertIn("Windows · Bug 反馈\nabc", confirmed[0])
        self.assertIn("Mac · 功能申请\nabc", confirmed[-1])
        self.assertEqual(sent[0], sent[1])
        self.assertEqual(sent[0][2:], ("windows", "bug"))
        self.assertEqual(len({args[1] for args in sent}), 3)

    def test_feedback_pages_and_translation(self):
        b = self.feedback()
        lt = self.lt
        items = [dict(id=12, platform="mac", kind="bug", message="<b>sample</b>", version="v3.0.2"),
                 dict(id=10, message="legacy", version=None)]
        with patch.object(lt.worker, "run", side_effect=lambda work, done, err: done(work())), \
                patch.object(svc, "feature_page", return_value=dict(items=items, more=True)) as fetch:
            b.tabs.button(1).click()
            fetch.assert_called_once_with(True, 0)
            b.older.click()
            fetch.assert_called_with(True, 10)
            b.newer.click()
            fetch.assert_called_with(True, 0)
            labels = lambda: [v.text() for v in b.listing.findChildren(lt.QLabel)]
            self.assertIn("Mac · Bug 反馈", labels())
            self.assertIn("未知平台 · 功能申请", labels())
            self.assertIn("v3.0.2", labels())
            lt.language = "en"
            b.translate()
            self.assertIn("Unknown platform · Feature request", labels())
            self.assertIn("Mac · Bug report", labels())
            b.tabs.button(0).click()
            fetch.assert_called_with(False, 0)

    def test_online_status_menu(self):
        lt, w = self.lt, self.win
        self.enterContext(patch.object(lt, "language", "zh"))
        w.stats = dict(total=6, versions={"3.0.9": 5, "3.0.10": 1},
                       platforms=dict(mac=1, windows=4, unknown=1))
        w.refresh_count()
        self.assertNotIn("Windows", w.online.text())
        self.assertIn("6", w.online.text())
        def menu_items():
            menu, _ = w.presence_menu()
            return [a.text() for a in menu.actions()]
        entries = menu_items()
        self.assertEqual(entries[0], "Mac 1 · Windows 4 · 未知平台 1")
        self.assertLess(entries.index("v3.0.10     1"), entries.index("v3.0.9     5"))
        w.stats["platforms"] = dict(mac=1, windows=5)
        self.assertEqual(menu_items()[0], "Mac 1 · Windows 5")
        del w.stats["platforms"]
        self.assertEqual(menu_items()[0], "各版本在线人数")

    def test_long_feedback_fits_narrow_window(self):
        b = self.feedback()
        b.resize(460, 360)
        b.items = [dict(id=2, message="x"*300, version="v3.0.1", platform="windows", kind="bug")]
        b.render_items()
        for _ in range(3):
            self.app.processEvents()
        msg = b.listing.findChild(self.lt.FeedbackMessage)
        self.assertEqual(msg.toPlainText(), "x"*300)
        self.assertGreater(msg.height(), msg.fontMetrics().height()*2)
        self.assertEqual(msg.verticalScrollBar().maximum(), 0)
        self.assertEqual(b.listing.horizontalScrollBar().maximum(), 0)

    def test_update_actions(self):
        lt = self.lt
        self.enterContext(patch.object(lt, "language", "zh"))
        asset = dict(digest="sha256:" + "a"*64)
        self.enterContext(patch.object(lt.QProgressDialog, "show"))
        self.enterContext(patch.object(lt.QProgressDialog, "setMinimumDuration"))
        prompts = []
        def choose(alert):
            prompts.append(alert.text())
            if "安装" in alert.text():
                self.assertIn("data/backups/updates", alert.informativeText())
                alert.escapeButton().click()
                return
            self.assertIn(svc.VERSION, alert.informativeText())
            next(b for b in alert.buttons() if b.text() == choice).click()
        with patch.object(lt.worker, "run", side_effect=lambda work, done, err=None: done(work())), \
                patch.object(svc, "latest", return_value=("v3.1.5", asset)), \
                patch.object(lt.QMessageBox, "exec", choose), \
                patch.object(lt.webbrowser, "open") as browse, patch.object(svc, "download") as download:
            choice = "稍后"
            self.check_update(self.win, True)
            browse.assert_not_called()
            choice = "更新说明"
            self.check_update(self.win, True)
            browse.assert_called_once_with(svc.REPO + "/releases/tag/v3.1.5")
            download.assert_not_called()
            choice = "下载更新"
            self.check_update(self.win, True)
            download.assert_called_once()
            self.assertEqual(download.call_args.args[0], asset)
            self.assertEqual(browse.call_count, 1)
            self.assertIn("安装 LumenTex 3.1.5", prompts[-1])
            self.assertFalse(self.win.updating)

    def test_no_install_while_working(self):
        lt, w = self.lt, self.win
        main = self.project / "main.tex"
        main.write_text("test")
        w.open_root(self.project)
        with patch.object(lt, "report") as report, patch.object(lt.updater, "prepare") as prepare:
            for name in ("exporting", "saving_history", "stop"):
                with patch.object(w, name, True):
                    w.offer_install(None, "9.0.0", None)
            editor = w.current()
            editor.appendPlainText("unsaved")
            w.offer_install(None, "9.0.0", None)
            self.assertTrue(editor.document().isModified())
            self.assertEqual(main.read_text(), "test")
            editor.document().setModified(False)
            self.assertEqual(report.call_count, 4)
            prepare.assert_not_called()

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
