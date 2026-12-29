"""Manuscript and settings windows for the portable Qt application."""
import re
from pathlib import Path
from functools import partial
from difflib import SequenceMatcher
from PySide6.QtCore import Qt, QTimer
from PySide6.QtGui import QColor, QTextCursor, QTextCharFormat
from PySide6.QtWidgets import (
    QWidget,
    QDialog,
    QLabel,
    QHBoxLayout,
    QVBoxLayout,
    QSplitter,
    QListWidget,
    QPlainTextEdit,
    QInputDialog,
    QCheckBox,
    QLineEdit,
)
from workspace import box, panel, plain, Tool, Elide, window_buttons, install_grips, place_grips
from editorial import symbol, tint, ENGINES

PAGES = ("Review", "History", "PDF comparison", "References", "Inspector")


def title(w, value):
    label = Elide(value)
    face = w.serif if value.isascii() else w.ui_face
    label.setStyleSheet(f"font:bold 18px '{face}';color:{w.t.text}")
    label.setMinimumHeight(26)
    label.setToolTip(value)
    return label


class Caption(QWidget):
    def __init__(self, sheet, w):
        super().__init__()
        self.setFixedHeight(33)
        self.setObjectName("bar")
        self.setAttribute(Qt.WA_StyledBackground)
        self.sheet = sheet
        row = box(self, space=3, margins=(6, 0, 0, 0))
        self.label = Elide(sheet.windowTitle())
        self.label.setStyleSheet(f"color:{w.t.secondary};font-weight:600;font-size:13px")
        row.addWidget(self.label, 1)
        group, self.buttons = window_buttons(w, sheet.showMinimized, self.maximize, sheet.reject)
        for b in self.buttons:
            b.setToolTip(w.tr_ui(b.key))
            b.setAccessibleName(b.toolTip())
        row.addWidget(group)
        sheet.windowTitleChanged.connect(self.label.setText)

    def maximize(self):
        self.sheet.showNormal() if self.sheet.isMaximized() else self.sheet.showMaximized()

    def mousePressEvent(self, e):
        if e.button() == Qt.LeftButton:
            self.sheet.windowHandle().startSystemMove()

    def mouseDoubleClickEvent(self, e):
        if e.button() == Qt.LeftButton:
            self.maximize()


class Sheet(QDialog):
    def __init__(self, w, name, width, height):
        super().__init__(w, Qt.Dialog | Qt.FramelessWindowHint)
        tr = w.tr_ui
        self.w, self.page = w, name
        self.setObjectName("sheet")
        manuscript = name in PAGES
        if manuscript:
            self.setWindowTitle(tr("Manuscript") + " — " + w.root.name)
            width, height = max(940, width), max(555, height)
        else:
            self.setWindowTitle(tr(name))
        screen = w.screen().availableGeometry()
        self.resize(min(width, screen.width() - 28), min(height, screen.height() - 28))
        self.setMinimumSize(
            min(width, 780 if manuscript else 430), min(450 if manuscript else 280, height)
        )
        self.setStyleSheet(
            f"QDialog#sheet {{background:{w.t.bg if manuscript else w.t.bar};border:1px solid {w.t.edge}}}"
        )
        outer = box(self, True, margins=(1, 1, 1, 1))
        self.caption = Caption(self, w)
        outer.addWidget(self.caption)
        if manuscript:
            outer.addWidget(self.navigation())
        content = QWidget()
        self.box = box(content, True, 10, (14, 11, 14, 13))
        outer.addWidget(content, 1)
        if manuscript:
            status = panel("footer")
            status.setFixedHeight(32)
            row = box(status, space=8, margins=(14, 0, 14, 0))
            icon = QLabel()
            icon.setPixmap(symbol("doc", w.t.muted).pixmap(15, 15))
            row.addWidget(icon)
            main = w.roles.get("MAIN")
            label = Elide(
                "   ·   ".join(
                    [
                        w.root.name,
                        tr("History") + "  " + str(len(w.versions_saved())),
                        main.name if main else "",
                    ]
                )
            )
            label.setStyleSheet(f"font-size:12px;color:{w.t.muted}")
            row.addWidget(label, 1)
            outer.addWidget(status)
        install_grips(self)

    def showEvent(self, event):
        super().showEvent(event)
        place_grips(self)

    def resizeEvent(self, event):
        super().resizeEvent(event)
        if hasattr(self, "grips"):
            place_grips(self)

    def navigation(self):
        w, t, tr = self.w, self.w.t, self.w.tr_ui
        header = panel("editorHead")
        header.setFixedHeight(52)
        row = box(header, space=10, margins=(18, 0, 14, 0))
        actions = (w.review, w.history, w.compare, w.references, w.inspect)

        def jump(fn):
            self.reject()
            QTimer.singleShot(0, fn)

        buttons = panel("segments")
        buttons.setFixedHeight(25)
        buttons.setStyleSheet(f"QWidget#segments {{background:{t.control};border-radius:6px}}")
        strip = box(buttons, space=1)
        for name, fn in zip(PAGES, actions):
            b = plain(tr(name), partial(jump, fn))
            b.setObjectName("plain")
            b.setCheckable(True)
            b.setChecked(name == self.page)
            b.setFixedHeight(25)
            b.setStyleSheet("font-size:12px;padding:0 7px;border-radius:6px")
            strip.addWidget(b, 1)
        buttons.setMaximumWidth(630)
        row.addWidget(buttons, 5)
        row.addStretch(1)
        mark = plain(tr("Milestone…"), self.milestone)
        mark.setEnabled(bool(w.versions_saved()))
        row.addWidget(mark)
        refresh = Tool("refresh", partial(jump, actions[PAGES.index(self.page)]))
        refresh.setToolTip(tr("Refresh from disk"))
        refresh.recolor(t)
        row.addWidget(refresh)
        return header

    def milestone(self):
        w, tr = self.w, self.w.tr_ui
        value, ok = QInputDialog.getText(self, tr("Milestone…"), tr("Name this milestone"))
        if ok and value:
            import services

            services.snapshot(w.root, value)
            self.accept()
            QTimer.singleShot(0, w.history)


