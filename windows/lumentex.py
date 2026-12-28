"""LumenTex for Windows. Qt widgets and PDFium rendering."""

import os
import sys
from pathlib import Path
from threading import Thread, Event
from functools import partial
import re
import json
import uuid
import shutil
import zipfile
import subprocess
import webbrowser
import services as svc
import equations
import formatting
import references
import pdflinks

BASE = svc.BASE
if (BASE / "PySide6").is_dir():
    dll_dirs = [
        os.add_dll_directory(str(BASE / name)) for name in ("PySide6", "shiboken6", "pypdfium2_raw")
    ]
    os.environ["QT_PLUGIN_PATH"] = str(BASE / "PySide6/plugins")
from PySide6.QtCore import (
    Qt,
    QObject,
    QEvent,
    QPoint,
    QSettings,
    QTimer,
    Signal,
    QLocale,
    QRect,
    QStringListModel,
)
from PySide6.QtGui import (
    QColor,
    QCursor,
    QPainter,
    QFont,
    QFontDatabase,
    QIcon,
    QSyntaxHighlighter,
    QTextCursor,
    QTextCharFormat,
    QKeySequence,
    QImage,
    QPixmap,
)
from PySide6.QtWidgets import (
    QApplication,
    QMainWindow,
    QWidget,
    QPlainTextEdit,
    QTabWidget,
    QTabBar,
    QTreeWidget,
    QTreeWidgetItem,
    QListWidget,
    QSplitter,
    QVBoxLayout,
    QHBoxLayout,
    QDialog,
    QMenu,
    QMenuBar,
    QLineEdit,
    QPushButton,
    QLabel,
    QComboBox,
    QCheckBox,
    QMessageBox,
    QInputDialog,
    QSystemTrayIcon,
    QCompleter,
    QFileDialog,
    QScrollArea,
    QFrame,
    QSizePolicy,
    QFontDialog,
)
import pypdfium2 as pdfium

prefs = QSettings("LumenTex", "LumenTex")
catalog = json.loads((BASE / "languages.json").read_text(encoding="utf8"))
langs = {"en": "English", "zh": "简体中文", "ja": "日本語", "ko": "한국어", "de": "Deutsch"}
language = prefs.value("language", QLocale.system().name()[:2])
if language not in langs:
    language = "en"
family = "Charter"


def tr(s, *args):
    row = catalog.get(s)
    text = row[list(langs).index(language)] if row else s
    for value in args:
        text = text.replace("%@", str(value), 1)
    return text.replace("⌘", "Ctrl+")


def button(title, action, tip=""):
    b = QPushButton(title)
    b.clicked.connect(lambda checked=False: action())
    b.setToolTip(tr(tip))
    return b


def row(*controls):
    w = QWidget()
    layout = QHBoxLayout(w)
    layout.setContentsMargins(4, 3, 4, 3)
    layout.setSpacing(5)
    for item in controls:
        if item is None:
            layout.addStretch()
        else:
            layout.addWidget(item)
    return w


def combo(labels):
    c = QComboBox()
    c.addItems(labels)
    return c


def dialog(parent, name, w=720, h=530):
    d = QDialog(parent)
    d.setWindowTitle(tr(name))
    d.resize(w, h)
    d.box = QVBoxLayout(d)
    return d


def readonly(text=""):
    box = QPlainTextEdit()
    box.setReadOnly(True)
    box.setPlainText(text)
    return box


def confirm(parent, text):
    return (
        QMessageBox.question(
            parent, "LumenTex", text, QMessageBox.Yes | QMessageBox.Cancel, QMessageBox.Cancel
        )
        == QMessageBox.Yes
    )


class Bridge(QObject):
    completed = Signal(object)

    def __init__(self):
        super().__init__()
        self.completed.connect(self.invoke, Qt.QueuedConnection)

    def invoke(self, fn):
        fn()

    def run(self, work, done, error=None):
        def start():
            try:
                val = work()
            except Exception as e:
                self.completed.emit(partial(error or report, str(e)))
            else:
                self.completed.emit(partial(done, val))

        Thread(target=start, daemon=True).start()


def report(text):
    QMessageBox.warning(None, "LumenTex", tr(text))


class Highlight(QSyntaxHighlighter):
    rules = [
        (re.compile(p), c)
        for p, c in [
            (r"\\[a-zA-Z@]+\*?", "#9cbdf1"),
            (r"\\(?:sub)*section\*?\{.*?\}|\\(?:title|author)\{.*?\}", "#ff7479"),
            (r"\\(?:begin|end)\{[^}]+\}", "#cba4ed"),
            (r"\$[^$]*\$|\\(?:ref|cite)\{[^}]+\}", "#55baa3"),
            (r"(?<!\\)%.*", "#818797"),
        ]
    ]

    def highlightBlock(self, text):
        for pattern, color in self.rules:
            for m in pattern.finditer(text):
                self.setFormat(
                    len(text[: m.start()].encode("utf-16-le")) // 2,
                    len(m[0].encode("utf-16-le")) // 2,
                    QColor(color),
                )


class Gutter(QWidget):
    def mousePressEvent(self, event):
        if event.button() != Qt.LeftButton:
            return super().mousePressEvent(event)
        editor = self.parent()
        block = editor.firstVisibleBlock()
        y = event.position().y()
        while block.isValid():
            rect = editor.blockBoundingGeometry(block).translated(editor.contentOffset())
            if rect.top() > y:
                break
            if block.isVisible() and rect.top() <= y < rect.bottom():
                cursor = QTextCursor(block)
                end = block.next().position() if block.next().isValid() else editor.document().characterCount() - 1
                cursor.setPosition(end, QTextCursor.KeepAnchor)
                editor.setFocus()
                editor.setTextCursor(cursor)
                return
            block = block.next()

    def paintEvent(self, event):
        editor = self.parent()
        b = editor.firstVisibleBlock()
        painter = QPainter(self)
        painter.setFont(QFont("Cascadia Mono", 9))
        painter.setPen(QColor("#868996"))
        while b.isValid():
            y = int(editor.blockBoundingGeometry(b).translated(editor.contentOffset()).top())
            if y > self.height():
                break
            if b.isVisible():
                painter.drawText(
                    QRect(0, y, 36, editor.fontMetrics().height()),
                    Qt.AlignRight | Qt.AlignVCenter,
                    str(b.blockNumber() + 1),
                )
            b = b.next()


class Editor(QPlainTextEdit):
    def __init__(self, owner, path):
        super().__init__()
        self.owner, self.path = owner, path
        self.setFrameStyle(QFrame.NoFrame)
        self.setViewportMargins(44, 0, 0, 0)
        self.gutter = Gutter(self)
        self.updateRequest.connect(lambda *_: self.gutter.update())
        self.reload()
        self.highlighter = Highlight(self.document())
        self.setFont(owner.font_choice())
        self.setLineWrapMode(
            QPlainTextEdit.LineWrapMode.WidgetWidth
            if prefs.value("wrap", True, bool)
            else QPlainTextEdit.LineWrapMode.NoWrap
        )
        self.document().modificationChanged.connect(owner.tab_names)
        self.textChanged.connect(owner.schedule)
        self.cursorPositionChanged.connect(owner.cursor_info)
        self.verticalScrollBar().valueChanged.connect(lambda _: owner.follow(self))
        self.complete = QCompleter(self)
        self.complete.setWidget(self)
        self.complete.setCaseSensitivity(Qt.CaseInsensitive)
        self.complete.activated[str].connect(self.complete_word)
        self.setMouseTracking(True)
        self.textChanged.connect(owner.hide_equation)
        self.verticalScrollBar().valueChanged.connect(owner.hide_equation)
        self.horizontalScrollBar().valueChanged.connect(owner.hide_equation)

    def mouseMoveEvent(self, event):
        super().mouseMoveEvent(event)
        if self.path.suffix.lower() in (".tex", ".ltx") and not event.buttons():
            self.owner.move_preview(self, event.position().toPoint())

    def leaveEvent(self, event):
        if self is self.owner.current():
            pos = self.viewport().mapFromGlobal(QCursor.pos())
            if not self.viewport().rect().contains(pos):
                self.owner.defer_preview_close()
        super().leaveEvent(event)

    def reload(self):
        self.original = self.path.read_bytes()
        self.setPlainText(self.original.decode("utf-8-sig").replace("\r\n", "\n"))
        self.document().setModified(False)

    def save(self):
        if not self.document().isModified():
            return True
        if not self.path.exists() or self.original != self.path.read_bytes():
            report("The file has changed on disk.")
            return False
        payload = self.toPlainText().encode()
        if b"\r\n" in self.original:
            payload = payload.replace(b"\n", b"\r\n")
        if self.original.startswith(b"\xef\xbb\xbf"):
            payload = b"\xef\xbb\xbf" + payload
        svc.atomic(self.path, payload)
        self.original = payload
        self.document().setModified(False)
        return True

    def resizeEvent(self, event):
        super().resizeEvent(event)
        if hasattr(self, "gutter"):
            if self is self.owner.current():
                self.owner.hide_equation()
            self.gutter.setGeometry(0, 0, 42, self.height())

    def complete_word(self, word):
        self.insertPlainText(word[len(self.complete.completionPrefix()) :])

    def keyPressEvent(self, event):
        self.owner.hide_equation()
        if self.complete.popup().isVisible() and event.key() in (
            Qt.Key_Return,
            Qt.Key_Enter,
            Qt.Key_Tab,
            Qt.Key_Escape,
        ):
            event.ignore()
            return
        super().keyPressEvent(event)
        c = self.textCursor()
        m = re.search(r"(\\[A-Za-z]*|[\w:.-]{2,})$", c.block().text()[: c.positionInBlock()])
        if not m or not event.text().isprintable() or not event.text():
            self.complete.popup().hide()
            return
        if self.complete.model() != self.owner.words:
            self.complete.setModel(self.owner.words)
        self.complete.setCompletionPrefix(m[1])
        if self.complete.completionCount():
            self.complete.complete(self.cursorRect())
        else:
            self.complete.popup().hide()

    def mousePressEvent(self, e):
        self.owner.hide_equation()
        super().mousePressEvent(e)
        if e.modifiers() & Qt.ControlModifier:
            self.owner.sync()


class PageLabel(QLabel):
    def paintEvent(self, event):
        super().paintEvent(event)
        if self.pdf.marked_page is self:
            painter = QPainter(self)
            for rect in self.pdf.mark:
                painter.fillRect(rect.adjusted(-2, -1, 2, 1), QColor(255, 199, 20, 92))
            painter.end()

    def mousePressEvent(self, e):
        if e.modifiers() & Qt.ControlModifier:
            self.pdf.owner.sync(
                (self.index + 1, e.position().x() / self.pdf.scale, e.position().y() / self.pdf.scale)
            )
        elif e.button() == Qt.LeftButton:
            self.pdf.follow_link(self, e.position().toPoint())


