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
import updater
import equations
import formatting
import references
import pdflinks


class _WindowsInstance:
    """One owner per portable installation and Windows session."""

    def __init__(self, folder):
        import _winapi as win
        import mmap

        key = "Local\\LumenTex." + uuid.uuid5(uuid.NAMESPACE_URL, folder.as_uri().casefold()).hex
        # Create the auto-reset event first so a second launch during Qt startup
        # can leave a wake-up pending until the main window is ready.
        self.wake = win.CreateEventW(0, False, False, key + ".activate")
        self.pid = mmap.mmap(-1, 4, tagname=key + ".pid")
        self.lock = win.CreateMutexW(0, False, key + ".mutex")
        # An abandoned mutex also grants ownership after an unexpected exit.
        if win.WaitForSingleObject(self.lock, 100) == win.WAIT_TIMEOUT:
            import ctypes

            owner = int.from_bytes(self.pid[:], "little")
            if 0 < owner < 0xFFFFFFFF:
                ctypes.windll.user32.AllowSetForegroundWindow(owner)
            win.SetEvent(self.wake)
            sys.exit(0)
        self.pid[:] = os.getpid().to_bytes(4, "little")

    def run(self, app, window, worker):
        import _winapi as win

        def activate():
            if window.isMinimized():
                window.setWindowState(window.windowState() & ~Qt.WindowMinimized)
            if not window.isVisible():
                window.show()
            target = app.activeModalWidget() or window
            target.raise_()
            target.activateWindow()

        # Wait without polling. Only the Qt thread may restore the window.
        stopping = Event()

        def listen():
            while True:
                win.WaitForSingleObject(self.wake, win.INFINITE)
                if stopping.is_set():
                    return
                worker.completed.emit(activate)

        listener = Thread(target=listen, daemon=True)
        listener.start()
        try:
            return app.exec()
        finally:
            stopping.set()
            win.SetEvent(self.wake)
            listener.join()
            self.pid.close()
            win.CloseHandle(self.wake)
            win.ReleaseMutex(self.lock)
            win.CloseHandle(self.lock)