def listing(d):
    view = QListWidget()
    view.setMinimumWidth(180)
    view.setMaximumWidth(310)
    t = d.w.t
    view.setStyleSheet(
        f"""
        QListWidget {{background:{t.side};border:0;padding:8px;outline:0;font-weight:600;font-size:13px}}
        QListWidget::item {{padding:8px;border-radius:7px}}
        QListWidget::item:selected {{background:{t.selected};color:{t.fg}}}
    """
    )
    view.setHorizontalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
    return view


def columns(d, left):
    split = QSplitter()
    split.setChildrenCollapsible(False)
    split.setHandleWidth(1)
    split.addWidget(left)
    content = QWidget()
    right = box(content, True, 10, (16, 10, 8, 6))
    split.addWidget(content)
    split.setSizes([265, 610])
    d.box.addWidget(split, 1)
    return right


def plain_text(value):
    label = Elide(value)
    label.setToolTip(value)
    return label


def review_blocks(text):
    """Group the unified diff produced by the Windows history service."""
    blocks = []
    for chunk in re.split(r"(?m)^--- ", text)[1:]:
        filename = chunk.splitlines()[0].strip()
        for hunk in re.split(r"(?m)^@@ ", chunk)[1:]:
            lines = hunk.splitlines()
            start = re.match(r"-(\d+)(?:,\d+)? \+(\d+)", lines[0])
            if not start:
                continue
            old, new = map(int, start.groups())
            a, b = [], []
            for line in [*lines[1:], " "]:
                if line.startswith("-"):
                    a.append(line[1:])
                elif line.startswith("+"):
                    b.append(line[1:])
                else:
                    if a or b:
                        blocks.append((filename, old, new, "\n".join(a), "\n".join(b)))
                        old += len(a)
                        new += len(b)
                        a, b = [], []
                    old += 1
                    new += 1
    return blocks


def paint_diff(left, right, old, new):
    tokens = [re.findall(r"\s+|\w+|[^\s\w]", v) for v in (old, new)]
    a, b = tokens
    changes = [[], []]
    if len(a) + len(b) < 5000:
        for op, i, j, k, l in SequenceMatcher(None, a, b).get_opcodes():
            if op != "equal":
                changes[0].append((i, j))
                changes[1].append((k, l))
    else:
        changes = [[(0, len(a))], [(0, len(b))]]
    for n, (view, color) in enumerate(((left, "#ee4648"), (right, "#42bb68"))):
        view.clear()
        fmt = QTextCharFormat()
        fmt.setBackground(tint(color, 65))
        c = view.textCursor()
        start = 0
        for i, j in changes[n]:
            c.insertText("".join(tokens[n][start:i]), QTextCharFormat())
            c.insertText("".join(tokens[n][i:j]), fmt)
            start = j
        c.insertText("".join(tokens[n][start:]), QTextCharFormat())
        view.moveCursor(QTextCursor.Start)