class PDF(QScrollArea):
    def __init__(self, owner):
        super().__init__()
        self.owner = owner
        self.pages = []
        self.document = None
        self.scale = 1.05
        self.visible = set()
        self.setAlignment(Qt.AlignHCenter)
        self.verticalScrollBar().valueChanged.connect(self.render)
        self.verticalScrollBar().valueChanged.connect(lambda _: owner.follow(self))
        self.path = None
        self.history = []
        self.marked_page = None
        self.mark = []
        self.inline_back = button("↩", self.go_back)
        self.inline_back.setParent(self.viewport())
        self.inline_back.setFixedSize(28, 24)
        self.inline_back.setStyleSheet("background:#087cf0;color:white;border-radius:12px;padding:0;font-size:17px")
        self.inline_back.hide()
        self.verticalScrollBar().valueChanged.connect(self.place_back)
        self.horizontalScrollBar().valueChanged.connect(self.place_back)

    def clear_mark(self):
        old = self.marked_page
        self.marked_page = None
        self.mark = []
        self.inline_back.hide()
        if old is not None:
            old.update()

    def resizeEvent(self, event):
        super().resizeEvent(event)
        if hasattr(self, "marked_page"):
            self.place_back()

    def place_back(self, *_):
        if self.marked_page is None:
            return
        page = self.marked_page
        line = self.mark[0]
        offset = page.mapTo(self.viewport(), QPoint(0, 0))
        y = offset.y() + line.center().y()
        side = max(r.right() for r in self.mark) + 6
        x = line.left() - 34
        if line.left() > page.width() / 2:
            if offset.x() + side + 28 <= self.viewport().width():
                x = side
            else:
                x = line.left()
                y -= 22
        self.inline_back.move(max(2, min(self.viewport().width() - 30, offset.x() + x)), max(2, y - 12))
        self.inline_back.setVisible(0 <= y < self.viewport().height())
        self.inline_back.raise_()

    def follow_link(self, label, pos):
        dest = pdflinks.destination(self.document, label.index, label.width(), label.height(), pos.x(), pos.y())
        if dest is None:
            return
        n = dest[0]
        (x, y), lines = pdflinks.target(self.document, *dest)
        h, v = self.horizontalScrollBar(), self.verticalScrollBar()
        self.history.append((self.scale, h.value(), v.value()))
        del self.history[:-64]
        self.clear_mark()
        self.marked_page = self.pages[n]
        self.mark = [QRect(*(round(c*self.scale) for c in row)) for row in lines]
        if not self.mark:
            self.mark = [QRect(round(x*self.scale), round(y*self.scale), 1, 1)]
        self.marked_page.update()
        self.owner.guard = True
        try:
            v.setValue(self.marked_page.y() + self.mark[0].top() - 50)
            x = self.marked_page.x() + self.mark[0].left()
            right = self.marked_page.x() + max(r.right() for r in self.mark) + 38
            if self.mark[0].left() > self.marked_page.width() / 2 and right - x < self.viewport().width():
                h.setValue(max(min(x - 5, h.value()), right - self.viewport().width()))
            elif x < h.value() + 40 or x > h.value() + self.viewport().width() - 100:
                h.setValue(x - 45)
        finally:
            self.owner.guard = False
        self.place_back()
        self.owner.update_back()

    def go_back(self):
        if not self.history:
            return
        scale, x, y = self.history.pop()
        self.clear_mark()
        self.owner.guard = True
        try:
            if self.scale != scale:
                self.rescale(scale)
            self.horizontalScrollBar().setValue(x)
            self.verticalScrollBar().setValue(y)
        finally:
            self.owner.guard = False
        self.owner.update_back()

    def load(self, path):
        self.clear_mark()
        if self.path != path:
            self.history.clear()
        old = self.verticalScrollBar().value() if self.path == path else 0
        self.path = path
        self.pages = []
        self.visible = set()
        self.document = None
        w = QWidget()
        box = QVBoxLayout(w)
        if path.suffix.lower() == ".pdf":
            self.document = pdfium.PdfDocument(path.read_bytes())
            for i in range(len(self.document)):
                pw, ph = self.document.get_page_size(i)
                label = PageLabel()
                label.index, label.pdf = i, self
                label.setFixedSize(int(pw * self.scale), int(ph * self.scale))
                label.setStyleSheet("background:white")
                box.addWidget(label, 0, Qt.AlignHCenter)
                self.pages.append(label)
        else:
            label = QLabel()
            label.setPixmap(
                QPixmap(str(path)).scaledToWidth(max(200, self.width() - 30), Qt.SmoothTransformation)
            )
            box.addWidget(label)
        w.adjustSize()
        self.setWidget(w)
        self.verticalScrollBar().setValue(old)
        QTimer.singleShot(0, self.render)
        self.owner.update_back()

    def render(self, *_):
        if not self.pages:
            return
        top = self.verticalScrollBar().value()
        visible = {
            i
            for i, p in enumerate(self.pages)
            if p.y() + p.height() >= top - 20 and p.y() <= top + self.height() + 20
        }
        for i in self.visible - visible:
            self.pages[i].clear()
        for i in visible - self.visible:
            page = self.document[i]
            bmp = page.render(scale=self.scale * 1.5, rev_byteorder=True, prefer_bgrx=True)
            fmt = QImage.Format_RGB888 if bmp.n_channels == 3 else QImage.Format_RGBX8888
            q = QImage(bytes(bmp.buffer), bmp.width, bmp.height, bmp.stride, fmt)
            label = self.pages[i]
            label.setPixmap(
                QPixmap.fromImage(q).scaled(label.size(), Qt.IgnoreAspectRatio, Qt.SmoothTransformation)
            )
            page.close()
        self.visible = visible

    def go(self, n, y=0):
        if self.pages:
            label = self.pages[min(max(n, 0), len(self.pages) - 1)]
            self.verticalScrollBar().setValue(label.y() + int(y * self.scale))

    def rescale(self, scale):
        ratio = scale / self.scale
        self.scale = scale
        self.mark = [QRect(*(round(c * ratio) for c in r.getRect())) for r in self.mark]
        for i in self.visible:
            self.pages[i].clear()
        self.visible.clear()
        for i, label in enumerate(self.pages):
            pw, ph = self.document.get_page_size(i)
            label.setFixedSize(int(pw * scale), int(ph * scale))
        self.widget().adjustSize()
        self.widget().layout().activate()
        self.render()
        self.place_back()

    def zoom(self, factor):
        if self.document:
            n = min(self.visible or {0})
            scale = min(
                3,
                max(
                    0.3,
                    self.scale * factor
                    if factor
                    else (self.width() - 30) / self.document.get_page_size(0)[0],
                ),
            )
            self.rescale(scale)
            if self.marked_page is None:
                self.go(n)
            else:
                self.verticalScrollBar().setValue(self.marked_page.y() + self.mark[0].top() - 50)


class RequestBoard(QDialog):
    def __init__(self, parent):
        super().__init__(parent)
        self.resize(560, 510)
        self.busy = self.more = self.history = False
        self.stack = [0]
        self.last = 0
        self.pending = None
        self.tabs = combo(["", ""])
        self.tabs.activated.connect(lambda i: self.load(bool(i)))
        self.refresh = button("↻", lambda: self.load(self.history))
        self.listing = readonly()
        self.older = button("", lambda: self.load(self.history, self.stack + [self.last]))
        self.newer = button("", lambda: self.load(self.history, self.stack[:-1]))
        self.notice = QLabel()
        self.notice.setWordWrap(True)
        self.entry = QLineEdit()
        self.entry.returnPressed.connect(self.confirm_submission)
        self.send = button("", self.confirm_submission)
        self.help = QLabel()
        self.help.setWordWrap(True)
        self.count = QLabel()
        self.entry.textChanged.connect(self.state)
        layout = QVBoxLayout(self)
        layout.addWidget(row(self.tabs, None, self.refresh))
        layout.addWidget(self.listing)
        layout.addWidget(row(self.newer, None, self.older))
        layout.addWidget(self.notice)
        layout.addWidget(row(self.entry, self.send))
        layout.addWidget(row(self.help, None, self.count))
        for b in self.findChildren(QPushButton):
            b.setAutoDefault(False)
        self.translate()
        self.state()

    def translate(self):
        self.setWindowTitle(tr("Feature requests"))
        self.tabs.setItemText(0, tr("Pending"))
        self.tabs.setItemText(1, tr("Completed requests"))
        self.refresh.setToolTip(tr("Refresh"))
        self.newer.setText(tr("Newer requests"))
        self.older.setText(tr("Older requests"))
        self.entry.setPlaceholderText(tr("What would you like LumenTex to do?"))
        self.send.setText(tr("Submit"))
        self.help.setText(tr("One request per message. Do not include personal information."))

    def message(self):
        import unicodedata
        return unicodedata.normalize("NFC", self.entry.text().strip())

    def state(self, *_):
        n = len(self.message())
        self.count.setText(f"{n}/300")
        self.count.setStyleSheet("color:#ed5162" if n > 300 else "")
        self.send.setEnabled(not self.busy and 0 < n <= 300)
        self.older.setVisible(self.more)
        self.newer.setVisible(len(self.stack) > 1)
        for control in (self.entry, self.tabs, self.older, self.newer, self.refresh):
            control.setEnabled(not self.busy)

    def load(self, history, stack=None, receipt=""):
        if self.busy:
            return
        stack = stack or [0]
        self.busy = True
        self.notice.setText(receipt or "…")
        self.state()

        def finish(page):
            self.busy = False
            if page is None:
                self.notice.setText((receipt + "  " + tr("Could not load requests. Refresh to retry.")).strip())
                self.tabs.setCurrentIndex(int(self.history))
                self.state()
                return
            self.history = history
            self.stack = stack
            self.tabs.setCurrentIndex(int(history))
            self.more = page["more"]
            self.notice.setText(receipt)
            self.listing.clear()
            cursor = self.listing.textCursor()
            if not page["items"]:
                cursor.insertText(tr("No completed requests yet" if history else "No pending requests"))
            for item in page["items"]:
                self.last = item["id"]
                style = QTextCharFormat()
                style.setForeground(QColor("#35be74" if item["version"] else "#93949b"))
                version = "    " + item["version"] if item["version"] else ""
                cursor.insertText(f"●  #{self.last}{version}\n", style)
                cursor.insertText(item["message"] + "\n\n", QTextCharFormat())
            self.listing.verticalScrollBar().setValue(0)
            self.state()

        worker.run(lambda: svc.feature_page(history, stack[-1]), finish, lambda _: finish(None))

    def confirm_submission(self):
        if self.busy or not self.send.isEnabled():
            return
        text = self.message()
        alert = QMessageBox(self)
        alert.setWindowTitle(tr("Feature requests"))
        alert.setTextFormat(Qt.PlainText)
        alert.setText(tr("Submit publicly?"))
        alert.setInformativeText(tr("Everyone can read this message. You cannot edit or withdraw it.") + "\n\n" + text)
        submit = alert.addButton(tr("Submit"), QMessageBox.AcceptRole)
        cancel = alert.addButton(tr("Cancel"), QMessageBox.RejectRole)
        alert.setDefaultButton(cancel)
        alert.exec()
        if alert.clickedButton() != submit:
            return
        if not self.pending or self.pending[0] != text:
            self.pending = (text, uuid.uuid4().hex)
        payload = self.pending
        self.busy = True
        self.state()
        self.notice.setText("…")

        def done(number):
            self.pending = None
            self.entry.clear()
            self.busy = False
            self.load(False, receipt=tr("Submitted · #%@", number))

        def failed(status):
            self.busy = False
            self.notice.setText(tr({"429": "Too many requests. Try later.",
                                    "400": "Enter one line of up to 300 characters."}.get(
                                        status, "Submission unconfirmed. Retry with the same message.")))
            self.state()

        worker.run(lambda: svc.submit_feature(*payload), done, failed)