BASE = svc.BASE
if __name__ == "__main__" and os.name == "nt":
    instance = _WindowsInstance(BASE)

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
    QTextFormat,
    QShortcut,
    QImage,
    QPixmap,
)
from PySide6.QtWidgets import (
    QApplication,
    QMainWindow,
    QWidget,
    QPlainTextEdit,
    QPlainTextDocumentLayout,
    QTreeWidgetItem,
    QListWidget,
    QSplitter,
    QVBoxLayout,
    QHBoxLayout,
    QButtonGroup,
    QMenu,
    QTextEdit,
    QLineEdit,
    QPushButton,
    QLabel,
    QComboBox,
    QCheckBox,
    QMessageBox,
    QProgressDialog,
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
import workspace as ui
import sheets
from editorial import font, glyph, DARK, THEMES


def local_preferences():
    path = svc.DATA / "config" / "LumenTex.ini"
    settings = QSettings(str(path), QSettings.IniFormat)
    settings.setFallbacksEnabled(False)
    return settings


if __name__ == "__main__":
    try:
        svc.prepare_storage()
        QSettings.setDefaultFormat(QSettings.IniFormat)
        QSettings.setPath(QSettings.IniFormat, QSettings.UserScope, str(svc.DATA / "config"))
    except OSError as error:
        app = QApplication(sys.argv)
        QMessageBox.warning(None, "LumenTex", f"{svc.DATA}\n{error}")
        sys.exit(1)

prefs = local_preferences()
catalog = json.loads((BASE / "languages.json").read_text(encoding="utf8"))
catalog.update(
    {
        "Menu  ·  F10": ["Menu  ·  F10", "菜单  ·  F10", "メニュー  ·  F10", "메뉴  ·  F10", "Menü  ·  F10"],
        "Close": ["Close", "关闭", "閉じる", "닫기", "Schließen"],
        "Minimize": ["Minimize", "最小化", "最小化", "최소화", "Minimieren"],
        "Maximize": [
            "Maximize / Restore",
            "最大化或还原",
            "最大化 / 復元",
            "최대화 / 복원",
            "Maximieren / Wiederherstellen",
        ],
        "Toggle Light / Dark": ["Toggle Light / Dark", "切换浅色或深色", "明暗を切り替え", "밝게 / 어둡게", "Hell / Dunkel"],
        "Engine": ["Engine", "编译引擎", "エンジン", "엔진", "Compiler"],
        "Export as ZIP…": ["Export as ZIP…", "导出为 ZIP…", "ZIP として書き出す…", "ZIP으로 내보내기…", "Als ZIP exportieren…"],
        "Save all changes before exporting?": [
            "Save all changes before exporting?", "有尚未保存的修改，是否全部保存后再导出？",
            "書き出す前にすべての変更を保存しますか？", "내보내기 전에 모든 변경 사항을 저장할까요?",
            "Alle Änderungen vor dem Export speichern?",
        ],
        "Existing PDFs will be included without recompiling.": [
            "Existing PDFs will be included without recompiling.", "将包含已有的 PDF，导出时不会重新编译。",
            "再コンパイルせずに既存の PDF を含めます。", "다시 컴파일하지 않고 기존 PDF를 포함합니다.",
            "Vorhandene PDFs werden ohne erneutes Kompilieren übernommen.",
        ],
        "Replace “%@”?": ["Replace “%@”?", "是否替换“%@”？", "「%@」を置き換えますか？", "‘%@’을(를) 바꿀까요?", "„%@“ ersetzen?"],
        "Exporting ZIP…": ["Exporting ZIP…", "正在导出 ZIP…", "ZIP を書き出し中…", "ZIP 내보내는 중…", "ZIP wird exportiert…"],
        "Downloading and verifying…": [
            "Downloading and verifying…", "正在下载并校验更新包…", "ダウンロードして検証中…",
            "다운로드 및 검증 중…", "Download und Überprüfung…",
        ],
        "Preparing update…": [
            "Preparing update…", "正在准备更新…", "更新を準備中…", "업데이트 준비 중…", "Update wird vorbereitet…",
        ],
        "Portable update notice": [
            "The official build replaces local customizations. Your data stays in place. The current program will be backed up under data/backups/updates.",
            "官方版本会替换本地定制功能。保留 data 中的数据，当前程序将备份到 data/backups/updates。",
            "公式版はローカル変更を置き換えます。データは保持し、現行版を data/backups/updates に保存します。",
            "공식 버전이 로컬 변경 사항을 대체합니다. 데이터는 보존되며 현재 앱은 data/backups/updates에 백업됩니다.",
            "Lokale Anpassungen werden ersetzt. Daten bleiben erhalten. Sicherung unter data/backups/updates.",
        ],
        "No files to export.": [
            "No files to export.", "项目中没有可导出的文件。", "書き出せるファイルがありません。",
            "내보낼 파일이 없습니다.", "Keine Dateien zum Exportieren.",
        ],
        "ZIP export failed.": [
            "ZIP export failed.", "ZIP 导出失败。", "ZIP の書き出しに失敗しました。",
            "ZIP 내보내기에 실패했습니다.", "ZIP-Export fehlgeschlagen.",
        ],
    }
)
langs = {"en": "English", "zh": "简体中文", "ja": "日本語", "ko": "한국어", "de": "Deutsch"}
language = prefs.value("language", "en")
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
    return sheets.Sheet(parent, name, w, h)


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
    latex = [
        (r"[\{\}\[\]]", "brace"),
        (r"\$\$.*?\$\$|\$[^$\n]+\$|\\\[.*?\\\]|\\\(.*?\\\)", "math"),
        (r"\\[a-zA-Z@]+\*?|\\[%$&#_{}]", "keyword"),
        (
            r"\\(?:cite|citep|citet|autocite|parencite|textcite|ref|eqref|autoref|cref|Cref|pageref|label|input|include|includegraphics|bibliography|addbibresource|usepackage|documentclass)\*?(?:\[[^\]]*\])?\{[^}]*\}",
            "reference",
        ),
        (r"\\(?:begin|end)\{[^}]+\}", "environment"),
        (
            r"\\(?:part|chapter|section|subsection|subsubsection|paragraph|subparagraph|title|author)\*?(?:\[[^\]]*\])?\{[^}]*\}",
            "section",
        ),
        (r"(?<!\\)%.*$", "comment"),
    ]
    other = {
        ".bib": [
            (r'"(?:[^"\\]|\\.)*"', "string"),
            (r"^\s*[\w-]+\s*(?==)", "keyword"),
            (r"@[a-zA-Z]+\s*\{[^,\s}]*", "environment"),
            (r"^\s*%.*", "comment"),
        ],
        ".md": [
            (r"[^ ]*[*][*].+?[*][*]", "environment"),
            (r"^#{1,6}\s+.*", "section"),
            (r"\[[^\]]+\]\([^)]+\)", "keyword"),
        ],
        ".py": [
            (
                r"\b(?:def|class|import|from|as|return|if|elif|else|for|while|in|try|except|finally|with|yield|lambda|pass|break|continue|True|False|None|and|or|not|is|async|await)\b",
                "keyword",
            ),
            (r"\b\d+(?:\.\d+)?\b", "math"),
            (r"""".*?"|'.*?'""", "string"),
            (r"#.*$", "comment"),
        ],
        ".txt": [],
        ".csv": [],
    }

    def __init__(self, editor):
        super().__init__(editor.document())
        self.rules = [
            (re.compile(p), name) for p, name in self.other.get(editor.path.suffix.lower(), self.latex)
        ]
        self.apply(editor.owner.t)

    def apply(self, theme):
        self.formats = {}
        for _, name in self.rules:
            fmt = QTextCharFormat()
            fmt.setForeground(QColor(getattr(theme, name)))
            if name in ("section", "environment"):
                fmt.setFontWeight(QFont.Bold)
            if name == "comment":
                fmt.setFontItalic(True)
            self.formats[name] = fmt
        self.rehighlight()

    def highlightBlock(self, text):
        offsets = None
        if any(ord(c) > 0xFFFF for c in text):
            offsets = [0]
            for c in text:
                offsets.append(offsets[-1] + 1 + (ord(c) > 0xFFFF))
        for pattern, name in self.rules:
            for m in pattern.finditer(text):
                start, end = m.span()
                if offsets:
                    start, end = offsets[start], offsets[end]
                self.setFormat(start, end - start, self.formats[name])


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
                if event.position().x() >= self.width() - 9 and editor.foldable(block):
                    editor.setTextCursor(QTextCursor(block))
                    editor.owner.fold()
                    return
                cursor = QTextCursor(block)
                end = (
                    block.next().position()
                    if block.next().isValid()
                    else editor.document().characterCount() - 1
                )
                cursor.setPosition(end, QTextCursor.KeepAnchor)
                editor.setFocus()
                editor.setTextCursor(cursor)
                return
            block = block.next()

    def paintEvent(self, event):
        editor = self.parent()
        b = editor.firstVisibleBlock()
        painter = QPainter(self)
        t = editor.owner.t
        painter.fillRect(self.rect(), QColor(t.gutter))
        painter.fillRect(self.width() - 1, 0, 1, self.height(), QColor(t.rule))
        current = editor.textCursor().blockNumber()
        while b.isValid():
            y = round(editor.blockBoundingGeometry(b).translated(editor.contentOffset()).top())
            if y > self.height():
                break
            if b.isVisible():
                active = b.blockNumber() == current
                painter.setFont(font(12, 700 if active else 500))
                painter.setPen(QColor(t.current if active else t.number))
                h = editor.fontMetrics().height()
                painter.drawText(
                    QRect(0, y, self.width() - 10, h),
                    Qt.AlignRight | Qt.AlignVCenter,
                    str(b.blockNumber() + 1),
                )
                if editor.foldable(b):
                    name = "down" if b.next().isVisible() else "right"
                    glyph(painter, name, t.number, self.width() - 10, y + h / 2 - 4, 8)
            b = b.next()


class ManuscriptLayout(QPlainTextDocumentLayout):
    """Keep the Charter line pitch close to AppKit without editing document formats."""

    def blockBoundingRect(self, block):
        result = super().blockBoundingRect(block)
        if not block.isValid() or not block.isVisible() or not block.layout().lineCount():
            return result
        layout = block.layout()
        y = 0
        for n in range(layout.lineCount()):
            line = layout.lineAt(n)
            space = max(0, line.height() * 0.30)
            pos = line.position()
            pos.setY(y + space * 0.65)
            line.setPosition(pos)
            y += line.height() + space
        result.setHeight(y)
        return result


class Editor(QPlainTextEdit):
    def __init__(self, owner, path):
        super().__init__()
        self.owner, self.path = owner, path
        self.open_headings = set()
        self.setFrameStyle(QFrame.NoFrame)
        self.setObjectName("source")
        self.manuscript_layout = ManuscriptLayout(self.document())
        self.document().setDocumentLayout(self.manuscript_layout)
        self.document().setDocumentMargin(0)
        self.gutter = Gutter(self)
        self.updateRequest.connect(lambda *_: self.gutter.update())
        self.reload()
        self.highlighter = Highlight(self)
        self.refresh_style()
        self.blockCountChanged.connect(self.resize_gutter)
        self.cursorPositionChanged.connect(self.highlight_line)
        self.selectionChanged.connect(owner.selection_count)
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

    def refresh_style(self):
        self.setFont(self.owner.font_choice())
        self.setTabStopDistance(self.fontMetrics().horizontalAdvance("    "))
        self.highlighter.apply(self.owner.t)
        self.resize_gutter()
        self.highlight_line()

    def resize_gutter(self, *_):
        self.gutter_width = max(33, 16 + len(str(self.blockCount())) * 8)
        self.setViewportMargins(self.gutter_width + 20, 0, 10, 0)
        self.gutter.setGeometry(0, 0, self.gutter_width, self.height())

    def highlight_line(self):
        selection = QTextEdit.ExtraSelection()
        selection.format.setBackground(QColor(self.owner.t.active))
        selection.format.setProperty(QTextFormat.FullWidthSelection, True)
        selection.cursor = self.textCursor()
        selection.cursor.clearSelection()
        self.setExtraSelections([selection])
        self.gutter.update()

    @staticmethod
    def foldable(block):
        return block.next().isValid() and re.match(
            r"\s*\\(?:(?:sub)*section|chapter|begin)\*?\{", block.text()
        )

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
            self.gutter.setGeometry(0, 0, getattr(self, "gutter_width", 33), self.height())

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
        self.setObjectName("pdf")
        self.setFrameShape(QFrame.NoFrame)
        self.scale = 1.05
        self.fit_width = True
        self.refit = QTimer(self)
        self.refit.setSingleShot(True)
        self.refit.timeout.connect(self.fit_page)
        self.verticalScrollBar().valueChanged.connect(self.refresh_controls)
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
        self.inline_back.setStyleSheet(
            "background:#087cf0;color:white;border-radius:12px;padding:0;font-size:17px"
        )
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
            if self.fit_width and self.pages:
                self.refit.start(70)

    def page_index(self):
        y = self.verticalScrollBar().value() + self.viewport().height() // 2
        for i, page in enumerate(self.pages):
            if page.y() + page.height() >= y:
                return i
        return max(0, len(self.pages) - 1)

    def refresh_controls(self, *_):
        if self is self.owner.viewer.currentWidget():
            self.owner.viewer.update_controls()

    def fitted_scale(self):
        page_width = max(p[0] for p in self.sizes)
        return max(0.1, min(4.0, (self.viewport().width() - 26) / page_width))

    def fit_page(self):
        if self.fit_width and self.pages and self.viewport().width() > 50:
            target = self.fitted_scale()
            if abs(self.scale - target) > 0.001:
                v = self.verticalScrollBar()
                previous = v.value() / self.scale
                self.rescale(target)
                v.setValue(round(previous * target))
                self.refresh_controls()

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
        dest = pdflinks.destination(
            self.document, label.index, label.width(), label.height(), pos.x(), pos.y()
        )
        if dest is None:
            return
        n = dest[0]
        (x, y), lines = pdflinks.target(self.document, *dest)
        h, v = self.horizontalScrollBar(), self.verticalScrollBar()
        self.history.append((self.scale, h.value(), v.value()))
        del self.history[:-64]
        self.clear_mark()
        self.marked_page = self.pages[n]
        self.mark = [QRect(*(round(c * self.scale) for c in row)) for row in lines]
        if not self.mark:
            self.mark = [QRect(round(x * self.scale), round(y * self.scale), 1, 1)]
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
            self.fit_width = True
        old = self.verticalScrollBar().value() if self.path == path else 0
        self.path = path
        self.pages = []
        self.visible = set()
        self.document = None
        w = QWidget()
        w.setObjectName("paperStack")
        box = QVBoxLayout(w)
        box.setSpacing(12)
        box.setContentsMargins(10, 10, 10, 10)
        box.setSizeConstraint(QVBoxLayout.SizeConstraint.SetFixedSize)
        if path.suffix.lower() == ".pdf":
            self.document = pdfium.PdfDocument(path.read_bytes())
            self.sizes = [self.document.get_page_size(i) for i in range(len(self.document))]
            if self.fit_width and self.sizes and self.viewport().width() > 50:
                self.scale = self.fitted_scale()
            for i, (pw, ph) in enumerate(self.sizes):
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
        box.activate()
        w.resize(box.sizeHint())
        self.setWidget(w)
        self.verticalScrollBar().setValue(old)
        if self.fit_width:
            self.refit.start(20)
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
            dpr = self.devicePixelRatioF()
            bmp = page.render(scale=self.scale * max(1.75, dpr), rev_byteorder=True, prefer_bgrx=True)
            fmt = QImage.Format_RGB888 if bmp.n_channels == 3 else QImage.Format_RGBX8888
            data = bytes(bmp.buffer)
            q = QImage(data, bmp.width, bmp.height, bmp.stride, fmt)
            label = self.pages[i]
            pix = QPixmap.fromImage(q).scaled(
                label.size() * dpr, Qt.IgnoreAspectRatio, Qt.SmoothTransformation
            )
            pix.setDevicePixelRatio(dpr)
            label.setPixmap(pix)
            bmp.close()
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
        self.widget().layout().activate()
        self.widget().resize(self.widget().layout().sizeHint())
        self.render()
        self.place_back()

    def zoom(self, factor):
        if self.pages:
            self.fit_width = not factor
            v = self.verticalScrollBar()
            y = v.value() / self.scale
            scale = self.fitted_scale() if not factor else min(4, max(0.1, self.scale * factor))
            self.rescale(scale)
            v.setValue(
                round(y * scale)
                if self.marked_page is None
                else self.marked_page.y() + self.mark[0].top() - 50
            )
            self.refresh_controls()


class FeedbackMessage(QTextEdit):
    """Selectable plain text that wraps even long unbroken file paths."""

    def __init__(self, message):
        super().__init__()
        self.setReadOnly(True)
        self.setHorizontalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
        self.setVerticalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
        self.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Fixed)
        self.setStyleSheet("QTextEdit {background:transparent;border:0;padding:0}")
        self.document().setDocumentMargin(0)
        self.document().documentLayout().documentSizeChanged.connect(
            lambda size: self.setFixedHeight(int(size.height()) + 1)
        )
        self.setPlainText(message)