def review(d, text, accept):
    w, tr = d.w, d.w.tr_ui
    blocks = review_blocks(text)
    header = QHBoxLayout()
    header.addWidget(title(w, tr("Changes since review")), 1)
    numeric = QCheckBox(tr("Numbers only"))
    header.addWidget(numeric)
    header.addWidget(plain(tr("Accept all"), accept))
    d.box.addLayout(header)
    if text and not blocks:
        raw = QPlainTextEdit(text)
        raw.setReadOnly(True)
        d.box.addWidget(raw)
        return
    choices = listing(d)
    right = columns(d, choices)
    name = title(w, "")
    right.addWidget(name)
    columns_row = QHBoxLayout()
    labels, panes = [], []
    for _ in range(2):
        column = QVBoxLayout()
        label = QLabel()
        label.setStyleSheet("font-weight:bold")
        labels.append(label)
        column.addWidget(label)
        view = QPlainTextEdit()
        view.setReadOnly(True)
        view.setStyleSheet(f"background:{w.t.control};padding:12px;border-radius:9px;border:0")
        panes.append(view)
        view.setMaximumHeight(205)
        column.addWidget(view)
        column.addStretch(1)
        columns_row.addLayout(column, 1)
    right.addLayout(columns_row, 1)

    def locate():
        index = choices.currentRow()
        if index < 0:
            return
        filename, _, line, _, _ = blocks[index]
        path = (w.root / filename).resolve()
        if path in w.paths and w.open(path):
            w.goto(line)
            d.accept()

    jump = plain(tr("Locate"), locate)
    right.addWidget(jump, 0, Qt.AlignLeft)

    def change(index):
        jump.setEnabled(index >= 0)
        for item in labels + panes:
            item.setVisible(index >= 0)
        if index < 0:
            name.setText(
                tr("No changed numbers" if numeric.isChecked() else "All saved changes reviewed")
            )
            return
        path, a, b, before, after = blocks[index]
        name.setText(path)
        name.setToolTip(path)
        labels[0].setText(tr("Reviewed") + f"  ·  {a}")
        labels[1].setText(tr("Saved changes") + f"  ·  {b}")
        paint_diff(*panes, before, after)

    def refresh():
        for i, (_, _, _, before, after) in enumerate(blocks):
            choices.item(i).setHidden(numeric.isChecked() and not re.search(r"\d", before + after))
        index = next((i for i in range(len(blocks)) if not choices.item(i).isHidden()), -1)
        choices.setCurrentRow(index)
        change(index)

    for path, _, line, before, after in blocks:
        choices.addItem(Path(path).name + f"\nL{line}  ·  " + (after or before).split("\n")[0][:32])
        choices.item(choices.count() - 1).setToolTip(path)
    numeric.toggled.connect(refresh)
    choices.currentRowChanged.connect(change)
    refresh()


def inspector(d, groups):
    tr, w = d.w.tr_ui, d.w
    header = QHBoxLayout()
    q = QLineEdit()
    q.setPlaceholderText(tr("Search"))
    header.addWidget(q, 1)
    d.box.addLayout(header)
    choices = listing(d)
    right = columns(d, choices)
    name = title(w, "")
    right.addWidget(name)
    detail = QPlainTextEdit()
    detail.setReadOnly(True)
    right.addWidget(detail, 1)

    def display(item, *_):
        if item:
            message = item.data(Qt.UserRole)
            name.setText(message.split("  ")[0][:65])
            name.setToolTip(message)
            detail.setPlainText(message)
        else:
            name.setText(tr("No matches"))
            detail.clear()

    choices.currentItemChanged.connect(display)
    controls = []

    def select(i):
        for n, b in enumerate(controls):
            b.setChecked(i == n)
        choices.clear()
        for value in groups[i][1]:
            if q.text().casefold() in value.casefold():
                choices.addItem(value.strip()[:78])
                choices.item(choices.count() - 1).setData(Qt.UserRole, value)
        choices.setCurrentRow(0)
        display(choices.currentItem())

    for i, (label, values) in enumerate(groups):
        b = plain(f"   {tr(label)}  ({len(values)})   ", partial(select, i))
        b.setObjectName("plain")
        b.setCheckable(True)
        b.setFixedHeight(26)
        controls.append(b)
        header.addWidget(b)
    q.textChanged.connect(
        lambda *_: select(next((i for i, b in enumerate(controls) if b.isChecked()), 0))
    )
    select(0)


def proposal(w):
    widget = QWidget()
    layout = box(widget, True, 5)
    widget.before = QPlainTextEdit()
    widget.after = QPlainTextEdit()
    for view, color in ((widget.before, "rgba(213,67,60,28)"), (widget.after, "rgba(61,177,85,28)")):
        view.setReadOnly(True)
        view.setStyleSheet(f"background:{color};border:0;padding:8px;border-radius:8px")
        layout.addWidget(view)
    widget.clear = lambda: (widget.before.clear(), widget.after.clear())
    return widget


def tool_list(w, engines):
    import shutil
    from PySide6.QtWidgets import QTreeWidget, QTreeWidgetItem, QHeaderView

    tr = w.tr_ui
    tools = QTreeWidget()
    tools.setRootIsDecorated(False)
    tools.setHeaderLabels([tr("Tool"), tr("Status"), tr("Resolved Path")])
    tools.setStyleSheet(
        f"""
        QHeaderView::section {{background:{w.t.control};color:{w.t.secondary};padding:4px;border:0;font-weight:600}}
        QTreeWidget::item {{height:25px}}
    """
    )
    for engine in [*engines, "bibtex", "biber", "synctex"]:
        path = shutil.which(engine + ".exe")
        item = QTreeWidgetItem(
            tools, [ENGINES.get(engine, engine), tr("● Found") if path else tr("○ Missing"), path or "—"]
        )
        item.setToolTip(2, path or "")
        item.setForeground(1, QColor(w.t.green if path else w.t.muted))
    tools.header().setSectionResizeMode(0, QHeaderView.ResizeToContents)
    tools.header().setSectionResizeMode(1, QHeaderView.ResizeToContents)
    return tools