class Window(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("LumenTex")
        self.setWindowIcon(QIcon(str(BASE / "icon.png")))
        self.resize(1450, 920)
        self.setMinimumSize(840, 530)
        self.root = self.stage = self.pdfpath = self.stop = self.roles = None
        self.stats = None
        self.retry_delay = 0
        self.pulse_active = False
        self.linked = prefs.value("link", False, bool)
        self.guard = False
        self.tokens = uuid.uuid4().hex
        self.last_offer = None
        self.words = QStringListModel(self)
        self.editors = QTabWidget()
        self.editors.setTabsClosable(True)
        self.editors.tabCloseRequested.connect(self.close_tab)
        self.editors.currentChanged.connect(self.schedule)
        self.equation_token = 0
        # A transparent-to-input child cannot steal focus or cause a tooltip
        # window to fire leaveEvent while a preview is rendering.
        self.math_tip = QLabel(self)
        self.math_tip.setAttribute(Qt.WA_TransparentForMouseEvents)
        self.math_tip.setFocusPolicy(Qt.NoFocus)
        self.math_tip.setAlignment(Qt.AlignCenter)
        self.math_tip.hide()
        self.preview_range = None
        self.preview_key = None
        self.pending_ref = None
        self.hover_position = None
        self.dismiss_timer = QTimer(self)
        self.dismiss_timer.setSingleShot(True)
        self.dismiss_timer.timeout.connect(self.dismiss_preview)
        self.math_tip.setTextFormat(Qt.PlainText)
        self.math_tip.setMaximumWidth(580)
        self.math_tip.setWordWrap(True)
        self.math_tip.setMargin(6)
        self.hover_timer = QTimer(self)
        self.hover_timer.setSingleShot(True)
        self.hover_timer.timeout.connect(lambda: self.equation(self.hover_position))
        self.editors.currentChanged.connect(self.hide_equation)
        self.tree = QTreeWidget()
        self.tree.setHeaderHidden(True)
        self.tree.setIndentation(11)
        self.tree.itemClicked.connect(self.tree_click)
        self.tree.setContextMenuPolicy(Qt.CustomContextMenu)
        self.tree.customContextMenuRequested.connect(self.mark)
        self.outline = QListWidget()
        self.outline.itemClicked.connect(lambda it: self.goto(it.data(Qt.UserRole)))
        self.sidebar = QWidget()
        self.side = QVBoxLayout(self.sidebar)
        self.project = QLabel("LumenTex")
        self.project.setObjectName("project")
        self.side.addWidget(self.project)
        self.files_head = button("", lambda: self.section(True))
        self.outline_head = button("", lambda: self.section(False))
        for w in (self.files_head, self.tree, self.outline_head, self.outline):
            self.side.addWidget(w)
        self.tools = [
            button("", partial(fn)) for fn in (self.review, self.history, self.references, self.inspect)
        ]
        for b in self.tools:
            self.side.addWidget(b)
        self.rail = []
        for role in ("MAIN", "REF", "FIG"):
            b = button(role, partial(self.jump_role, role))
            self.rail.append(b)
            self.side.addWidget(b)
        self.sidebar.setMinimumWidth(74)
        self.sidebar.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Expanding)
        self.viewer = QTabWidget()
        self.viewer.setTabsClosable(True)
        self.viewer.tabCloseRequested.connect(self.close_preview)
        self.pdf = PDF(self)
        self.viewer.addTab(self.pdf, "PDF")
        self.viewer.tabBar().setTabButton(0, QTabBar.ButtonPosition.RightSide, None)
        self.log = readonly()
        self.log.hide()
        self.middle = QSplitter(Qt.Vertical)
        self.middle.addWidget(self.editors)
        self.middle.addWidget(self.log)
        self.preview = QWidget()
        v = QVBoxLayout(self.preview)
        v.setContentsMargins(0, 0, 0, 0)
        self.link = button("⇅", self.toggle_link)
        self.link.setFixedWidth(32)
        self.back_btn = button("↩", lambda: self.viewer.currentWidget().go_back())
        self.back_btn.setFixedWidth(32)
        self.viewer.currentChanged.connect(self.update_back)
        v.addWidget(
            row(
                self.link,
                None,
                self.back_btn,
                button("‹", lambda: self.page(-1)),
                button("›", lambda: self.page(1)),
                button("−", lambda: self.zoom(0.85)),
                button("+", lambda: self.zoom(1.18)),
                button("↔", lambda: self.zoom(0)),
                button("⌕", self.find_pdf),
            )
        )
        v.addWidget(self.viewer)
        self.split = QSplitter(Qt.Horizontal)
        for w in (self.sidebar, self.middle, self.preview):
            self.split.addWidget(w)
        self.split.setSizes([230, 600, 600])
        self.split.setChildrenCollapsible(False)
        self.split.splitterMoved.connect(self.layout_side)
        self.engine = combo(svc.ENGINES)
        self.engine.setCurrentText(prefs.value("engine", "pdflatex"))
        self.engine.currentTextChanged.connect(lambda t: prefs.setValue("engine", t))
        self.main = combo([])
        self.main.setMaximumWidth(180)
        self.main.activated.connect(self.set_main)
        self.build_btn = button("", self.build)
        self.build_btn.setObjectName("compile")
        self.theme = combo(
            [
                "Nature Dark",
                "Nature Light",
                "Apple White",
                "Solarized",
                "Latte",
                "Tokyo Night",
                "Mocha",
                "Nord Polar",
            ]
        )
        self.theme.setCurrentText(prefs.value("theme", "Nature Dark"))
        self.theme.currentTextChanged.connect(self.paint_theme)
        brand = QLabel(" LumenTex<span style='color:#e75060'>.</span>")
        brand.setFont(QFont(family, 17, QFont.Bold))
        self.format_btn = button("", self.format_source)
        self.format_btn.setEnabled(False)
        self.editors.currentChanged.connect(lambda *_: self.format_btn.setEnabled(
            self.current() is not None and self.current().path.suffix.lower() in (".tex", ".ltx")))
        self.bar = row(
            brand,
            button("☰", self.toggle_side),
            button("▱", self.choose),
            None,
            self.main,
            self.engine,
            self.build_btn,
            None,
            self.format_btn,
            button("∑", self.snippets),
            button("◐", self.flip),
            self.theme,
        )
        self.status = QLabel()
        self.cursor = QLabel()
        self.globe = button("🌐", self.languages)
        self.online = button("", self.versions)
        self.board = None
        self.feature_btn = button("💡", self.show_board)
        self.feature_btn.setFixedWidth(28)
        self.feature_btn.setStyleSheet("border:0;padding:0")
        self.footer = QWidget()
        from PySide6.QtWidgets import QGridLayout

        f = QGridLayout(self.footer)
        f.setContentsMargins(6, 0, 7, 0)
        f.addWidget(row(self.globe, self.status, None), 0, 0)
        f.addWidget(self.online, 0, 1, Qt.AlignCenter)
        self.cursor.setAlignment(Qt.AlignRight | Qt.AlignVCenter)
        f.addWidget(row(self.feature_btn, None, self.cursor), 0, 2)
        for l in (self.status, self.cursor):
            l.setMinimumWidth(0)
            l.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        f.setColumnStretch(0, 1)
        f.setColumnStretch(2, 1)
        body = QWidget()
        box = QVBoxLayout(body)
        box.setContentsMargins(0, 0, 0, 0)
        box.setSpacing(0)
        for w in (self.bar, self.split, self.footer):
            box.addWidget(w)
        self.setCentralWidget(body)
        self.debounce = QTimer(self)
        self.debounce.setSingleShot(True)
        self.debounce.timeout.connect(self.outline_update)
        self.blue = QTimer(self)
        self.blue.setSingleShot(True)
        self.blue.timeout.connect(self.link_style)
        self.tray = QSystemTrayIcon(self.windowIcon(), self)
        self.tray.activated.connect(lambda *_: self.restore())
        self.tray.show()
        self.translate()
        self.paint_theme()
        self.pulse_timer = QTimer(self)
        self.pulse_timer.setSingleShot(True)
        self.pulse_timer.timeout.connect(self.pulse)
        self.repeat(3600000, self.latest)
        self.repeat(8000, self.external)
        self.pulse_timer.start(300)
        QTimer.singleShot(1200, self.latest)
        last = prefs.value("recent", "")
        if last and Path(last).is_dir():
            self.open_root(Path(last))

    def repeat(self, ms, fn):
        timer = QTimer(self)
        timer.timeout.connect(fn)
        timer.start(ms)

    def font_choice(self):
        return QFont(prefs.value("font", family), prefs.value("size", 13, int))

    def paint_theme(self, *_):
        theme = self.theme.currentText()
        prefs.setValue("theme", theme)
        light = theme in ("Nature Light", "Apple White", "Solarized", "Latte")
        bg = {
            "Apple White": "#ffffff",
            "Nature Light": "#fcfaf4",
            "Solarized": "#fff7df",
            "Latte": "#eff1f5",
            "Tokyo Night": "#1a1b26",
            "Mocha": "#1e1e2e",
            "Nord Polar": "#2e3440",
        }.get(theme, "#191a1e")
        fg, surface, edge, hover = (
            ("#292832", "#f4f2ed", "#dad8d2", "#e4e1db")
            if light
            else ("#e8e6e5", "#202125", "#34363c", "#393c43")
        )
        self.setStyleSheet(f"""
        QWidget{{color:{fg};background:{surface};font-size:13px}}
        QPlainTextEdit,QListWidget,QTreeWidget{{background:{bg};border:none;padding:4px}}
        QPlainTextEdit{{font-family:'{self.font_choice().family()}';font-size:{self.font_choice().pointSize()}pt}}
        QTreeWidget,QListWidget,QTabBar::tab{{font-family:'{family}';font-size:15px}}
        QTreeWidget::item,QListWidget::item{{height:28px}}
        QTreeWidget::item:selected,QListWidget::item:selected{{background:{hover};border-radius:5px}}
        QTabWidget::pane{{border:0}} QTabBar::tab{{padding:7px 10px}}
        QTabBar::tab:selected{{border-bottom:2px solid #c93446;background:{bg}}}
        QSplitter::handle{{background:{edge};width:2px}}
        QPushButton,QComboBox,QLineEdit{{border:1px solid {edge};border-radius:6px;padding:5px 9px}}
        QPushButton:hover,QComboBox:hover,QMenu::item:selected{{background:{hover}}}
        QPushButton#compile{{background:#bb2737;color:white;font-weight:bold;min-width:85px}}
        QLabel#project{{font: bold 21px '{family}';padding:9px 0;border-bottom:2px solid #ae2431}}
        QMenu::item{{padding:6px 18px}}
        """)
        self.link_style()

    def flip(self):
        self.theme.setCurrentIndex(1 if self.theme.currentIndex() == 0 else 0)

    def languages(self):
        m = QMenu(self)
        for k, v in langs.items():
            item = m.addAction(v)
            item.setCheckable(True)
            item.setChecked(k == language)
            item.triggered.connect(lambda _, k=k: self.change_language(k))
        m.exec(self.globe.mapToGlobal(self.globe.rect().topLeft()))

    def change_language(self, k):
        global language
        language = k
        prefs.setValue("language", k)
        self.translate()

    def translate(self):
        self.setMenuBar(QMenuBar(self))
        for title, items in [
            (
                "File",
                [
                    ("Open Project Folder or File...", "Ctrl+O", self.choose),
                    ("New File...", "Ctrl+N", self.new),
                    ("Save", "Ctrl+S", self.save),
                    ("Save As...", "Ctrl+Shift+S", self.save_as),
                    ("Save All", "Ctrl+Alt+S", self.save_all),
                    ("Close Tab", "Ctrl+W", lambda: self.close_tab(self.editors.currentIndex())),
                    ("Settings...", "Ctrl+,", self.settings),
                    ("Check for Updates…", "", lambda: self.latest(True)),
                    ("Quit LumenTex", "Ctrl+Q", self.quit),
                ],
            ),
            (
                "Edit",
                [
                    ("Find", "Ctrl+F", self.find),
                    ("Find & Replace in Source...", "Ctrl+H", lambda: self.find(True)),
                    ("Go to Line...", "Ctrl+L", self.go_line),
                    ("Format", "", self.format_source),
                    ("Toggle Comment", "Ctrl+/", self.comment),
                    ("Symbols & Snippets Picker...", "Ctrl+Alt+I", self.snippets),
                    ("Preview Equation at Cursor", "Ctrl+Alt+P", self.equation),
                ],
            ),
            (
                "Build",
                [
                    ("Compile / Stop", "Ctrl+B", self.build),
                    ("Clean & Recompile", "Ctrl+Shift+B", self.clean),
                    (
                        "Toggle Build Issues & Log",
                        "Ctrl+Shift+Y",
                        lambda: self.log.setVisible(self.log.isHidden()),
                    ),
                    ("Jump to PDF (SyncTeX)", "Ctrl+J", self.sync),
                    ("Find in PDF...", "Ctrl+Shift+F", self.find_pdf),
                ],
            ),
            (
                "Manuscript",
                [
                    ("Ask Codex…", "Ctrl+K", self.ask),
                    ("Review", "Ctrl+Alt+R", self.review),
                    ("History", "", self.history),
                    ("PDF comparison", "", self.compare),
                    ("References", "", self.references),
                    ("Inspector", "", self.inspect),
                ],
            ),
            (
                "View",
                [
                    ("Toggle Sidebar", "Ctrl+Shift+L", self.toggle_side),
                    ("Refresh project", "F5", self.refresh),
                    ("Link scrolling", "", self.toggle_link),
                    ("Toggle Fold at Cursor", "Ctrl+Alt+[", self.fold),
                    ("Language", "", self.languages),
                ],
            ),
        ]:
            menu = self.menuBar().addMenu(tr(title))
            for key, shortcut, fn in items:
                act = menu.addAction(tr(key))
                act.triggered.connect(lambda _, fn=fn: fn())
                if shortcut:
                    act.setShortcut(QKeySequence(shortcut))
        self.files_head.setText(tr("FILES"))
        self.outline_head.setText(tr("OUTLINE"))
        for b, k in zip(self.tools, ["Review", "History", "References", "Inspector"]):
            b.setText(tr(k))
        self.build_btn.setText(("■  " + tr("Stop")) if self.stop else ("▶  " + tr("Compile")))
        self.globe.setToolTip(tr("Language"))
        self.format_btn.setText(tr("Format"))
        self.format_btn.setToolTip(tr("One sentence per line in the selection or current file"))
        self.status.setText(tr("Ready"))
        self.traymenu = QMenu(self)
        self.traymenu.addAction(tr("Open"), self.restore)
        self.traymenu.addAction(tr("Quit LumenTex"), self.quit)
        self.tray.setContextMenu(self.traymenu)
        self.feature_btn.setToolTip(tr("Submit a feature request"))
        self.feature_btn.setAccessibleName(tr("Submit a feature request"))
        if self.board:
            self.board.translate()
        self.refresh_count()
        self.link_style()
        self.update_back()
        self.cursor_info()
        self.layout_side()

    def restore(self):
        self.showNormal()
        self.raise_()
        self.activateWindow()

    def closeEvent(self, e):
        if not self.confirm_save():
            e.ignore()
            return
        if prefs.value("quit", False, bool) or not QSystemTrayIcon.isSystemTrayAvailable():
            self.tray.hide()
            app.quit()
        else:
            self.hide()
            e.ignore()

    def quit(self):
        if self.confirm_save():
            if self.stop:
                self.stop.set()
            self.tray.hide()
            app.quit()

    def settings(self):
        d = dialog(self, "Settings...", 560, 300)
        for key, title, default in [
            ("wrap", "Soft wrap long lines", True),
            ("auto", "Auto-compile on save and external changes", False),
            ("quit", "Quit when closing the main window", False),
        ]:
            cb = QCheckBox(tr(title))
            cb.setChecked(prefs.value(key, default, bool))
            cb.toggled.connect(lambda value, k=key: prefs.setValue(k, value))
            d.box.addWidget(cb)

        def font():
            ok, f = QFontDialog.getFont(self.font_choice(), d)
            if ok:
                prefs.setValue("font", f.family())
                prefs.setValue("size", f.pointSize())
                self.paint_theme()

        d.box.addWidget(button(tr("Editor Font:"), font))
        d.box.addWidget(
            QLabel(
                "\n".join(
                    k + "    " + (shutil.which(k + ".exe") or tr("○ Missing")) for k in svc.ENGINES
                )
            )
        )
        d.box.addWidget(button(tr("Done"), d.accept))
        d.exec()
        for e in self.all_editors():
            e.setLineWrapMode(
                QPlainTextEdit.LineWrapMode.WidgetWidth
                if prefs.value("wrap", True, bool)
                else QPlainTextEdit.LineWrapMode.NoWrap
            )

    def all_editors(self):
        return [self.editors.widget(i) for i in range(self.editors.count())]

    def current(self):
        return self.editors.currentWidget()

    def choose(self):
        path = QFileDialog.getExistingDirectory(self, tr("Open"), str(self.root or Path.home()))
        if path and self.stop is None and self.confirm_save():
            self.open_root(Path(path).resolve())

    def open_root(self, root):
        for tabs in [self.editors, self.viewer]:
            while tabs.count():
                item = tabs.widget(0)
                tabs.removeTab(0)
                item.deleteLater()
        self.pdf = PDF(self)
        self.viewer.addTab(self.pdf, "PDF")
        self.viewer.tabBar().setTabButton(0, QTabBar.ButtonPosition.RightSide, None)
        self.stage = self.pdfpath = None
        self.root = root
        self.ident = svc.project_id(root) + "/"
        prefs.setValue("recent", str(root))
        self.project.setText(root.name)
        self.refresh()
        main = self.roles["MAIN"]
        if main:
            self.open(main)
            pdf = main.with_suffix(".pdf")
            if pdf.exists():
                self.pdf.load(pdf)
                self.viewer.setTabText(0, pdf.name)

    def refresh(self):
        if not self.root:
            return
        paths = sorted(svc.walk(self.root))
        self.paths = paths
        self.roles = svc.detect(self.root, paths)
        for role in self.roles:
            name = prefs.value(self.ident + role, "")
            if (
                name
                and (self.root / name).exists()
                and (self.root / name).resolve().is_relative_to(self.root)
            ):
                self.roles[role] = self.root / name
        self.main.clear()
        self.tree.clear()
        self.nodes = {self.root: self.tree.invisibleRootItem()}
        names = set(
            "\\section \\subsection \\paragraph \\begin \\end \\cite \\ref \\label \\includegraphics \\textbf \\emph \\frac \\sqrt \\equation \\input \\caption".split()
        )
        for p in paths:
            rel = p.relative_to(self.root)
            if p.suffix.lower() == ".tex":
                self.main.addItem(str(rel), p)
            if p.suffix.lower() in (".tex", ".bib"):
                try:
                    names.update(re.findall(r"(?:\\label\{|@\w+\s*\{)([^,}\s]+)", svc.decode(p)))
                except (OSError, UnicodeError):
                    pass
            elif p.suffix.lower() in (".png", ".pdf", ".jpg", ".svg"):
                names.add(rel.as_posix())
            for part in reversed([p, *p.parents]):
                if part in self.nodes or not part.is_relative_to(self.root):
                    continue
                mark = next((k for k, v in self.roles.items() if v == part), "")
                node = QTreeWidgetItem(
                    self.nodes[part.parent], [part.name + ("    " + mark if mark else "")]
                )
                node.setData(0, Qt.UserRole, part)
                node.setToolTip(0, str(part))
                if mark:
                    node.setForeground(
                        0, QColor({"MAIN": "#f86b78", "REF": "#ca9cff", "FIG": "#52c4ac"}[mark])
                    )
                self.nodes[part] = node
        if self.roles["MAIN"]:
            self.main.setCurrentText(str(self.roles["MAIN"].relative_to(self.root)))
        self.words.setStringList(sorted(names))
        self.schedule()

    def set_main(self, i):
        if self.root and i >= 0:
            self.assign("MAIN", self.main.itemData(i))

    def assign(self, role, path):
        if not self.stop:
            prefs.setValue(self.ident + role, str(path.relative_to(self.root)) if path else "")
            self.refresh()

    def mark(self, pos):
        item = self.tree.itemAt(pos)
        if not item:
            return
        p = item.data(0, Qt.UserRole)
        role = "FIG" if p.is_dir() else {".tex": "MAIN", ".bib": "REF"}.get(p.suffix.lower())
        menu = QMenu(self)
        if role:
            label = "Set as Main .tex File" if role == "MAIN" else "Set as " + role
            menu.addAction(tr(label), partial(self.assign, role, p))
            menu.addAction(tr("Reset %@ to Automatic", role), partial(self.assign, role, None))
        menu.addAction("Explorer", lambda: os.startfile(p.parent))
        menu.exec(self.tree.mapToGlobal(pos))

    def tree_click(self, item, *_):
        self.open(item.data(0, Qt.UserRole))

    def jump_role(self, key):
        if not self.roles or not self.roles[key]:
            return
        p = self.roles[key]
        if key == "FIG":
            self.split.setSizes([220, 500, 500])
            self.layout_side()
            if p in self.nodes:
                self.tree.expandItem(self.nodes[p])
                self.tree.scrollToItem(self.nodes[p])
        else:
            self.open(p)

    def toggle_side(self):
        self.sidebar.setVisible(not self.sidebar.isVisible())

    def section(self, files):
        self.tree.setVisible(files)
        self.outline.setVisible(not files)

    def layout_side(self, *_):
        rail = self.sidebar.width() < 110
        for b in self.rail:
            b.setVisible(rail)
        for w in [
            self.project,
            self.files_head,
            self.outline_head,
            self.tree,
            self.outline,
            *self.tools,
        ]:
            w.setVisible(not rail)
        if not rail and self.height() < 700:
            self.section(True)

    def resizeEvent(self, e):
        super().resizeEvent(e)
        if hasattr(self, "split"):
            self.layout_side()

    def open(self, path):
        if not path or not path.is_file() or not path.resolve().is_relative_to(self.root):
            return
        if path.suffix.lower() in svc.SOURCES:
            existing = next((e for e in self.all_editors() if e.path == path), None)
            if existing is None:
                existing = Editor(self, path)
                idx = self.editors.addTab(existing, path.name)
                self.editors.setTabToolTip(idx, str(path))
            self.editors.setCurrentWidget(existing)
            existing.setFocus()
            return existing
        if path.suffix.lower() in (".pdf", ".png", ".jpg", ".jpeg", ".svg", ".tiff", ".bmp", ".webp"):
            for i in range(self.viewer.count()):
                if self.viewer.widget(i).path == path:
                    self.viewer.setCurrentIndex(i)
                    return
            pdf = PDF(self)
            self.viewer.addTab(pdf, path.name)
            self.viewer.setCurrentWidget(pdf)
            pdf.load(path)

    def close_preview(self, i):
        if i > 0:
            w = self.viewer.widget(i)
            self.viewer.removeTab(i)
            w.deleteLater()

    def tab_names(self, *_):
        for i, e in enumerate(self.all_editors()):
            self.editors.setTabText(i, ("● " if e.document().isModified() else "") + e.path.name)

    def close_tab(self, i):
        if i >= 0 and self.confirm_save([self.editors.widget(i)]):
            e = self.editors.widget(i)
            self.editors.removeTab(i)
            e.deleteLater()

    def confirm_save(self, editors=None):
        dirty = [e for e in (editors or self.all_editors()) if e.document().isModified()]
        if not dirty:
            return True
        answer = QMessageBox.warning(
            self,
            tr("You have unsaved changes."),
            tr("Do you want to save all modified files before leaving this project?"),
            QMessageBox.Save | QMessageBox.Discard | QMessageBox.Cancel,
            QMessageBox.Cancel,
        )
        if answer == QMessageBox.Discard:
            for e in dirty:
                e.setPlainText(e.original.decode("utf-8-sig").replace("\r\n", "\n"))
                e.document().setModified(False)
            return True
        return answer == QMessageBox.Save and all(e.save() for e in dirty)

    def new(self):
        if self.root:
            path, _ = QFileDialog.getSaveFileName(
                self, tr("Create New File"), str(self.root / "new.tex")
            )
            if path and Path(path).resolve().is_relative_to(self.root):
                Path(path).touch(exist_ok=False)
                self.refresh()
                self.open(Path(path))

    def save(self):
        if self.current() and self.current().save():
            self.status.setText(tr("Saved %@", self.current().path.name))
            self.auto()

    def save_all(self):
        if all(e.save() for e in self.all_editors()):
            self.auto()

    def save_as(self):
        e = self.current()
        if e:
            path, _ = QFileDialog.getSaveFileName(self, tr("Save As..."), str(e.path))
            if path:
                if Path(path) in [x.path for x in self.all_editors()]:
                    return report("Close the destination tab before replacing it.")
                svc.atomic(Path(path), e.toPlainText().encode())
                self.refresh()

    def external(self):
        if not self.isVisible() or self.stop:
            return
        for e in self.all_editors():
            if e.path.exists() and e.path.read_bytes() != e.original:
                if not e.document().isModified():
                    e.reload()
                    self.auto()
                else:
                    self.status.setText(tr("The file has changed on disk."))

    def auto(self):
        if (
            prefs.value("auto", False, bool)
            and not self.stop
            and not any(e.document().isModified() for e in self.all_editors())
        ):
            self.build()

    def schedule(self, *_):
        if hasattr(self, "debounce"):
            self.debounce.start(180)

    def cursor_info(self):
        e = self.current()
        if e:
            c = e.textCursor()
            self.cursor.setText(
                getattr(self, "count", "")
                + "   ·   "
                + tr("Ln %@, Col %@", c.blockNumber() + 1, c.positionInBlock() + 1)
            )

    def outline_update(self):
        self.outline.clear()
        if self.current():
            text = self.current().toPlainText()
            for i, line in enumerate(text.splitlines()):
                m = re.match(r"\s*\\((?:sub)*section|chapter|part)\*?\{(.+?)\}", line)
                if m:
                    self.outline.addItem("   " * m[1].count("sub") + "•  " + m[2])
                    self.outline.item(self.outline.count() - 1).setData(Qt.UserRole, i + 1)
            self.count = tr(
                "File: %@", len(re.findall(r"\b\w+\b", re.sub(r"\\[A-Za-z]+|%[^\n]*", "", text)))
            )
            self.cursor_info()

    def goto(self, n):
        e = self.current()
        if e:
            e.setTextCursor(QTextCursor(e.document().findBlockByNumber(max(0, n - 1))))
            e.centerCursor()

    def go_line(self):
        if self.current():
            line, ok = QInputDialog.getInt(
                self, tr("Go to Line"), tr("Enter a line number:"), 1, 1, self.current().blockCount()
            )
            if ok:
                self.goto(line)

    def find(self, replace=False):
        e = self.current()
        if not e:
            return
        d = dialog(self, "Find", 460, 135)
        q = QLineEdit(e.textCursor().selectedText())
        sub = QLineEdit()

        def next_match():
            if not e.find(q.text()):
                e.moveCursor(QTextCursor.Start)
                e.find(q.text())

        def swap(all_matches=False):
            if not q.text():
                return
            c = e.textCursor()
            if all_matches:
                text = e.toPlainText().replace(q.text(), sub.text())
                c.select(QTextCursor.Document)
                c.insertText(text)
            elif c.selectedText() == q.text():
                c.insertText(sub.text())
            next_match()

        d.box.addWidget(row(q, button(tr("Find Next"), next_match)))
        if replace:
            d.box.addWidget(row(sub, button(tr("Replace"), swap), button(tr("All"), lambda: swap(True))))
        d.exec()

    def format_source(self):
        editor = self.current()
        if not editor or editor.path.suffix.lower() not in (".tex", ".ltx"):
            return
        text = editor.toPlainText()
        cursor = editor.textCursor()
        left, right = cursor.selectionStart(), cursor.selectionEnd()
        # Qt offsets are UTF-16, Python regex offsets count code points.
        from bisect import bisect_left
        offsets = [0]
        for c in text:
            offsets.append(offsets[-1] + (2 if ord(c) > 0xffff else 1))
        scope = (bisect_left(offsets, left), bisect_left(offsets, right)) if left != right else (0, len(text))
        edits = formatting.edits(text, *scope)
        if not edits:
            self.status.setText(tr("No sentence breaks added"))
            return
        changes = [(offsets[a], offsets[b], value) for a, b, value in edits]
        cursor.beginEditBlock()
        for a, b, value in reversed(changes):
            cursor.setPosition(a)
            cursor.setPosition(b, QTextCursor.KeepAnchor)
            cursor.insertText(value)
        cursor.endEditBlock()
        if left != right:
            cursor.setPosition(left)
            cursor.setPosition(right + sum(len(v) - (b-a) for a, b, v in changes), QTextCursor.KeepAnchor)
        else:
            cursor.setPosition(left + sum(len(v) - (min(b, left)-a) for a, b, v in changes if a < left))
        editor.setTextCursor(cursor)
        editor.setFocus()
        self.status.setText(tr("Line breaks added: %@", len(changes)))

    def comment(self):
        if self.current():
            c = self.current().textCursor()
            if not c.hasSelection():
                c.select(QTextCursor.LineUnderCursor)
            lines = c.selectedText().split("\u2029")
            remove = all(s.startswith("%") for s in lines)
            c.insertText("\n".join((s[1:] if remove else "%" + s) for s in lines))

    def fold(self):
        e = self.current()
        if not e:
            return
        b = e.textCursor().block().next()
        show = not b.isVisible()
        while b.isValid() and not re.match(r"\s*\\(?:(?:sub)*section|end|chapter)\b", b.text()):
            b.setVisible(show)
            b.setLineCount(1 if show else 0)
            b = b.next()
        e.document().markContentsDirty(0, e.document().characterCount())
        e.viewport().update()

    def snippets(self):
        if self.current():
            entries = [
                r"\alpha",
                r"\beta",
                r"\gamma",
                r"\sum_{i=1}^n",
                r"\frac{}{}",
                r"\sqrt{}",
                "\\begin{equation}\n\n\\end{equation}",
                "\\begin{figure}\n\\centering\n\\includegraphics[width=\\linewidth]{}\n\\caption{}\n\\end{figure}",
                "\\begin{table}\n\\begin{tabular}{ll}\nA & B \\\\\n\\end{tabular}\n\\end{table}",
            ]
            val, ok = QInputDialog.getItem(self, tr("Insert"), tr("Snippets"), entries, 0, False)
            if ok:
                self.current().insertPlainText(val)

    def changeEvent(self, event):
        if event.type() == QEvent.ActivationChange and not self.isActiveWindow() and hasattr(self, "hover_timer"):
            self.hide_equation()
        super().changeEvent(event)

    @staticmethod
    def ref_at(cursor):
        block = cursor.block()
        text = block.text()
        pos = len(text.encode("utf-16-le")[:2*cursor.positionInBlock()].decode("utf-16-le", "ignore"))
        match = references.locate(text, pos)
        if not match:
            return None
        key, start, end = match
        offset = block.position()
        return (key, offset + len(text[:start].encode("utf-16-le")) // 2,
                offset + len(text[:end].encode("utf-16-le")) // 2)

    def move_preview(self, editor, point):
        if editor is not self.current():
            return
        if self.math_tip.isVisible() and self.math_tip.geometry().adjusted(-3, -4, 3, 4).contains(
                editor.viewport().mapTo(self, point)):
            self.hover_timer.stop()
            self.dismiss_timer.stop()
            self.pending_ref = None
            return
        cursor = editor.cursorForPosition(point)
        ref = self.ref_at(cursor)
        self.hover_position = point
        if self.preview_range and self.preview_range[0] <= cursor.position() <= self.preview_range[1]:
            if (ref[0] if ref else None) == self.preview_key:
                self.hover_timer.stop()
                self.dismiss_timer.stop()
                self.pending_ref = None
                return
        if ref and ref == self.pending_ref and self.hover_timer.isActive():
            return
        self.defer_preview_close()
        self.pending_ref = ref
        self.hover_timer.start(400 if ref else 450)

    def defer_preview_close(self):
        self.hover_timer.stop()
        self.pending_ref = None
        if self.preview_range and not self.dismiss_timer.isActive():
            self.dismiss_timer.start(220)

    def dismiss_preview(self):
        self.dismiss_timer.stop()
        self.equation_token += 1
        self.preview_range = self.preview_key = None
        self.math_tip.hide()

    def hide_equation(self, *_):
        self.hover_timer.stop()
        self.pending_ref = None
        self.dismiss_preview()

    def equation(self, point=None):
        e = self.current()
        if not e:
            return
        self.hide_equation()
        token = self.equation_token
        cursor = e.textCursor() if point is None else e.cursorForPosition(point)
        active = e.toPlainText()
        ref = self.ref_at(cursor)
        key = ref[0] if ref else None
        selection = cursor.selectedText() if point is None else ""
        found = None if key else equations.locate(active, cursor.position(), selection)
        span = found[0] if found else None
        if ref:
            self.preview_key = key
            self.preview_range = ref[1:]
        elif found:
            self.preview_range = ((cursor.selectionStart(), cursor.selectionEnd()) if selection else
                                  tuple(len(active[:n].encode("utf-16-le")) // 2 for n in found[1:]))
        else:
            if point is None:
                self.status.setText(tr("Select an equation or place the cursor inside it."))
            return
        main = self.roles.get("MAIN") if self.roles else None
        root = self.root
        buffers = {tab.path: tab.toPlainText() for tab in self.all_editors() if key or tab.path == main}
        dark = self.theme.currentText() not in ("Apple White", "Nature Light", "Solarized", "Latte")
        tip = self.math_tip
        bg = "#2b2b2b" if dark else "#ffffff"
        tip.setStyleSheet(f"background: {bg}; border: 1px solid #868996; border-radius: 8px; padding: 3px")
        anchor = e.cursorRect(cursor)

        def show():
            area = e.viewport().rect().adjusted(4, 4, -4, -4)
            below = area.bottom() - anchor.bottom() - 6
            above = anchor.top() - area.top() - 6
            tip.setMaximumSize(max(1, min(580, area.width())), max(44, below, above))
            tip.adjustSize()
            x = max(area.left(), min(anchor.center().x() - tip.width() // 2, area.right() - tip.width()))
            y = anchor.bottom() + 6 if below >= tip.height() else anchor.top() - 6 - tip.height()
            y = max(area.top(), min(y, area.bottom() - tip.height()))
            tip.move(e.viewport().mapTo(self, QPoint(x, y)))
            tip.show()
            tip.raise_()

        def work():
            if key:
                kind, item, location, sources = references.resolve(key, root, main or e_path, e_path, buffers)
                if kind == "message":
                    return "text", tr(item, location), ""
                if kind == "source":
                    return "text", location + "\n" + item, ""
                if kind == "figure":
                    return ("figure_pdf" if item.suffix.lower()==".pdf" else "image"), item.read_bytes(), location
                try:
                    doc = equations.document((item, kind == "equation"), sources, dark, table=kind=="table")
                    return "pdf", equations.render(doc), location
                except Exception:
                    return "text", location + "\n" + item[:320], ""
            sources = [active]
            if main and main != e_path:
                sources.insert(0, buffers[main] if main in buffers else svc.decode(main))
            return "pdf", equations.render(equations.document(span, sources, dark)), ""

        def failure(message):
            if token == self.equation_token:
                tip.setText(tr(message))
                show()

        def done(result):
            if token != self.equation_token or e != self.current():
                return
            kind, data, location = result
            try:
                if kind == "text":
                    tip.setText(data)
                    show()
                    return
                if kind == "image":
                    image = QImage.fromData(data)
                    if image.isNull():
                        return failure(location)
                    max_w = max(40, min(500, e.viewport().width() - 32))
                    max_h = max(40, min(260, e.viewport().height() // 2 - 52))
                    pixmap = QPixmap.fromImage(image.scaled(2*max_w, 2*max_h, Qt.KeepAspectRatio, Qt.SmoothTransformation))
                    pixmap.setDevicePixelRatio(2)
                    tip.setPixmap(pixmap)
                    show()
                    return
                doc = pdfium.PdfDocument(data)
                page = doc[0]
                width, height = page.get_size()
                max_w = max(40, min(550, e.viewport().width() - 32))
                max_h = max(40, min(250, e.viewport().height() // 2 - 52))
                scale = min(1.65, max_w / width, max_h / height)
                bg = (32, 33, 37, 255) if dark and kind != "figure_pdf" else (250, 250, 250, 255)
                bmp = page.render(scale=2 * scale, rev_byteorder=True, prefer_bgrx=True, fill_color=bg)
                fmt = QImage.Format_RGB888 if bmp.n_channels == 3 else QImage.Format_RGBX8888
                pixels = bytes(bmp.buffer)
                image = QImage(pixels, bmp.width, bmp.height, bmp.stride, fmt)
                pixmap = QPixmap.fromImage(image)
                pixmap.setDevicePixelRatio(2)
                tip.setPixmap(pixmap)
                doc.close()
                show()
            except Exception:
                failure("Equation preview unavailable. Check the build log.")

        e_path = e.path
        tip.setText(tr("Loading reference…" if key else "Rendering equation..."))
        show()
        worker.run(work, done, failure)

    def toggle_link(self):
        self.linked = not self.linked
        prefs.setValue("link", self.linked)
        self.link_style()

    def link_style(self):
        self.link.setToolTip(tr("Unlink scrolling" if self.linked else "Link scrolling"))
        self.link.setStyleSheet("color:#4a9dff;border:1px solid #4293ff" if self.linked else "")

    def follow(self, origin):
        if (
            self.guard
            or not self.linked
            or not self.current()
            or not hasattr(self, "pdf")
            or self.viewer.currentWidget() != self.pdf
        ):
            return
        if origin not in (self.current(), self.pdf) or self.current().path.suffix.lower() != ".tex":
            return
        a = origin.verticalScrollBar()
        b = (self.pdf if origin == self.current() else self.current()).verticalScrollBar()
        if a.maximum() and b.maximum():
            self.guard = True
            b.setValue(round(b.maximum() * a.value() / a.maximum()))
            self.guard = False
            self.link.setStyleSheet("background:#1676ed;color:white")
            self.blue.start(430)

    def update_back(self, *_):
        pdf = self.viewer.currentWidget()
        tip = tr("Return to previous reading position")
        self.back_btn.setToolTip(tip)
        self.back_btn.setAccessibleName(tip)
        self.back_btn.setEnabled(bool(pdf and pdf.history))
        if pdf:
            pdf.inline_back.setToolTip(tip)
            pdf.inline_back.setAccessibleName(tip)

    def page(self, delta):
        pdf = self.viewer.currentWidget()
        pdf.go(min(pdf.visible or {0}) + delta)

    def zoom(self, scale):
        self.viewer.currentWidget().zoom(scale)

    def find_pdf(self):
        pdf = self.viewer.currentWidget()
        if pdf.document:
            text, ok = QInputDialog.getText(self, tr("Find in PDF..."), tr("Find"))
            if ok and text:
                for i in range(len(pdf.document)):
                    if text.casefold() in pdf.document[i].get_textpage().get_text_bounded().casefold():
                        pdf.go(i)
                        return
                report("No matches")

    def sync(self, reverse=None):
        exe = shutil.which("synctex.exe")
        if not exe or not self.stage or not self.current():
            return report("SyncTeX needs a successful build")
        if reverse:
            params = ["edit", "-o", "%d:%f:%f:%s" % (*reverse, self.pdfpath)]
        else:
            path = self.stage / self.current().path.relative_to(self.root)
            params = [
                "view",
                "-i",
                f"{self.current().textCursor().blockNumber() + 1}:1:{path}",
                "-o",
                str(self.pdfpath),
            ]
        result = subprocess.run(
            [exe, *params],
            cwd=self.pdfpath.parent,
            stdout=subprocess.PIPE,
            timeout=6,
            creationflags=svc.NO_WINDOW,
        )
        fields = dict(
            re.findall(r"(?m)^(\w+):(.+)$", result.stdout.decode("utf8", "replace").replace("\r", ""))
        )
        if reverse and "Input" in fields:
            path = (self.pdfpath.parent / fields["Input"]).resolve()
            if path.is_relative_to(self.stage):
                self.open(self.root / path.relative_to(self.stage))
                self.goto(int(fields["Line"]))
        elif "Page" in fields:
            self.viewer.setCurrentIndex(0)
            self.pdf.go(int(fields["Page"]) - 1, float(fields.get("y", 0)))

    def clean(self):
        if self.root and not self.stop and confirm(self, tr("Clean build files in %@?", self.root.name)):
            shutil.rmtree(svc.DATA / "builds" / svc.project_id(self.root), ignore_errors=True)
            self.build()

    def build(self, overrides=None):
        if self.stop:
            self.stop.set()
            return
        if not self.roles or not self.roles["MAIN"]:
            return report("No .tex file selected")
        if not overrides and not all(e.save() for e in self.all_editors()):
            return
        stop = self.stop = Event()
        main = self.roles["MAIN"]
        root = self.root
        engine = self.engine.currentText()
        self.log.clear()
        self.build_btn.setText("■  " + tr("Stop"))
        self.status.setText(tr("Compiling with %@...", engine))

        def finish(result):
            self.stop = None
            self.build_btn.setText("▶  " + tr("Compile"))
            if isinstance(result, str):
                self.status.setText(tr(result))
                self.log.appendPlainText(result)
                self.log.show()
                self.middle.setSizes([540, 200])
                return
            stage, pdf = result
            self.status.setText("✓ " + tr("Ready"))
            if overrides:
                self.show_preview(pdf)
                return
            if self.stage and self.stage != stage:
                shutil.rmtree(self.stage, ignore_errors=True)
            self.stage, self.pdfpath = stage, pdf
            self.pdf.load(main.with_suffix(".pdf"))
            self.viewer.setCurrentIndex(0)
            self.viewer.setTabText(0, pdf.name)
            if prefs.value(self.ident + "history", False, bool):
                worker.run(lambda: svc.snapshot(root, "Build"), lambda _: None)

        def log(text):
            worker.completed.emit(partial(self.log.appendPlainText, text))

        worker.run(
            lambda: svc.compile_project(root, main, engine, overrides or {}, stop, log), finish, finish
        )

    def show_preview(self, path):
        pdf = PDF(self)
        self.viewer.addTab(pdf, tr("Preview PDF"))
        self.viewer.setCurrentWidget(pdf)
        pdf.load(path)

    def pulse(self):
        if self.pulse_active or not prefs.value("share", True, bool):
            return
        self.pulse_timer.stop()
        token = self.tokens
        self.pulse_active = True

        def received(groups):
            if self.tokens == token:
                self.pulse_active = False
                self.stats = groups
                self.retry_delay = 0 if groups is not None else min(30, max(5, self.retry_delay * 2))
                self.refresh_count()
                self.pulse_timer.start((self.retry_delay or 30) * 1000)

        worker.run(lambda: svc.pulse(token), received, lambda _: received(None))

    def refresh_count(self):
        enabled = prefs.value("share", True, bool)
        pending = "Reconnecting…" if self.retry_delay else "Connecting…"
        self.online.setText(
            "●  "
            + (
                tr("%@ online", sum(self.stats.values()))
                if self.stats is not None
                else tr(pending if enabled else "Offline")
            )
        )
        self.online.setStyleSheet(
            "border:0;color:" + ("#39b674" if self.stats is not None else "#929399")
        )
        self.online.setToolTip(tr("Online by version"))

    def show_board(self):
        if self.board is None:
            self.board = RequestBoard(self)
        self.board.show()
        self.board.raise_()
        self.board.activateWindow()
        self.board.load(self.board.history)

    def versions(self):
        m = QMenu(self)
        m.addAction(tr("Online by version")).setEnabled(False)
        for v, n in sorted((self.stats or {}).items(), reverse=True):
            m.addAction("v" + v + "     " + str(n)).setEnabled(False)
        if self.retry_delay and not self.pulse_active:
            m.addAction(tr("Retry now"), self.pulse)
        m.addSeparator()
        m.addAction(tr("Version and random session only · 90 s")).setEnabled(False)
        action = m.addAction(tr("Share online status"))
        action.setCheckable(True)
        action.setChecked(prefs.value("share", True, bool))
        if m.exec(self.online.mapToGlobal(self.online.rect().topLeft())) == action:
            prefs.setValue("share", action.isChecked())
            self.tokens = uuid.uuid4().hex
            self.pulse_timer.stop()
            self.pulse_active = False
            self.retry_delay = 0
            self.stats = None
            self.refresh_count()
            self.pulse()

    def latest(self, manual=False):
        def offer(result):
            if result:
                v, asset = result
                if not manual and v == self.last_offer:
                    return
                self.last_offer = v
                if confirm(self, tr("LumenTex %@ is available", v) + "\n" + tr("Download update") + "?"):
                    if asset and asset.get("digest"):
                        worker.run(lambda: svc.download(asset), lambda _: None)
                    else:
                        webbrowser.open(svc.REPO + "/releases/latest")
            elif manual:
                QMessageBox.information(self, "LumenTex", tr("LumenTex %@ is up to date.", svc.VERSION))

        worker.run(
            svc.latest, offer, lambda _: report("Could not check for updates.") if manual else None
        )

    def versions_saved(self):
        return sorted(svc.history(self.root).glob("*.zip"), reverse=True)

    def baseline(self):
        if not self.root:
            return
        if any(e.document().isModified() for e in self.all_editors()):
            return report("Save your edits before starting history.")
        versions = self.versions_saved()
        if not versions:
            if not confirm(
                self, tr("Start History") + "?\n" + str(self.root) + " → " + str(svc.history(self.root))
            ):
                return
            revision = svc.snapshot(self.root, "Original")
            prefs.setValue(self.ident + "history", True)
            prefs.setValue(self.ident + "base", revision.name)
            return revision
        return next((p for p in versions if p.name == prefs.value(self.ident + "base")), versions[-1])

    def review(self):
        revision = self.baseline()
        if not revision:
            return
        d = dialog(self, "Review", 920, 660)
        text = svc.diff(self.root, revision)
        box = readonly(text or tr("All saved changes reviewed"))
        numeric = QCheckBox(tr("Numbers only"))
        numeric.toggled.connect(
            lambda yes: box.setPlainText(
                "\n".join(
                    s
                    for s in text.splitlines()
                    if s.startswith(("+++", "---")) or re.search(r"^[+-].*\d", s)
                )
                if yes
                else text
            )
        )

        def accept():
            prefs.setValue(self.ident + "base", svc.snapshot(self.root, "Review").name)
            d.accept()

        d.box.addWidget(
            row(numeric, None, button(tr("Accept all"), accept), button(tr("History"), self.history))
        )
        d.box.addWidget(box)
        d.exec()

    def history(self):
        if not self.baseline():
            return
        versions = self.versions_saved()
        d = dialog(self, "History", 850, 600)
        picker = QComboBox()
        for path in versions:
            with zipfile.ZipFile(path) as z:
                picker.addItem(path.stem[:15] + "   " + z.comment.decode("utf8", "replace"))
        files = QComboBox()
        contents = readonly()

        def show(*_):
            if files.currentText():
                with zipfile.ZipFile(versions[picker.currentIndex()]) as z:
                    contents.setPlainText(z.read(files.currentText()).decode("utf-8-sig", "replace"))

        def refresh(*_):
            files.clear()
            with zipfile.ZipFile(versions[picker.currentIndex()]) as z:
                files.addItems([n for n in z.namelist() if Path(n).suffix.lower() in svc.SOURCES])
            show()

        def restore():
            name = files.currentText()
            path = (self.root / name).resolve()
            if not name or not path.is_relative_to(self.root):
                return
            if confirm(d, tr("Restore %@ files from “%@”?", 1, picker.currentText()) + "\n" + name):
                svc.snapshot(self.root, "Before restore")
                path.parent.mkdir(exist_ok=True, parents=True)
                with zipfile.ZipFile(versions[picker.currentIndex()]) as z:
                    svc.atomic(path, z.read(name))
                self.external()
                self.refresh()
                d.accept()

        def milestone():
            title, ok = QInputDialog.getText(d, tr("Milestone…"), tr("Name this milestone"))
            if title and ok:
                svc.snapshot(self.root, title)
                d.accept()

        picker.currentIndexChanged.connect(refresh)
        files.currentIndexChanged.connect(show)
        d.box.addWidget(row(picker, files, None, button(tr("Milestone…"), milestone)))
        d.box.addWidget(contents)
        d.box.addWidget(
            row(button(tr("PDF comparison"), self.compare), None, button(tr("Restore file…"), restore))
        )
        refresh()
        d.exec()

    def compare(self):
        if not self.root or not self.roles["MAIN"]:
            return
        name = self.roles["MAIN"].with_suffix(".pdf").relative_to(self.root).as_posix()
        revisions = []
        for file in self.versions_saved():
            with zipfile.ZipFile(file) as z:
                if name in z.namelist():
                    revisions.append(file)
        if len(revisions) < 2:
            return report("Two PDF versions needed")
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            d = dialog(self, "PDF comparison", 1120, 760)
            picks = [combo([p.stem for p in revisions]) for _ in range(2)]
            picks[0].setCurrentIndex(1)
            a, b = PDF(self), PDF(self)
            split = QSplitter()
            split.addWidget(a)
            split.addWidget(b)
            count = QLabel()
            changes = []

            def load(*_):
                for i, view in enumerate([a, b]):
                    with zipfile.ZipFile(revisions[picks[i].currentIndex()]) as z:
                        path = Path(tmp) / f"{i}.pdf"
                        path.write_bytes(z.read(name))
                        view.scale = 0.76
                        view.load(path)
                changes.clear()
                for n in range(max(len(a.pages), len(b.pages))):
                    if n >= min(len(a.pages), len(b.pages)) or bytes(
                        a.document[n].render(scale=0.5).buffer
                    ) != bytes(b.document[n].render(scale=0.5).buffer):
                        changes.append(n)
                count.setText(str(len(changes)) if changes else tr("No visible changes detected"))

            def jump():
                if changes:
                    n = changes.pop(0)
                    changes.append(n)
                    a.go(n)
                    b.go(n)

            for c in picks:
                c.currentIndexChanged.connect(load)
            d.box.addWidget(row(*picks, None, count, button(tr("Next change"), jump)))
            d.box.addWidget(split)
            load()
            d.exec()

    def sources(self):
        open_files = {e.path: e.toPlainText() for e in self.all_editors()}
        return {
            p: (open_files[p] if p in open_files else svc.decode(p))
            for p in self.paths
            if p.suffix.lower() in (".tex", ".bib")
        }

    def references(self):
        if not self.root:
            return
        sources = self.sources()
        bibs = [p for p in sources if p.suffix == ".bib"]
        refs = [
            (m[1], p, m[0])
            for p in bibs
            for m in re.finditer(r"(?ms)^@\w+\s*\{\s*([^,]+),.*?(?=^@|\Z)", sources[p])
        ]
        d = dialog(self, "References", 850, 620)
        query = QLineEdit()
        query.setPlaceholderText(tr("Search"))
        keys = QListWidget()
        details = readonly()

        def filter_rows(*_):
            keys.clear()
            for k, p, t in refs:
                if query.text().casefold() in t.casefold():
                    keys.addItem(k)
                    keys.item(keys.count() - 1).setData(Qt.UserRole, t)

        def show(item):
            key = item.text()
            uses = [
                f"{p.name}:{i}  {line}"
                for p, s in sources.items()
                if p.suffix == ".tex"
                for i, line in enumerate(s.splitlines(), 1)
                if key in line and "cite" in line
            ]
            details.setPlainText(item.data(Qt.UserRole) + "\n" + "\n".join(uses))

        def copy():
            if keys.currentItem():
                app.clipboard().setText("\\cite{" + keys.currentItem().text() + "}")

        def rename():
            if not keys.currentItem():
                return
            key = keys.currentItem().text()
            new, ok = QInputDialog.getText(d, tr("Rename key…"), key)
            if (
                not ok
                or not re.fullmatch(r"[\w:.-]+", new)
                or new in [x[0] for x in refs]
                or sum(x[0] == key for x in refs) != 1
            ):
                return
            for path, text in sources.items():

                def change(m):
                    return m[1] + re.sub(r"(?<![\w:.-])" + re.escape(key) + r"(?![\w:.-])", new, m[2])

                updated = re.sub(
                    r"(@\w+\s*\{\s*)([^,]+)"
                    if path.suffix == ".bib"
                    else r"(\\\w*cite\w*(?:\[[^\]]*\])*\{)([^}]+)",
                    change,
                    text,
                )
                if updated != text:
                    self.apply(path, text, updated)
            d.accept()

        def lookup():
            if not bibs:
                return report("Add a .bib file to this project first.")
            doi, ok = QInputDialog.getText(
                d,
                tr("Import DOI…"),
                tr("Lookup sends only the DOI to Crossref. You can also paste a BibTeX entry below."),
            )
            if not ok:
                return
            if not re.fullmatch(r"10\.\d{4,9}/\S+", doi):
                return report("Enter a valid DOI.")
            from urllib.parse import quote
            from urllib.request import urlopen

            with urlopen(
                "https://api.crossref.org/works/"
                + quote(doi, safe="")
                + "/transform/application/x-bibtex",
                timeout=12,
            ) as response:
                entry = response.read(32768).decode().strip()
            if entry.startswith("@") and confirm(d, entry):
                p = self.roles["REF"] or bibs[0]
                self.apply(p, sources[p], sources[p] + "\n" + entry + "\n")
                d.accept()

        keys.itemClicked.connect(show)
        query.textChanged.connect(filter_rows)
        filter_rows()
        d.box.addWidget(row(query, button(tr("Import DOI…"), lookup)))
        d.box.addWidget(keys)
        d.box.addWidget(details)
        d.box.addWidget(row(button(tr("Rename key…"), rename), button(tr("Copy citation"), copy)))
        d.exec()

    def inspect(self):
        if not self.root:
            return
        import collections

        sources = self.sources()
        text = "\n".join(sources.values())
        labels = collections.Counter(re.findall(r"\\label\{([^}]+)\}", text))
        refs = set(re.findall(r"\\(?:eq|auto|page)?ref\{([^}]+)\}", text))
        bib = collections.Counter(re.findall(r"@\w+\s*\{\s*([^,]+),", text))
        cited = {
            v.strip()
            for items in re.findall(r"\\\w*cite\w*(?:\[[^\]]*\])*\{([^}]+)\}", text)
            for v in items.split(",")
        }
        results = []
        for name, known, used in [("label", labels, refs), ("BibTeX", bib, cited)]:
            for group, keys in [
                ("Missing", used - known.keys()),
                ("Duplicates", [k for k, n in known.items() if n > 1]),
                ("Unused", known.keys() - used),
            ]:
                results.extend(f"{tr(group)} · {name} · {k}" for k in sorted(keys))
        results.extend(
            line
            for line in self.log.toPlainText().splitlines()
            if "full \\" in line or "Warning:" in line
        )
        numbers = [
            f"{p.name}:{i}    {l}"
            for p, s in sources.items()
            if p.suffix == ".tex"
            for i, l in enumerate(s.splitlines(), 1)
            if re.search(r"\d+(?:\.\d+|\\%|\s+samples)", l)
        ]
        pages = []
        if self.pdf.document:
            for i in range(len(self.pdf.document)):
                page = self.pdf.document[i]
                pages.append(
                    f"PDF {i + 1}  {page.get_size()} pt  ·  {page.get_textpage().count_chars()} chars"
                )
        d = dialog(self, "Inspector")
        tabs = QTabWidget()
        for label, values in [("Checks", results), ("Numbers", numbers), ("PDF", pages)]:
            tabs.addTab(readonly("\n".join(values)), tr(label) + f" ({len(values)})")
        d.box.addWidget(tabs)
        d.exec()

    def apply(self, path, original, new):
        e = self.open(path)
        if not e or e.toPlainText() != original:
            return report("The file has changed on disk.")
        if original == new:
            return True
        # Preserve attributes outside the revision. Qt positions are UTF-16 offsets.
        prefix = os.path.commonprefix((original, new))
        tail = os.path.commonprefix((original[len(prefix):][::-1], new[len(prefix):][::-1]))
        end = len(original) - len(tail)
        c = e.textCursor()
        c.setPosition(len(prefix.encode("utf-16-le")) // 2)
        c.setPosition(len(original[:end].encode("utf-16-le")) // 2, QTextCursor.KeepAnchor)
        c.insertText(new[len(prefix):len(new) - len(tail)])
        e.highlighter.rehighlight()
        return True

    def ask(self):
        e = self.current()
        if not e:
            return report("Open a TeX source first.")
        from difflib import unified_diff

        d = dialog(self, "Ask Codex…", 740, 690)
        mode = combo([tr("Continue"), tr("Branch")])
        conv = QComboBox()
        conv.setEditable(True)
        conv.addItem(tr("New conversation"), "")
        linked = prefs.value(self.ident + "thread", "")
        if linked:
            conv.addItem(linked, linked)
            conv.setCurrentIndex(1)
        scope = combo([tr(k) for k in ["Selection", "Paragraph", "Section", "File", "Whole paper"]])
        if not e.textCursor().hasSelection():
            scope.setCurrentIndex(1)
        instruction = QPlainTextEdit()
        instruction.setPlaceholderText(tr("Ask a question or describe the revision…"))
        instruction.setMaximumHeight(90)
        reply = readonly()
        changes = QListWidget()
        detail = readonly()
        proposals = []
        source = {}
        active = []
        stopped = Event()
        session = {}
        effort = QComboBox()
        effort.addItem(tr("Auto"), None)
        effort.setToolTip(tr("Choose reasoning effort for the next message and follow-ups"))

        def show_levels(models):
            if stopped.is_set():
                return
            levels = {"low": "Low", "medium": "Medium", "high": "High", "xhigh": "Extra high",
                      "max": "Max", "ultra": "Ultra", "persistent": "Persistent", "minimal": "Minimal"}
            for level in svc.effort_options(models):
                effort.addItem(tr(levels.get(level, level)), level)

        worker.run(lambda: svc.codex("", False, None, stopped, lambda _: None, active, levels_only=True),
                   show_levels, lambda _: None)

        def cancel():
            stopped.set()
            for p in active:
                if p.poll() is None:
                    p.terminate()

        def sessions():
            def fill(threads):
                for t in threads:
                    conv.addItem((t.get("name") or t.get("preview") or t["id"])[:65], t["id"])

            worker.run(lambda: svc.codex("", False, None, stopped, lambda _: None, active), fill)

        def capture():
            full = e.toPlainText()
            index = scope.currentIndex()
            if index == 4:
                values = self.sources()
                selected = {}

                def add(path):
                    if path in selected or path not in values or path.suffix.lower() != ".tex":
                        return
                    selected[path] = values[path]
                    for name in re.findall(
                        r"\\(?:input|include)\{([^}]+)\}", re.sub(r"(?m)(?<!\\)%.*", "", values[path])
                    ):
                        for base in [path.parent, self.root]:
                            target = (base / name).resolve()
                            if target.suffix != ".tex":
                                target = target.with_suffix(".tex")
                            if target in values:
                                add(target)
                                break

                add(self.roles["MAIN"])
                return selected
            c = e.textCursor()
            start = len(full.encode("utf-16-le")[: c.position() * 2].decode("utf-16-le", "ignore"))
            if index == 0:
                chunk = c.selectedText().replace("\u2029", "\n")
            elif index in (1, 2):
                pattern = r"\n\s*\n" if index == 1 else r"(?m)^\\(?:sub)*section\b"
                bounds = [0] + [m.start() for m in re.finditer(pattern, full)] + [len(full) + 1]
                chunk = full[max(n for n in bounds if n <= start) : min(n for n in bounds if n > start)]
            else:
                chunk = full
            return {e.path: chunk} if chunk.strip() else {}

        def render():
            changes.clear()
            for path, before, after in proposals:
                changes.addItem(path.name + "  ·  " + before[:58])
            if proposals:
                changes.setCurrentRow(0)
            else:
                detail.clear()

        def show(i):
            if 0 <= i < len(proposals):
                _, a, b = proposals[i]
                detail.setPlainText("\n".join(unified_diff(a.splitlines(), b.splitlines(), lineterm="")))

        def send(force_branch=False):
            if not go.isEnabled() or stopped.is_set():
                return
            selected = capture()
            if not selected or not instruction.toPlainText().strip():
                return
            if sum(map(len, selected.values())) > 250000:
                return report("Choose a smaller scope.")
            if scope.currentIndex() == 4 and not confirm(
                d,
                tr("Send %@ TeX source(s) to Codex?", len(selected))
                + "\n"
                + "\n".join(p.name for p in selected),
            ):
                return
            submitted = self.sources()
            names = {p.relative_to(self.root).as_posix(): p for p in selected}
            prompt = (
                "Answer the request without tools. Suggest only literal unique replacements within the supplied sources. "
                "Preserve LaTeX. Return no edits for questions.\n"
                + instruction.toPlainText()
                + "\n"
                + json.dumps({n: selected[p] for n, p in names.items()}, ensure_ascii=False)
            )
            tid = (
                conv.currentData()
                if conv.currentText() == conv.itemText(conv.currentIndex())
                else conv.currentText()
            )
            branch = force_branch or mode.currentIndex() == 1
            if force_branch and not tid:
                return
            branch_now.hide()

            def pending(busy):
                for control in (go, mode, conv, scope, actions, changes, effort):
                    control.setEnabled(not busy)
                instruction.setReadOnly(busy)

            pending(True)
            reply.setPlainText(tr("Connecting to Codex…"))

            def done(pair):
                if stopped.is_set():
                    return
                pending(False)
                source.clear()
                source.update(submitted)
                proposals.clear()
                instruction.clear()
                go.setText(tr("Send   ⌘↩").split()[0])
                tid, data = pair
                prefs.setValue(self.ident + "thread", tid)
                conv.addItem(tid, tid)
                conv.setCurrentIndex(conv.count() - 1)
                mode.setCurrentIndex(0)
                reply.setPlainText(data["reply"])
                for edit in data["edits"]:
                    path = names.get(edit["file"])
                    before, after = edit["before"], edit["after"]
                    if (
                        path
                        and before
                        and before in selected[path]
                        and source[path].count(before) == 1
                        and before != after
                    ):
                        proposals.append((path, before, after))
                render()

            def error(msg):
                if stopped.is_set():
                    return
                pending(False)
                if msg == svc.THREAD_IN_USE:
                    branch_now.show()
                    go.setText(tr("Retry   ⌘↩").split("  ")[0])
                reply.setPlainText(tr(msg))

            def emit(text):
                worker.completed.emit(lambda: None if stopped.is_set() else reply.setPlainText(text))

            selected_effort = effort.currentData()
            worker.run(lambda: svc.codex(tid, branch, prompt, stopped, emit, active,
                                         session=session, effort=selected_effort), done, error)

        def accept(yes, all_items=False):
            for i in reversed(range(len(proposals))) if all_items else [changes.currentRow()]:
                if i < 0:
                    return
                path, before, after = proposals[i]
                if yes:
                    if source[path].count(before) != 1:
                        return report("The file has changed on disk.")
                    new = source[path].replace(before, after)
                    if not self.apply(path, source[path], new):
                        return
                    source[path] = new
                proposals.pop(i)
            render()

        def preview():
            candidate = source.copy()
            for p, a, b in proposals:
                if candidate[p].count(a) != 1:
                    return report("The file has changed on disk.")
                candidate[p] = candidate[p].replace(a, b)
            if candidate and not self.stop:
                self.build(candidate)

        go = button(tr("Send   ⌘↩").split()[0], send)
        branch_now = button(tr("Branch and send"), lambda: send(True))
        branch_now.hide()

        def clear_conflict(*_):
            branch_now.hide()
            go.setText(tr("Send   ⌘↩").split()[0])

        conv.currentTextChanged.connect(clear_conflict)
        mode.currentIndexChanged.connect(clear_conflict)
        changes.currentRowChanged.connect(show)
        d.box.addWidget(row(mode, conv, button(tr("Search"), sessions), scope))
        d.box.addWidget(
            row(
                button(
                    tr("Source for this request"),
                    lambda: reply.setPlainText("\n".join(capture().values())),
                ),
                None,
                QLabel(tr("Reasoning")),
                effort,
                button(tr("Stop"), d.reject),
                branch_now,
                go,
            )
        )
        for w in (instruction, reply, changes, detail):
            d.box.addWidget(w)
        actions = row(
            button(tr("Preview PDF"), preview),
            None,
            button(tr("Reject"), lambda: accept(False)),
            button(tr("Accept"), lambda: accept(True)),
            button(tr("Accept all"), lambda: accept(True, True)),
        )
        d.box.addWidget(actions)
        d.exec()
        cancel()


if __name__ == "__main__":
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)
    svc.DATA.mkdir(parents=True, exist_ok=True)
    worker = Bridge()
    app.setStyle("Fusion")
    for font_path in BASE.glob("XCharter-*.otf"):
        QFontDatabase.addApplicationFont(str(font_path))
    family = next(
        (
            name
            for name in ("Charter", "Bitstream Charter", "XCharter", "Georgia", "Cambria")
            if name in QFontDatabase.families()
        ),
        "Serif",
    )
    sys.excepthook = lambda t, val, tb: report(str(val))
    window = Window()
    window.show()
    sys.exit(app.exec())