class RequestBoard(sheets.Sheet):
    platforms = {"mac": "Mac", "windows": "Windows"}

    def __init__(self, parent):
        super().__init__(parent, "Feature requests and bugs", 534, 510)
        self.setMinimumSize(460, 360)
        self.busy = self.more = self.history = False
        self.stack = [0]
        self.last = 0
        self.pending = None
        self.items = None
        self.tabs = self.segments(lambda i: self.load(bool(i)))
        self.refresh = button("↻", lambda: self.load(self.history))
        self.refresh.setFixedWidth(32)
        self.listing = QScrollArea()
        self.listing.setWidgetResizable(True)
        self.listing.setHorizontalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
        self.older = button("", lambda: self.load(self.history, self.stack + [self.last]))
        self.newer = button("", lambda: self.load(self.history, self.stack[:-1]))
        self.notice = QLabel()
        self.notice.setWordWrap(True)
        self.kinds = self.segments(self.state)
        self.platform = QComboBox()
        self.platform.addItem("", None)
        for key, label in self.platforms.items():
            self.platform.addItem(label, key)
        self.platform.setSizePolicy(QSizePolicy.Fixed, QSizePolicy.Fixed)
        self.platform.setSizeAdjustPolicy(QComboBox.AdjustToContents)
        self.platform.currentIndexChanged.connect(self.state)
        self.entry = QLineEdit()
        self.entry.returnPressed.connect(self.confirm_submission)
        self.send = button("", self.confirm_submission)
        self.help = QLabel()
        self.help.setObjectName("caption")
        self.help.setWordWrap(True)
        self.help.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Preferred)
        self.count = QLabel()
        self.entry.textChanged.connect(self.state)
        layout = self.box
        layout.setContentsMargins(18, 14, 18, 16)
        layout.setSpacing(9)
        layout.addWidget(row(self.tabs.parent(), self.refresh))
        layout.addWidget(self.listing, 1)
        self.paging = row(self.newer, None, self.older)
        layout.addWidget(self.paging)
        layout.addWidget(self.notice)
        layout.addWidget(row(self.kinds.parent(), self.platform))
        layout.addWidget(row(self.entry, self.send))
        layout.addWidget(row(self.help, self.count))
        for b in self.findChildren(QPushButton):
            b.setAutoDefault(False)
        self.translate()

    def segments(self, changed):
        strip = ui.panel("segments")
        strip.setParent(self)
        strip.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Fixed)
        layout = ui.box(strip, space=2, margins=(2, 2, 2, 2))
        group = QButtonGroup(strip)
        for index in range(2):
            b = QPushButton()
            b.setCheckable(True)
            b.setFixedHeight(25)
            b.setCursor(Qt.PointingHandCursor)
            group.addButton(b, index)
            layout.addWidget(b, 1)
        group.button(0).setChecked(True)
        group.idClicked.connect(changed)
        return group

    def recolor(self):
        t = self.w.t
        self.setStyleSheet(
            f"QDialog#sheet {{background:{t.bar};border:1px solid {t.edge}}}"
            f"QWidget#segments {{background:{t.control};border-radius:7px}}"
            "QWidget#segments QPushButton {background:transparent;border:0;padding:0 4px;border-radius:5px}"
            f"QWidget#segments QPushButton:hover {{background:{t.hover}}}"
            f"QWidget#segments QPushButton:checked {{background:{t.bg};border:1px solid {t.edge}}}"
            f"QScrollArea,QWidget#feedback {{background:{t.bg};border:0;border-radius:8px}}"
            f"QLabel#caption {{font-size:11px;color:{t.secondary}}}"
            f"QTextEdit {{font-family:'{self.w.ui_face}';font-size:{self.w.ui_size}px;color:{t.text}}}"
        )
        self.caption.label.setStyleSheet(f"color:{t.secondary};font-weight:600;font-size:13px")
        self.refresh.setStyleSheet("padding:0;font-size:18px")

    def translate(self):
        self.setWindowTitle(tr("Feature requests and bugs"))
        self.tabs.button(0).setText(tr("Pending"))
        self.tabs.button(1).setText(tr("Completed requests"))
        self.kinds.parent().setAccessibleName(tr("Feedback type"))
        self.kinds.button(0).setText(tr("Submit a feature request"))
        self.kinds.button(1).setText(tr("Report a bug"))
        self.platform.setAccessibleName(tr("Platform"))
        self.platform.setItemText(0, tr("Choose platform"))
        self.refresh.setToolTip(tr("Refresh"))
        self.newer.setText(tr("Newer requests"))
        self.older.setText(tr("Older requests"))
        self.send.setText(tr("Submit"))
        self.help.setText(tr("One request per message. Do not include personal information."))
        self.recolor()
        self.render_items()
        self.state()

    def label(self, platform, kind):
        name = self.platforms.get(platform, tr("Unknown platform"))
        return name + " · " + tr("Bug report" if kind == "bug" else "Feature request")

    def render_items(self):
        if self.items is None:
            return
        content = ui.panel("feedback")
        layout = ui.box(content, True, 10, (10, 10, 10, 10))
        if not self.items:
            empty = QLabel(tr("No completed requests yet" if self.history else "No pending requests"))
            empty.setObjectName("caption")
            empty.setAlignment(Qt.AlignCenter)
            empty.setMinimumHeight(72)
            layout.addWidget(empty)
        for item in self.items:
            line = QHBoxLayout()
            line.setSpacing(9)
            dot = QLabel("●")
            dot.setStyleSheet("color:" + ("#35be74" if item["version"] else "#93949b"))
            line.addWidget(dot, 0, Qt.AlignTop)
            number = QLabel(f"#{item['id']}")
            number.setObjectName("caption")
            line.addWidget(number, 0, Qt.AlignTop)
            text = QVBoxLayout()
            text.setSpacing(3)
            caption = QLabel(self.label(item.get("platform"), item.get("kind")))
            caption.setObjectName("caption")
            text.addWidget(caption)
            text.addWidget(FeedbackMessage(item["message"]))
            line.addLayout(text, 1)
            if item["version"]:
                version = QLabel()
                version.setTextFormat(Qt.PlainText)
                version.setText(item["version"])
                version.setStyleSheet("color:#35be74")
                line.addWidget(version, 0, Qt.AlignTop)
            layout.addLayout(line)
            divider = ui.panel("line")
            divider.setFixedHeight(1)
            layout.addWidget(divider)
        layout.addStretch()
        self.listing.setWidget(content)
        self.listing.verticalScrollBar().setValue(0)

    def message(self):
        import unicodedata

        return unicodedata.normalize("NFC", self.entry.text().strip())

    def proposal(self):
        return self.message(), self.platform.currentData(), ("feature", "bug")[self.kinds.checkedId()]

    def state(self, *_):
        message, platform, kind = self.proposal()
        self.entry.setPlaceholderText(tr("What happened? How can we reproduce it?" if kind == "bug"
                                         else "What would you like LumenTex to do?"))
        n = len(message)
        self.count.setText(f"{n}/300")
        self.count.setStyleSheet("color:#ed5162" if n > 300 else "")
        valid = platform is not None and 0 < n <= 300 and len(message.splitlines()) == 1
        self.send.setEnabled(not self.busy and valid)
        self.paging.setVisible(self.more or len(self.stack) > 1)
        self.older.setEnabled(not self.busy and self.more)
        self.newer.setEnabled(not self.busy and len(self.stack) > 1)
        self.notice.setVisible(bool(self.notice.text()))
        for control in (self.entry, self.tabs.parent(), self.kinds.parent(), self.platform, self.refresh):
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
                self.notice.setText(
                    (receipt + "  " + tr("Could not load requests. Refresh to retry.")).strip()
                )
                self.tabs.button(int(self.history)).setChecked(True)
                self.state()
                return
            self.history = history
            self.stack = stack
            self.tabs.button(int(history)).setChecked(True)
            self.more = page["more"]
            self.notice.setText(receipt)
            self.items = page["items"]
            self.last = self.items[-1]["id"] if self.items else 0
            self.render_items()
            self.state()

        worker.run(lambda: svc.feature_page(history, stack[-1]), finish, lambda _: finish(None))

    def confirm_submission(self):
        if self.busy or not self.send.isEnabled():
            return
        proposal = self.proposal()
        text, platform, kind = proposal
        alert = QMessageBox(self)
        alert.setWindowTitle(tr("Feature requests and bugs"))
        alert.setTextFormat(Qt.PlainText)
        alert.setText(tr("Submit publicly?"))
        alert.setInformativeText(
            tr("Everyone can read this message. You cannot edit or withdraw it.")
            + "\n\n" + self.label(platform, kind) + "\n" + text
        )
        submit = alert.addButton(tr("Submit"), QMessageBox.AcceptRole)
        cancel = alert.addButton(tr("Cancel"), QMessageBox.RejectRole)
        alert.setDefaultButton(cancel)
        alert.exec()
        if alert.clickedButton() != submit or self.busy or self.proposal() != proposal:
            return
        if not self.pending or self.pending[0] != proposal:
            self.pending = (proposal, uuid.uuid4().hex)
        nonce = self.pending[1]
        self.busy = True
        self.notice.setText("…")
        self.state()

        def done(number):
            self.pending = None
            self.entry.clear()
            self.busy = False
            self.load(False, receipt=tr("Submitted · #%@", number))

        def failed(status):
            self.busy = False
            self.notice.setText(
                tr(
                    {
                        "429": "Too many requests. Try later.",
                        "400": "Enter one line of up to 300 characters.",
                    }.get(status, "Submission unconfirmed. Retry with the same message.")
                )
            )
            self.state()

        worker.run(lambda: svc.submit_feature(text, nonce, platform, kind), done, failed)


class Window(QMainWindow):
    def __init__(self):
        super().__init__()
        self.setWindowTitle("LumenTex")
        self.setWindowIcon(QIcon(str(BASE / "icon.png")))
        self.setWindowFlag(Qt.FramelessWindowHint)
        screen = self.screen().availableGeometry()
        self.setMinimumSize(680, 460)
        self.resize(min(1420, max(760, screen.width() - 60)), min(900, max(540, screen.height() - 60)))
        self.move(screen.center() - self.rect().center())
        self.root = self.stage = self.pdfpath = self.stop = self.roles = None
        self.stats = None
        self.retry_delay = 0
        self.pulse_active = False
        self.linked = prefs.value("link", False, bool)
        self.guard = False
        self.tokens = uuid.uuid4().hex
        self.last_offer = None
        self.updating = False
        self.exporting = False
        self.saving_history = 0
        self.words = QStringListModel(self)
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
        ui.setup(self, svc.ENGINES, prefs, tr, family, PDF, readonly)
        self.menu_shortcut = QShortcut(QKeySequence("F10"), self)
        self.menu_shortcut.activated.connect(self.show_menu)
        for shortcut, direction in (("Ctrl+Tab", 1), ("Ctrl+Shift+Tab", -1)):
            action = QShortcut(QKeySequence(shortcut), self)
            action.activated.connect(partial(self.cycle_tab, direction))
        self.theme_auto = prefs.value("themeAuto", False, bool)
        app.styleHints().colorSchemeChanged.connect(self.follow_system)
        self.count_revision = 0
        self.count_timer = QTimer(self)
        self.count_timer.setSingleShot(True)
        self.count_timer.timeout.connect(self.update_word_count)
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
        self.follow_system()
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
        if prefs.contains("editorPx"):
            size = prefs.value("editorPx", 16, int)
        else:
            size = round(prefs.value("size", 12, int) * 96 / 72)
        return font(max(10, min(40, size)), 400, prefs.value("font", family))

    def paint_theme(self, *_):
        prefs.setValue("theme", self.theme.currentText())
        ui.apply(self, prefs)
        if self.board:
            self.board.recolor()

    def follow_system(self, *_):
        if self.theme_auto:
            self.theme.setCurrentText(
                "Nature Dark" if app.styleHints().colorScheme() == Qt.ColorScheme.Dark else "Nature Light"
            )

    def pick_theme(self, name=None):
        self.theme_auto = name is None
        prefs.setValue("themeAuto", self.theme_auto)
        if name:
            self.theme.setCurrentText(name)
        else:
            self.follow_system()

    def flip(self):
        self.pick_theme("Nature Light" if self.theme.currentText() in DARK else "Nature Dark")

    def show_studio(self):
        ui.studio(self, prefs)

    def show_menu(self, pos=None):
        self.menu.popup(pos or self.bar.brand.mapToGlobal(QPoint(0, self.bar.brand.height())))

    def cycle_tab(self, direction):
        tabs = self.viewer if self.viewer.isAncestorOf(app.focusWidget()) else self.editors
        if tabs.count():
            tabs.setCurrentIndex((tabs.currentIndex() + direction) % tabs.count())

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
        self.paint_theme()
        self.update_word_count()

    def translate(self):
        if hasattr(self, "menu"):
            for action in self.menu_actions:
                self.removeAction(action)
            self.menu.deleteLater()
            self.traymenu.deleteLater()
        self.menu = QMenu(self)
        self.menu_actions = []
        for title, items in [
            (
                "File",
                [
                    ("Open Project Folder or File...", "Ctrl+O", self.choose),
                    ("New File...", "Ctrl+N", self.new),
                    ("Save", "Ctrl+S", self.save),
                    ("Save As...", "Ctrl+Shift+S", self.save_as),
                    ("Save All", "Ctrl+Alt+S", self.save_all),
                    ("Export as ZIP…", "", self.export_zip),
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
                        self.toggle_log,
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
                    ("Zoom In (⌘+)", "Ctrl++", lambda: self.zoom(1.18)),
                    ("Zoom Out (⌘-)", "Ctrl+-", lambda: self.zoom(0.85)),
                    ("Fit Width", "Ctrl+0", lambda: self.zoom(0)),
                    ("Editorial Studio", "", self.show_studio),
                    ("Toggle Fold at Cursor", "Ctrl+Alt+[", self.fold),
                    ("Language", "", self.languages),
                ],
            ),
        ]:
            menu = self.menu.addMenu(tr(title))
            for key, shortcut, fn in items:
                act = menu.addAction(tr(key))
                act.triggered.connect(lambda _, fn=fn: fn())
                if shortcut:
                    act.setShortcut(QKeySequence(shortcut))
                    self.addAction(act)
                    self.menu_actions.append(act)
        self.bar.compiling(bool(self.stop))
        self.bar.translate()
        self.sidebar.translate()
        self.drawer.translate()
        self.editors.translate()
        self.viewer.translate()
        self.footer.refresh()
        self.globe.setToolTip(tr("Language"))
        self.format_btn.setToolTip(tr("One sentence per line in the selection or current file"))
        if not self.stop:
            self.status.setText(tr("Ready"))
        self.traymenu = QMenu(self)
        self.traymenu.addAction(tr("Open"), self.restore)
        self.traymenu.addAction(tr("Quit LumenTex"), self.quit)
        self.tray.setContextMenu(self.traymenu)
        self.feature_btn.setToolTip(tr("Feature requests and bugs"))
        self.feature_btn.setAccessibleName(self.feature_btn.toolTip())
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
        d = dialog(self, "LumenTex Settings", 680, 530)
        d.box.addWidget(sheets.title(self, tr("LumenTex Settings")))
        engine = combo([sheets.ENGINES[k] for k in svc.ENGINES])
        engine.setCurrentIndex(self.engine.currentIndex())
        engine.activated.connect(self.engine.setCurrentIndex)
        theme = combo(list(THEMES))
        theme.setCurrentText(self.theme.currentText())
        theme.activated.connect(lambda i: self.pick_theme(theme.itemText(i)))
        d.box.addWidget(
            row(QLabel(tr("Default Compiler Engine:")), engine, None, QLabel(tr("Editor Theme:")), theme)
        )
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
            current = self.font_choice()
            current.setPointSizeF(current.pixelSize() * 72 / 96)
            ok, f = QFontDialog.getFont(current, d)
            if ok:
                prefs.setValue("font", f.family())
                prefs.setValue("size", f.pointSize())
                prefs.setValue("editorPx", round(f.pointSizeF() * 96 / 72))
                self.paint_theme()

        font_btn = button(self.font_choice().family(), font)
        font_btn.clicked.connect(lambda *_: font_btn.setText(self.font_choice().family()))
        d.box.addWidget(row(QLabel(tr("Editor Font:")), font_btn, None))
        d.box.addWidget(sheets.title(self, tr("Detected TeX Toolchain:")))
        d.box.addWidget(sheets.tool_list(self, svc.ENGINES), 1)
        done = button(tr("Done"), d.accept)
        done.setObjectName("primary")
        done.setFixedSize(85, 28)
        d.box.addWidget(row(None, done))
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
        self.viewer.addTab(self.pdf, tr("Compiled PDF"))
        self.stage = self.pdfpath = None
        self.root = root
        self.ident = svc.project_id(root) + "/"
        prefs.setValue("recent", str(root))
        self.project.setText(root.name)
        self.project.setToolTip(str(root))
        self.footer.refresh()
        self.sidebar.expanded = {self.tree, self.outline}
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
        expanded = {p for p, node in getattr(self, "nodes", {}).items() if node.isExpanded()}
        self.main.clear()
        self.tree.clear()
        self.nodes = {self.root: self.tree.invisibleRootItem()}
        names = set(
            "\\section \\subsection \\paragraph \\begin \\end \\cite \\ref \\label \\includegraphics \\textbf \\emph \\frac \\sqrt \\equation \\input \\caption".split()
        )
        display_paths = list(paths)
        if self.aux_visible:
            display_paths.extend(svc.walk(self.root, auxiliary=True))
        display_paths.sort(
            key=lambda path: tuple(
                (i == len(path.parts) - 1, p.casefold()) for i, p in enumerate(path.parts)
            )
        )
        for p in display_paths:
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
                node = QTreeWidgetItem(self.nodes[part.parent], [part.name])
                node.setData(0, Qt.UserRole, part)
                node.setData(0, Qt.UserRole + 1, mark)
                node.setData(0, Qt.UserRole + 2, part != p)
                node.setToolTip(0, (mark + " · " if mark else "") + str(part))
                self.nodes[part] = node
                if part in expanded:
                    node.setExpanded(True)
        if self.roles["MAIN"]:
            self.main.setCurrentText(str(self.roles["MAIN"].relative_to(self.root)))
        self.words.setStringList(sorted(names))
        self.bar.arrange()
        self.switch_tab()
        self.layout_side()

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
        path = item.data(0, Qt.UserRole)
        if any(path.name.endswith(s) for s in svc.AUX):
            d = dialog(self, path.name)
            d.box.addWidget(readonly(path.read_text(encoding="utf8", errors="replace")))
            d.exec()
        else:
            self.open(path)

    def jump_role(self, key):
        if not self.roles or not self.roles[key]:
            return
        p = self.roles[key]
        if key == "FIG":
            self.split.setSizes([220, 500, 500])
            self.section(True)
            self.layout_side()
            if p in self.nodes:
                self.tree.expandItem(self.nodes[p])
                self.tree.scrollToItem(self.nodes[p])
        else:
            self.open(p)

    def toggle_side(self):
        self.sidebar.setVisible(self.sidebar.isHidden())
        self.layout_side()

    def toggle_aux(self):
        self.aux_visible = not self.aux_visible
        prefs.setValue("showAux", self.aux_visible)
        self.sidebar.recolor()
        self.refresh()

    def section(self, files, *, toggle=False):
        target = self.tree if files else self.outline
        if toggle and target in self.sidebar.expanded:
            self.sidebar.expanded.remove(target)
        else:
            self.sidebar.expanded.add(target)
        self.sidebar.arrange()
        if not target.isHidden():
            target.setFocus()

    def position_link(self):
        self.link.move(self.viewer.mapTo(self.centralWidget(), QPoint(-13, 7)))
        self.link.raise_()

    def layout_side(self, *_):
        self.sidebar.arrange()
        self.position_link()

    def showEvent(self, e):
        super().showEvent(e)
        if self.initial_split:
            self.initial_split = False
            side = min(238, max(192, round(self.width() * 0.17)))
            half = (self.width() - side - 2) // 2
            self.split.setSizes([side, half, half])
        self.layout_side()
        ui.place_grips(self)

    def resizeEvent(self, e):
        super().resizeEvent(e)
        if hasattr(self, "grips"):
            self.layout_side()
            ui.place_grips(self)

    def switch_tab(self, *_):
        editor = self.current()
        self.format_btn.setEnabled(bool(editor and editor.path.suffix.lower() in (".tex", ".ltx")))
        node = getattr(self, "nodes", {}).get(editor.path) if editor else None
        if node:
            self.tree.setCurrentItem(node)
        else:
            self.tree.clearSelection()
        self.cursor_info()
        self.schedule()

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
            path, _ = QFileDialog.getSaveFileName(self, tr("Create New File"), str(self.root / "new.tex"))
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

    def export_zip(self):
        root = self.root
        if not root:
            return report("No project open")
        if self.stop:
            return report("Finish compiling and resolve open dialogs first.")

        title = tr("Export as ZIP…")
        dirty = [e for e in self.all_editors() if e.document().isModified()]
        if dirty:
            message = tr("Save all changes before exporting?") + "\n" + tr(
                "Existing PDFs will be included without recompiling."
            )
            if QMessageBox.question(
                self, title, message, QMessageBox.Save | QMessageBox.Cancel, QMessageBox.Save
            ) != QMessageBox.Save:
                return
            try:
                if not all(e.save() for e in dirty):
                    return
            except OSError as error:
                return report(tr("ZIP export failed.") + "\n" + str(error))

        name, _ = QFileDialog.getSaveFileName(
            self, title, str(root.parent / (root.name + ".zip")), "ZIP (*.zip)"
        )
        if not name:
            return
        destination = Path(name)
        if destination.suffix.casefold() != ".zip":
            destination = Path(name + ".zip")
            # The native dialog only checks the name it returned.
            if destination.exists() and not confirm(self, tr("Replace “%@”?", str(destination))):
                return

        stop = Event()
        progress = QProgressDialog(tr("Exporting ZIP…"), tr("Cancel"), 0, 0, self)
        progress.setWindowTitle(title)
        progress.setWindowModality(Qt.WindowModal)
        progress.canceled.connect(stop.set)
        progress.show()

        def finish(path, error=None):
            self.exporting = False
            progress.reset()
            progress.deleteLater()
            if error is not None:
                report(tr("ZIP export failed.") + "\n" + tr(error))
            elif path:
                self.status.setText(tr("Saved %@", str(path)))

        work = partial(svc.export_zip, root, destination, self.roles.get("MAIN"), stop)
        self.exporting = True
        worker.run(work, finish, partial(finish, None))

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
        if not e:
            self.cursor.clear()
            self.footer.words.clear()
            return
        c = e.textCursor()
        kind = {
            ".bib": "BibTeX",
            ".md": "Markdown",
            ".py": "Python",
            ".txt": tr("Plain Text"),
            ".csv": "CSV",
        }.get(e.path.suffix.lower(), "LaTeX")
        self.cursor.setText(
            kind + "  •  " + tr("Ln %@, Col %@", c.blockNumber() + 1, c.positionInBlock() + 1)
        )

    def selection_count(self):
        self.count_timer.start(100)

    def update_word_count(self):
        e = self.current()
        if not e or not self.roles:
            return
        self.count_revision += 1
        revision = self.count_revision
        main = self.roles.get("MAIN")
        selected = e.textCursor().selectedText()
        buffers = {widget.path: widget.toPlainText() for widget in self.all_editors()}
        root, path = self.root, e.path

        def done(result):
            if revision != self.count_revision or self.current() is not e:
                return
            words, current, total = result
            parts = []
            if selected:
                parts.append(tr("Selection: %@ words", words))
            elif path != main and path.suffix.lower() in (".tex", ".ltx"):
                parts.append(tr("File: %@", current))
            if main:
                parts.append(tr("Paper: %@ words", total))
            elif not parts:
                parts.append(tr("File: %@", current))
            self.footer.words.setText("  •  ".join(parts))
            self.footer.words.setToolTip(self.footer.words.text())

        worker.run(lambda: ui.word_counts(root, main, buffers, path, selected), done)

    def outline_update(self):
        self.outline.rebuild(self.current())
        self.sidebar.arrange()
        self.cursor_info()
        self.selection_count()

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
        if self.current():
            self.editors.open_search(replace)

    def toggle_log(self, force=None):
        show = self.drawer.isHidden() if force is None else force
        self.drawer.setVisible(show)
        if show:
            self.drawer.refresh()
            self.middle.setSizes([max(150, self.middle.height() - 210), 210])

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
            offsets.append(offsets[-1] + (2 if ord(c) > 0xFFFF else 1))
        scope = (
            (bisect_left(offsets, left), bisect_left(offsets, right)) if left != right else (0, len(text))
        )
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
            cursor.setPosition(
                right + sum(len(v) - (b - a) for a, b, v in changes), QTextCursor.KeepAnchor
            )
        else:
            cursor.setPosition(left + sum(len(v) - (min(b, left) - a) for a, b, v in changes if a < left))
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
            ui.snippets(self)

    def changeEvent(self, event):
        if event.type() in (QEvent.ActivationChange, QEvent.WindowStateChange) and hasattr(self, "grips"):
            ui.place_grips(self)
            for b in self.bar.lights:
                b.update()
        if (
            event.type() == QEvent.ActivationChange
            and not self.isActiveWindow()
            and hasattr(self, "hover_timer")
        ):
            self.hide_equation()
        super().changeEvent(event)

    @staticmethod
    def ref_at(cursor):
        block = cursor.block()
        text = block.text()
        pos = len(text.encode("utf-16-le")[: 2 * cursor.positionInBlock()].decode("utf-16-le", "ignore"))
        match = references.locate(text, pos)
        if not match:
            return None
        key, start, end = match
        offset = block.position()
        return (
            key,
            offset + len(text[:start].encode("utf-16-le")) // 2,
            offset + len(text[:end].encode("utf-16-le")) // 2,
        )

    def move_preview(self, editor, point):
        if editor is not self.current():
            return
        if self.math_tip.isVisible() and self.math_tip.geometry().adjusted(-3, -4, 3, 4).contains(
            editor.viewport().mapTo(self, point)
        ):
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
            self.preview_range = (
                (cursor.selectionStart(), cursor.selectionEnd())
                if selection
                else tuple(len(active[:n].encode("utf-16-le")) // 2 for n in found[1:])
            )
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
        tip.setStyleSheet(
            f"background: {bg}; border: 1px solid #868996; border-radius: 8px; padding: 3px"
        )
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
                kind, item, location, sources = references.resolve(
                    key, root, main or e_path, e_path, buffers
                )
                if kind == "message":
                    return "text", tr(item, location), ""
                if kind == "source":
                    return "text", location + "\n" + item, ""
                if kind == "figure":
                    return (
                        ("figure_pdf" if item.suffix.lower() == ".pdf" else "image"),
                        item.read_bytes(),
                        location,
                    )
                try:
                    doc = equations.document(
                        (item, kind == "equation"), sources, dark, table=kind == "table"
                    )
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
                    pixmap = QPixmap.fromImage(
                        image.scaled(2 * max_w, 2 * max_h, Qt.KeepAspectRatio, Qt.SmoothTransformation)
                    )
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
        self.link.glyph = "link" if self.linked else "linkPlus"
        self.link.recolor(self.t, "#268aff" if self.linked else self.t.muted)
        self.link.setStyleSheet("border:1px solid #268aff" if self.linked else "")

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
            self.link.recolor(self.t, "#ffffff")
            self.link.setStyleSheet("background:#1676ed;color:white")
            self.blue.start(430)

    def update_back(self, *_):
        pdf = self.viewer.currentWidget()
        tip = tr("Return to previous reading position")
        self.back_btn.setToolTip(tip)
        self.back_btn.setAccessibleName(tip)
        self.back_btn.setEnabled(bool(pdf and pdf.history))
        self.viewer.update_controls()
        if pdf:
            pdf.inline_back.setToolTip(tip)
            pdf.inline_back.setAccessibleName(tip)

    def page(self, delta):
        pdf = self.viewer.currentWidget()
        pdf.go(pdf.page_index() + delta)

    def zoom(self, scale):
        self.viewer.currentWidget().zoom(scale)

    def find_pdf(self):
        if self.viewer.currentWidget().document:
            self.viewer.open_search()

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
            env=svc.tex_environment(),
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
        self.drawer.clear()
        self.bar.compiling(True)
        self.status.setText(tr("Compiling with %@...", engine))

        def finish(result):
            self.stop = None
            self.bar.compiling(False)
            if isinstance(result, str):
                self.status.setText(tr(result))
                self.log.appendPlainText(result)
                self.toggle_log(True)
                return
            stage, pdf = result
            self.status.setText("✓ " + tr("Ready"))
            self.drawer.refresh()
            if overrides:
                self.show_preview(pdf)
                return
            if self.stage and self.stage != stage:
                shutil.rmtree(self.stage, ignore_errors=True)
            self.stage, self.pdfpath = stage, pdf
            self.pdf.load(main.with_suffix(".pdf"))
            self.viewer.setCurrentIndex(0)
            self.viewer.setTabText(0, pdf.name)
            if main.with_suffix(".pdf") not in self.nodes:
                self.refresh()
            if prefs.value(self.ident + "history", False, bool):
                self.saving_history += 1

                def recorded(_, error=None):
                    self.saving_history -= 1
                    if error:
                        report(error)

                worker.run(lambda: svc.snapshot(root, "Build"), recorded, partial(recorded, None))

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
                tr("%@ online", self.stats["total"])
                if self.stats is not None
                else tr(pending if enabled else "Offline")
            )
        )
        self.online.setStyleSheet(
            "border:0;color:" + ("#39b674" if self.stats is not None else "#929399")
        )
        self.online.setToolTip(tr("Online by platform and version"))
        self.online.setAccessibleName(self.online.text().removeprefix("●  "))

    def show_board(self):
        if self.board is None:
            self.board = RequestBoard(self)
        self.board.show()
        self.board.raise_()
        self.board.activateWindow()
        self.board.load(self.board.history)

    def presence_menu(self):
        m = QMenu(self)
        groups = (self.stats or {}).get("platforms")
        if groups is not None:
            summary = f"Mac {groups['mac']} · Windows {groups['windows']}"
            if groups.get("unknown"):
                summary += f" · {tr('Unknown platform')} {groups['unknown']}"
            m.addAction(summary).setEnabled(False)
            m.addSeparator()
        m.addAction(tr("Online by version")).setEnabled(False)
        if self.stats is not None:
            versions = self.stats["versions"]
            for v in sorted(versions, key=lambda s: tuple(map(int, s.split("."))), reverse=True):
                m.addAction(f"v{v}     {versions[v]}").setEnabled(False)
        elif prefs.value("share", True, bool):
            m.addAction(tr("No connection" if self.retry_delay else "Connecting…")).setEnabled(False)
            if not self.pulse_active:
                m.addAction(tr("Retry now"), self.pulse)
        m.addSeparator()
        m.addAction(tr("Platform, version and random session · 90 s")).setEnabled(False)
        action = m.addAction(tr("Share online status"))
        action.setCheckable(True)
        action.setChecked(prefs.value("share", True, bool))
        return m, action

    def versions(self):
        m, action = self.presence_menu()
        selected = m.exec(self.online.mapToGlobal(self.online.rect().topLeft()))
        m.deleteLater()
        if selected == action:
            prefs.setValue("share", action.isChecked())
            self.tokens = uuid.uuid4().hex
            self.pulse_timer.stop()
            self.pulse_active = False
            self.retry_delay = 0
            self.stats = None
            self.refresh_count()
            self.pulse()

    def latest(self, manual=False):
        if self.updating:
            return
        self.updating = True

        def failed(_):
            self.updating = False
            if manual:
                report("Could not check for updates.")

        def offer(result):
            self.updating = False
            if result:
                v, asset = result
                if not manual and v == self.last_offer:
                    return
                self.last_offer = v
                alert = QMessageBox(self)
                alert.setWindowTitle("LumenTex")
                alert.setText(tr("LumenTex %@ is available", v.removeprefix("v")))
                alert.setInformativeText(tr("Current version %@", svc.VERSION))
                download = alert.addButton(tr("Download update"), QMessageBox.AcceptRole)
                notes = alert.addButton(tr("Release Notes"), QMessageBox.ActionRole)
                later = alert.addButton(tr("Later"), QMessageBox.RejectRole)
                alert.setDefaultButton(later)
                alert.setEscapeButton(later)
                self.updating = True
                alert.exec()
                self.updating = False
                choice = alert.clickedButton()
                if choice == notes or (choice == download and not asset.get("digest")):
                    webbrowser.open(svc.REPO + "/releases/tag/" + v)
                elif choice == download:
                    self.download_update(v[1:], asset)
            elif manual:
                QMessageBox.information(self, "LumenTex", tr("LumenTex %@ is up to date.", svc.VERSION))

        worker.run(svc.latest, offer, failed)

    def update_blocked(self):
        return (self.stop is not None or self.exporting or self.saving_history
                or app.activeModalWidget() is not None
                or (self.board is not None and (self.board.busy or self.board.message()))
                or any(e.document().isModified() for e in self.all_editors()))

    def download_update(self, version, asset):
        self.updating = True
        cancel = Event()
        progress = QProgressDialog(tr("Downloading and verifying…"), tr("Cancel"), 0, 0, self)
        progress.canceled.connect(cancel.set)
        progress.setWindowTitle("LumenTex")
        progress.setWindowModality(Qt.ApplicationModal)
        progress.setMinimumDuration(0)
        progress.show()

        def finish():
            canceled = progress.wasCanceled()
            progress.reset()
            progress.deleteLater()
            self.updating = False
            return not canceled

        def failed(error):
            if finish():
                report(tr("Automatic update unavailable.") + "\n" + str(error))

        def downloaded(path):
            if finish():
                self.offer_install(path, version, asset["digest"])

        worker.run(lambda: svc.download(asset, cancel), downloaded, failed)

    def offer_install(self, archive, version, digest):
        if self.update_blocked():
            return report("Save changes and finish active tasks before updating.")
        alert = QMessageBox(self)
        alert.setWindowTitle("LumenTex")
        alert.setText(tr("Install LumenTex %@?", version))
        alert.setInformativeText(tr("Verified GitHub download. The app will restart.")
                                 + "\n\n" + tr("Portable update notice"))
        install = alert.addButton(tr("Install and restart"), QMessageBox.AcceptRole)
        later = alert.addButton(tr("Later"), QMessageBox.RejectRole)
        alert.setDefaultButton(later)
        alert.setEscapeButton(later)
        self.updating = True
        alert.exec()
        self.updating = False
        if alert.clickedButton() != install:
            return
        if self.update_blocked():
            return report("Save changes and finish active tasks before updating.")
        self.updating = True
        progress = QProgressDialog(tr("Preparing update…"), "", 0, 0, self)
        progress.setCancelButton(None)
        progress.setWindowTitle("LumenTex")
        progress.setWindowModality(Qt.ApplicationModal)
        progress.show()
        root = BASE.parent
        locale = language

        def prepare():
            job = updater.prepare(archive, version, digest, root)
            return updater.start_helper(root, job, svc.VERSION, locale)

        def finish(process, error=None):
            canceled = progress.wasCanceled()
            progress.reset()
            progress.deleteLater()
            self.updating = False
            if error is not None:
                return report(tr("Automatic update unavailable.") + "\n" + str(error))
            try:
                with process.stdin as pipe:
                    if canceled:
                        return
                    if self.update_blocked():
                        return report("Save changes and finish active tasks before updating.")
                    prefs.sync()
                    if prefs.status() != QSettings.NoError or process.poll() is not None:
                        return report("Automatic update unavailable.")
                    pipe.write(b"install\n")
                    pipe.flush()
            except OSError as exc:
                return report(tr("Automatic update unavailable.") + "\n" + str(exc))
            self.tray.hide()
            app.exit(0)

        worker.run(prepare, finish, partial(finish, None))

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

        def accept():
            prefs.setValue(self.ident + "base", svc.snapshot(self.root, "Review").name)
            d.accept()

        sheets.review(d, text, accept)
        d.exec()

    def history(self):
        if not self.baseline():
            return
        versions = self.versions_saved()
        d = dialog(self, "History", 850, 600)
        picker = sheets.listing(d)
        for path in versions:
            with zipfile.ZipFile(path) as z:
                picker.addItem(z.comment.decode("utf8", "replace") + "\n" + path.stem[:15])
        files = QComboBox()
        contents = readonly()

        def show(*_):
            if files.currentText():
                with zipfile.ZipFile(versions[picker.currentRow()]) as z:
                    contents.setPlainText(z.read(files.currentText()).decode("utf-8-sig", "replace"))

        def refresh(*_):
            files.clear()
            with zipfile.ZipFile(versions[picker.currentRow()]) as z:
                files.addItems([n for n in z.namelist() if Path(n).suffix.lower() in svc.SOURCES])
            show()

        def restore():
            name = files.currentText()
            path = (self.root / name).resolve()
            if not name or not path.is_relative_to(self.root):
                return
            if confirm(
                d, tr("Restore %@ files from “%@”?", 1, picker.currentItem().text()) + "\n" + name
            ):
                svc.snapshot(self.root, "Before restore")
                path.parent.mkdir(exist_ok=True, parents=True)
                with zipfile.ZipFile(versions[picker.currentRow()]) as z:
                    svc.atomic(path, z.read(name))
                self.external()
                self.refresh()
                d.accept()

        picker.currentRowChanged.connect(refresh)
        files.currentIndexChanged.connect(show)
        right = sheets.columns(d, picker)
        right.addWidget(sheets.title(self, tr("History")))
        right.addWidget(files)
        right.addWidget(contents, 1)
        right.addWidget(row(None, button(tr("Restore file…"), restore)))
        picker.setCurrentRow(0)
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

        with tempfile.TemporaryDirectory(prefix="LumenTex-compare-", dir=svc.data_dir("temp")) as tmp:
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
            d.box.addWidget(row(*picks))
            d.box.addWidget(row(count, None, button(tr("Next change"), jump)))
            d.box.addWidget(split, 1)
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
        keys = sheets.listing(d)
        details = readonly()
        name = sheets.title(self, "")
        info = ui.Elide()
        details.setStyleSheet(f"background:{self.t.bg};border:0;padding:0")
        meta = []
        for key, path, entry in refs:

            def field(key):
                m = re.search(r"(?i)\b" + key + r'\s*=\s*[{"](.+?)[}"]', entry)
                return m[1] if m else ""

            meta.append(
                (field("title") or key, "  ·  ".join(filter(None, [field("author"), field("year")])))
            )

        def filter_rows(*_):
            keys.clear()
            for idx, (k, p, t) in enumerate(refs):
                if query.text().casefold() in t.casefold():
                    keys.addItem(k + "\n" + meta[idx][0][:35])
                    item = keys.item(keys.count() - 1)
                    item.setData(Qt.UserRole, idx)
                    item.setToolTip(meta[idx][0])
            if keys.count():
                keys.setCurrentRow(0)
            else:
                name.setText(tr("No matching references"))
                info.clear()
                details.clear()

        def selected():
            return refs[keys.currentItem().data(Qt.UserRole)][0]

        def show(item, *_):
            if not item:
                return
            idx = item.data(Qt.UserRole)
            key, file, entry = refs[idx]
            name.setText(meta[idx][0])
            name.setToolTip(meta[idx][0])
            info.setText(meta[idx][1])
            uses = [
                f"{p.name}  ·  L{i}\n{line}"
                for p, s in sources.items()
                if p.suffix == ".tex"
                for i, line in enumerate(s.splitlines(), 1)
                if key in line and "cite" in line
            ]
            details.setPlainText(
                tr("Definitions")
                + "\n\n"
                + file.name
                + "\n"
                + entry.strip()
                + "\n\n"
                + tr("References")
                + f" ({len(uses)})\n\n"
                + "\n\n".join(uses)
            )

        def copy():
            if keys.currentItem():
                app.clipboard().setText("\\cite{" + selected() + "}")

        def rename():
            if not keys.currentItem():
                return
            key = selected()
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

        keys.currentItemChanged.connect(show)
        query.textChanged.connect(filter_rows)
        filter_rows()
        d.box.addWidget(row(query, button(tr("Import DOI…"), lookup)))
        right = sheets.columns(d, keys)
        right.addWidget(name)
        right.addWidget(info)
        right.addWidget(row(button(tr("Copy citation"), copy), button(tr("Rename key…"), rename), None))
        right.addWidget(details, 1)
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
        sheets.inspector(d, [("Checks", results), ("Numbers", numbers), ("PDF", pages)])
        d.exec()

    def apply(self, path, original, new):
        e = self.open(path)
        if not e or e.toPlainText() != original:
            return report("The file has changed on disk.")
        if original == new:
            return True
        # Preserve attributes outside the revision. Qt positions are UTF-16 offsets.
        prefix = os.path.commonprefix((original, new))
        tail = os.path.commonprefix((original[len(prefix) :][::-1], new[len(prefix) :][::-1]))
        end = len(original) - len(tail)
        c = e.textCursor()
        c.setPosition(len(prefix.encode("utf-16-le")) // 2)
        c.setPosition(len(original[:end].encode("utf-16-le")) // 2, QTextCursor.KeepAnchor)
        c.insertText(new[len(prefix) : len(new) - len(tail)])
        e.highlighter.rehighlight()
        return True

    def ask(self):
        e = self.current()
        if not e:
            return report("Open a TeX source first.")
        d = dialog(self, "Ask Codex…", 548, 685)
        d.setWindowTitle("Codex  ·  " + self.root.name)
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
        detail = sheets.proposal(self)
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
            levels = {
                "low": "Low",
                "medium": "Medium",
                "high": "High",
                "xhigh": "Extra high",
                "max": "Max",
                "ultra": "Ultra",
                "persistent": "Persistent",
                "minimal": "Minimal",
            }
            for level in svc.effort_options(models):
                effort.addItem(tr(levels.get(level, level)), level)

        worker.run(
            lambda: svc.codex("", False, None, stopped, lambda _: None, active, levels_only=True),
            show_levels,
            lambda _: None,
        )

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
            for item in (changes, detail, actions):
                item.setVisible(bool(proposals))
            for path, before, after in proposals:
                changes.addItem(path.name + "  ·  " + before[:58])
            if proposals:
                changes.setCurrentRow(0)
            else:
                detail.clear()

        def show(i):
            if 0 <= i < len(proposals):
                _, a, b = proposals[i]
                sheets.paint_diff(detail.before, detail.after, a, b)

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
            prompt = "Answer the request without tools. Suggest only literal unique replacements within the supplied sources. " "Preserve LaTeX. Return no edits for questions.\n" + instruction.toPlainText() + "\n" + json.dumps(
                {n: selected[p] for n, p in names.items()}, ensure_ascii=False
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
            worker.run(
                lambda: svc.codex(
                    tid, branch, prompt, stopped, emit, active, session=session, effort=selected_effort
                ),
                done,
                error,
            )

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
        conv.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
        mode.setSizeAdjustPolicy(QComboBox.AdjustToContents)
        reload = ui.Tool("refresh", sessions)
        reload.setToolTip(tr("Search"))
        reload.recolor(self.t)
        d.box.addWidget(row(mode, conv, reload))
        path = ui.Elide(e.path.name)
        path.setToolTip(str(e.path))
        path.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Preferred)
        preview_source = button(
            tr("Source for this request"), lambda: reply.setPlainText("\n".join(capture().values()))
        )
        d.box.addWidget(row(scope, path, preview_source))
        reply.setStyleSheet(f"font:14px '{self.ui_face}';background:{self.t.bar};padding:6px;border:0")
        instruction.setStyleSheet(f"font:14px '{self.ui_face}';background:{self.t.control};padding:9px")
        d.box.addWidget(reply, 2)
        changes.setMaximumHeight(64)
        d.box.addWidget(changes)
        d.box.addWidget(detail, 2)
        actions = row(
            button(tr("Preview PDF"), preview),
            None,
            button(tr("Reject"), lambda: accept(False)),
            button(tr("Accept"), lambda: accept(True)),
            button(tr("Accept all"), lambda: accept(True, True)),
        )
        d.box.addWidget(actions)
        render()
        d.box.addWidget(row(QLabel(tr("Reasoning")), effort, None, branch_now))
        d.box.addWidget(instruction)
        instruction.setFocus()
        hint = ui.Elide(tr("Only accepted edits enter your editor."))
        hint.setStyleSheet(f"font-size:11px;color:{self.t.muted}")
        hint.setSizePolicy(QSizePolicy.Expanding, QSizePolicy.Preferred)
        go.setFixedHeight(28)
        go.setMinimumWidth(78)
        go.setObjectName("primary")
        d.box.addWidget(row(hint, button(tr("Stop"), d.reject), go))
        d.exec()
        cancel()


if __name__ == "__main__":
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)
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
    if os.name == "nt":
        sys.exit(instance.run(app, window, worker))
    sys.exit(app.exec())
