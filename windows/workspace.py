"""Windows-only workspace widgets. All actions are routed to the existing Window."""
from pathlib import Path
from functools import partial
import math
import re
from PySide6.QtCore import Qt, QPoint, QRect, QRectF, QSize, Signal
from PySide6.QtGui import QColor, QFont, QPainter, QFontMetrics, QPen
from PySide6.QtWidgets import (
    QWidget,
    QPushButton,
    QVBoxLayout,
    QHBoxLayout,
    QGridLayout,
    QSizePolicy,
    QTabBar,
    QStackedWidget,
    QStyle,
    QStyledItemDelegate,
    QTreeWidget,
    QTreeWidgetItem,
    QListWidget,
    QSplitter,
    QLabel,
    QFrame,
    QComboBox,
    QDoubleSpinBox,
    QLineEdit,
    QScrollArea,
    QAbstractItemView,
)
from editorial import (
    Tool,
    Elide,
    Capsule,
    font,
    symbol,
    glyph,
    tint,
    colors,
    icon_type,
    DARK,
    LIGHT,
    stylesheet,
)


def box(widget, vertical=False, space=0, margins=(0, 0, 0, 0)):
    layout = (QVBoxLayout if vertical else QHBoxLayout)(widget)
    layout.setContentsMargins(*margins)
    layout.setSpacing(space)
    return layout


def panel(name):
    frame = QWidget()
    frame.setObjectName(name)
    frame.setAttribute(Qt.WA_StyledBackground)
    return frame


def plain(text, callback):
    b = QPushButton(text)
    b.setAutoDefault(False)
    b.setCursor(Qt.PointingHandCursor)
    b.clicked.connect(lambda _=False: callback())
    return b


class CaptionButton(QPushButton):
    # Windows caption glyphs, shared by Segoe Fluent Icons and Segoe MDL2 Assets.
    icons = {"Minimize": "\ue921", "Maximize": "\ue922", "Restore": "\ue923", "Close": "\ue8bb"}

    def __init__(self, owner, key, callback):
        super().__init__()
        self.owner, self.key = owner, key
        self.icon_font = QFont()
        self.icon_font.setFamilies(["Segoe Fluent Icons", "Segoe MDL2 Assets"])
        self.icon_font.setPixelSize(10)
        self.setFixedWidth(46)
        self.setSizePolicy(QSizePolicy.Fixed, QSizePolicy.Expanding)
        self.setAttribute(Qt.WA_Hover)
        self.setAutoDefault(False)
        self.clicked.connect(lambda _: callback())
        self.setFocusPolicy(Qt.NoFocus)

    def paintEvent(self, event):
        t = self.owner.t
        p = QPainter(self)
        color = t.fg if self.window().isActiveWindow() else t.secondary
        if self.underMouse() or self.isDown():
            if self.key == "Close":
                background, color = ("#b32b20" if self.isDown() else "#e81123"), "#ffffff"
            else:
                background, color = (t.selected if self.isDown() else t.hover), t.fg
            p.fillRect(self.rect(), QColor(background))
        icon = "Restore" if self.key == "Maximize" and self.window().isMaximized() else self.key
        p.setPen(QColor(color))
        p.setFont(self.icon_font)
        p.drawText(self.rect(), Qt.AlignCenter, self.icons[icon])


def window_buttons(owner, minimize, maximize, close):
    group = QWidget()
    row = box(group)
    buttons = []
    for key, action in (("Minimize", minimize), ("Maximize", maximize), ("Close", close)):
        button = CaptionButton(owner, key, action)
        row.addWidget(button)
        buttons.append(button)
    return group, buttons


class Brand(QPushButton):
    def __init__(self, owner):
        super().__init__()
        self.owner = owner
        self.setFixedSize(116, 32)
        self.setCursor(Qt.PointingHandCursor)
        self.clicked.connect(owner.show_menu)

    def paintEvent(self, e):
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        if self.underMouse() or self.hasFocus():
            p.setPen(Qt.NoPen)
            p.setBrush(QColor(self.owner.t.hover))
            p.drawRoundedRect(self.rect(), 7, 7)
        glyph(p, "down", self.owner.t.muted, self.width() - 13, 11, 10)
        f = font(19, 700, self.owner.serif)
        f.setLetterSpacing(type(f).SpacingType.AbsoluteSpacing, -0.4)
        p.setFont(f)
        p.setPen(QColor(self.owner.t.fg))
        p.drawText(self.rect().adjusted(8, -1, 0, 0), Qt.AlignVCenter, "LumenTex")
        p.setPen(Qt.NoPen)
        p.setBrush(QColor("#d12d3b"))
        p.drawEllipse(QRectF(10 + p.fontMetrics().horizontalAdvance("LumenTex"), 19, 4, 4))


class TitleBar(QWidget):
    def __init__(self, w, engines, prefs):
        super().__init__()
        self.setObjectName("bar")
        self.setAttribute(Qt.WA_StyledBackground)
        self.setFixedHeight(52)
        self.w = w
        self.row = box(self, space=7, margins=(14, 0, 0, 0))
        # Balance both ends so the compile controls stay centered when space permits.
        left = QHBoxLayout()
        self.row.addLayout(left, 1)
        self.brand = Brand(w)
        self.side = Tool("sidebar", w.toggle_side)
        self.folder = Tool("folder", w.choose)
        for item in (self.brand, self.side, self.folder):
            left.addWidget(item)
        left.addStretch(1)
        w.main = Capsule(w, "doc")
        w.main.activated.connect(w.set_main)
        w.engine = Capsule(w, "chip")
        w.engine.addItems(engines)
        w.engine.setCurrentText(prefs.value("engine", "pdflatex"))
        w.engine.currentTextChanged.connect(lambda value: prefs.setValue("engine", value))
        w.build_btn = plain("", w.build)
        w.build_btn.setFixedSize(102, 29)
        w.build_btn.setObjectName("compile")
        w.build_btn.setIconSize(QSize(14, 14))
        for item in (w.main, w.engine, w.build_btn):
            self.row.addWidget(item)
        right = QHBoxLayout()
        self.row.addLayout(right, 1)
        right.addStretch(1)
        w.format_btn = Tool("format", w.format_source, 88)
        w.format_btn.setEnabled(False)
        self.sum = Tool("sum", w.snippets, size=17)
        self.flip = Tool("half", w.flip)
        w.theme = Capsule(w, "theme")
        w.theme.addItems([*DARK, *LIGHT])
        w.theme.setCurrentText(prefs.value("theme", "Nature Dark"))
        w.theme.currentTextChanged.connect(w.paint_theme)
        group, self.lights = window_buttons(w, w.showMinimized, self.maximize, w.close)
        for item in (w.format_btn, self.sum, self.flip, w.theme, group):
            right.addWidget(item)
        for item in (w.main, w.engine, w.theme):
            item.readjust()
        for item in (w.main, w.engine):
            item.currentIndexChanged.connect(self.arrange)
        self.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Fixed)

    def maximize(self):
        self.w.showNormal() if self.w.isMaximized() else self.w.showMaximized()

    def mousePressEvent(self, e):
        if e.button() == Qt.LeftButton:
            self.w.windowHandle().startSystemMove()
        elif e.button() == Qt.RightButton:
            self.w.show_menu(e.globalPosition().toPoint())

    def mouseDoubleClickEvent(self, e):
        if e.button() == Qt.LeftButton:
            self.maximize()

    def resizeEvent(self, e):
        self.arrange()
        super().resizeEvent(e)

    def arrange(self):
        width, w = self.width(), self.w
        slim = width < 930
        small = width < 805
        w.format_btn.setText("" if slim else w.tr_ui("Format"))
        w.format_btn.setFixedWidth(
            28
            if slim
            else max(72, w.format_btn.fontMetrics().horizontalAdvance(w.format_btn.text()) + 38)
        )
        for c in (w.main, w.engine, w.theme):
            c.compact = (small and c is w.theme) or (slim and c is w.main and len(c.display()) > 13)
            c.readjust()
        self.flip.setVisible(not small)
        self.sum.setVisible(width >= 740)
        self.brand.setFixedWidth(110 if slim else 116)
        w.build_btn.setFixedWidth(
            84
            if small
            else max(102, w.build_btn.fontMetrics().horizontalAdvance(w.build_btn.text()) + 39)
        )
        # Read actual fixed widths here. Qt's layout hint can still reflect the previous window size.
        tools = (self.brand, self.side, self.folder, w.main, w.engine, w.build_btn,
                 w.format_btn, self.sum, self.flip, w.theme)
        widths = [item.minimumWidth() for item in tools if not item.isHidden()]
        room = width - sum(widths)
        margin, gap = (5, 3) if slim else (14, 7)
        if room < margin + len(widths) * gap + 3 * 28:
            margin = 4
            gap = max(1, min(gap, (room - margin - 3 * 28) // len(widths)))
        self.row.setContentsMargins(margin, 0, 0, 0)
        self.row.setSpacing(gap)
        button_width = min(46, (room - margin - len(widths) * gap) // 3)
        for b in self.lights:
            b.setFixedWidth(max(23, button_width))

    def translate(self):
        w, tr = self.w, self.w.tr_ui
        for b in self.lights:
            b.setToolTip(tr(b.key))
            b.setAccessibleName(tr(b.key))
        for b, key in [
            (self.side, "Toggle Sidebar"),
            (self.folder, "Open Project Folder or File..."),
            (self.sum, "Symbols & Snippets Picker..."),
            (self.flip, "Toggle Light / Dark"),
            (w.build_btn, "Compile Manuscript (⌘B)"),
            (w.theme, "Editorial Studio — Themes, Typography & Tools"),
            (self.brand, "Menu  ·  F10"),
            (w.engine, "Engine"),
            (w.main, "Select Main .tex File to Compile"),
        ]:
            b.setToolTip(tr(key))
            b.setAccessibleName(tr(key))
        w.main.setPlaceholderText(tr("No .tex"))
        self.arrange()

    def compiling(self, active):
        w = self.w
        w.main.setEnabled(not active)
        w.engine.setEnabled(not active)
        w.build_btn.setText(w.tr_ui("Stop" if active else "Compile"))
        w.build_btn.setIcon(symbol("stop" if active else "play", "#ffffff", 14))
        self.arrange()


class Grip(QWidget):
    """Delegate resizing to Windows. The hit area stays off the text and controls."""

    def __init__(self, parent, edges, cursor):
        super().__init__(parent)
        self.edges = edges
        self.setCursor(cursor)

    def mousePressEvent(self, e):
        if e.button() == Qt.LeftButton:
            self.window().windowHandle().startSystemResize(self.edges)


def install_grips(win):
    l, r, t, b = Qt.LeftEdge, Qt.RightEdge, Qt.TopEdge, Qt.BottomEdge
    win.grips = [
        Grip(win, edges, cursor)
        for edges, cursor in (
            (l, Qt.SizeHorCursor),
            (r, Qt.SizeHorCursor),
            (t, Qt.SizeVerCursor),
            (b, Qt.SizeVerCursor),
            (l | t, Qt.SizeFDiagCursor),
            (r | t, Qt.SizeBDiagCursor),
            (l | b, Qt.SizeBDiagCursor),
            (r | b, Qt.SizeFDiagCursor),
        )
    ]


def place_grips(win):
    w, h = win.width(), win.height()
    for grip, rect in zip(
        win.grips,
        [
            (0, 0, 3, h),
            (w - 3, 0, 3, h),
            (0, 0, w, 4),
            (0, h - 4, w, 4),
            (0, 0, 7, 7),
            (w - 7, 0, 7, 7),
            (0, h - 7, 7, 7),
            (w - 7, h - 7, 7, 7),
        ],
    ):
        grip.setGeometry(*rect)
        grip.setVisible(not win.isMaximized() and not win.isFullScreen())
        grip.raise_()


class FilesDelegate(QStyledItemDelegate):
    def __init__(self, owner, outline=False):
        super().__init__(owner)
        self.w, self.outline = owner, outline

    def sizeHint(self, opt, idx):
        return QSize(0, self.w.sidebar.pitch)

    def paint(self, p, opt, idx):
        w, t = self.w, self.w.t
        p.save()
        p.setRenderHint(QPainter.Antialiasing)
        r = opt.rect
        center = r.center().y()
        right = r.right() - 10
        selected = opt.state & QStyle.State_Selected
        if selected or opt.state & QStyle.State_MouseOver:
            p.setPen(Qt.NoPen)
            p.setBrush(QColor(t.selected if selected else t.hover))
            p.drawRoundedRect(QRectF(0, r.top() + 1.5, r.right() - 1, r.height() - 3), 7, 7)
        slim = self.w.sidebar.width() < 156
        if self.outline:
            level = idx.data(Qt.UserRole + 1) or 0
            x = 7 + level * (7 if slim else 12)
            color = t.muted if level else t.accent
            if idx.model().hasChildren(idx):
                direction = "down" if opt.state & QStyle.State_Open else "right"
                glyph(p, direction, color, x - 6, center - 6, 13)
            else:
                p.setPen(Qt.NoPen)
                p.setBrush(QColor(color))
                radius = 2 if level else 2.5
                p.drawEllipse(QRectF(x - radius, center - radius, 2 * radius, 2 * radius))
            x += 10
            num = "L" + str(idx.data(Qt.UserRole))
            p.setFont(font(10, 500))
            p.setPen(QColor(t.muted))
            if not slim:
                p.drawText(
                    QRect(right - 40, r.top(), 46, r.height()), Qt.AlignRight | Qt.AlignVCenter, num
                )
                right -= p.fontMetrics().horizontalAdvance(num) + 2
            bold, value = not level, idx.data()
        else:
            path, role = idx.data(Qt.UserRole), idx.data(Qt.UserRole + 1)
            directory = idx.data(Qt.UserRole + 2)
            x = r.x() + 2
            if directory:
                glyph(
                    p,
                    "down" if opt.state & QStyle.State_Open else "right",
                    t.muted,
                    x - 15,
                    center - 6,
                    13,
                )
            shape = {"MAIN": "main", "REF": "books", "FIG": "photo"}.get(
                role, "folder" if directory else icon_type(path)
            )
            color = {"MAIN": t.red, "REF": t.purple, "FIG": t.green}.get(
                role, t.pdf if shape == "pdf" else t.blue
            )
            glyph(p, shape, color, x, center - 8, 16)
            x += 20 if slim else 25
            if role:
                p.setPen(Qt.NoPen)
                p.setBrush(tint(color, 39))
                badge = QRectF(right - 34, center - 8, 36, 16)
                if slim or right - x < 66:
                    p.drawEllipse(QRectF(right - 4, center - 3, 6, 6))
                    right -= 8
                else:
                    p.drawRoundedRect(badge, 4, 4)
                    p.setPen(QColor(color))
                    p.setFont(font(9, 700))
                    p.drawText(badge, Qt.AlignCenter, role)
                    right -= 39
            value, bold = idx.data(), bool(role)
        p.setFont(font(min(12, w.ui_size) if slim else w.ui_size, 700 if bold else 500, w.ui_face))
        p.setPen(QColor(t.secondary if self.outline and not bold else t.fg))
        label = QRect(x, r.top(), max(0, right - x), r.height())
        p.drawText(
            label, Qt.AlignVCenter, p.fontMetrics().elidedText(value, Qt.ElideMiddle, label.width())
        )
        p.restore()


class DocumentOutline(QTreeWidget):
    levels = ("part", "chapter", "section", "subsection", "subsubsection", "paragraph", "subparagraph")
    heading = re.compile(
        r"\s*\\(" + "|".join(levels) + r")\*?\s*(?:\[[^\]]*\]\s*)?\{((?:[^{}]|\{[^{}]*\})+)\}"
    )

    def __init__(self, w):
        super().__init__()
        self.w = w
        self.setObjectName("outline")
        self.setHeaderHidden(True)
        self.setUniformRowHeights(True)
        self.setIndentation(0)  # The delegate draws the arrow inside the clickable row.
        self.setRootIsDecorated(False)
        self.setExpandsOnDoubleClick(False)
        self.setItemDelegate(FilesDelegate(w, True))
        self.itemClicked.connect(self.visit)
        self.nodes = {}
        self.open_keys = set()
        self.headings = []

    def visit(self, item, column):
        if item.childCount():
            item.setExpanded(not item.isExpanded())
        self.w.goto(item.data(0, Qt.UserRole))

    def rebuild(self, editor):
        headings = []
        if editor:
            for line, text in enumerate(editor.toPlainText().splitlines(), 1):
                match = self.heading.match(text)
                if match:
                    headings.append((line, match[1], match[2]))
        state = editor.open_headings if editor else set()
        same_tab = state is self.open_keys
        if same_tab and headings == self.headings:
            return

        # Keep folds per editor, even when typing shifts the line numbers or a tab is switched.
        scroll = self.verticalScrollBar().value() if same_tab else 0
        self.open_keys.clear()
        self.open_keys.update(key for key, item in self.nodes.items() if item.isExpanded())
        self.open_keys, self.headings = state, headings
        self.clear()
        self.nodes.clear()
        stack = []
        occurrences = {}
        for line, kind, title in headings:
            rank = self.levels.index(kind)
            while stack and stack[-1][0] >= rank:
                stack.pop()
            parent = stack[-1][1] if stack else ()
            # Siblings may have the same title. Keep their fold states independent.
            identity = (parent, kind, title)
            number = occurrences.get(identity, 0)
            occurrences[identity] = number + 1
            key = parent + ((kind, title, number),)
            item = QTreeWidgetItem(self.nodes[parent] if parent else self, [title])
            item.setData(0, Qt.UserRole, line)
            item.setData(0, Qt.UserRole + 1, len(stack))
            item.setToolTip(0, f"{title}  ·  L{line}")
            self.nodes[key] = item
            stack.append((rank, key))
        for key in state:
            if key in self.nodes:
                self.nodes[key].setExpanded(True)
        self.verticalScrollBar().setValue(scroll)


class SidebarDivider(QWidget):
    """A broad drag target around the existing one-pixel line."""

    def __init__(self, sidebar):
        super().__init__(sidebar)
        self.sidebar = sidebar
        self.offset = None
        self.setCursor(Qt.SplitVCursor)

    def paintEvent(self, event):
        p = QPainter(self)
        p.fillRect(0, self.height() // 2, self.width(), 1, QColor(self.sidebar.w.t.edge))

    def mousePressEvent(self, event):
        if event.button() == Qt.LeftButton:
            self.start_height = self.sidebar.w.tree.height()
            self.offset = event.globalPosition().y() - self.start_height

    def mouseMoveEvent(self, event):
        if self.offset is not None and event.buttons() & Qt.LeftButton:
            self.sidebar.position_lists(event.globalPosition().y() - self.offset)

    def mouseReleaseEvent(self, event):
        if event.button() == Qt.LeftButton and self.offset is not None:
            self.sidebar.position_lists(event.globalPosition().y() - self.offset)
            self.offset = None
            if self.sidebar.w.tree.height() != self.start_height:
                self.sidebar.save_split()


class Sidebar(QWidget):
    SPLIT_KEY = "sidebarFileFraction"

    def __init__(self, w, prefs):
        super().__init__()
        self.setObjectName("sidebar")
        self.setAttribute(Qt.WA_StyledBackground)
        self.setMinimumWidth(52)
        self.setMaximumWidth(620)
        self.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Ignored)
        self.w, self.pitch = w, 31
        self.eyebrow = Elide()
        w.project = Elide()
        self.rule = panel("redRule")
        self.file_line, self.tool_line = SidebarDivider(self), panel("line")
        self.prefs = prefs
        fraction = prefs.value(self.SPLIT_KEY, 0.5, float)
        self.file_fraction = fraction if 0 < fraction < 1 else 0.5
        w.files_head = plain("", partial(w.section, True, toggle=True))
        w.outline_head = plain("", partial(w.section, False, toggle=True))
        for b in (w.files_head, w.outline_head):
            b.setObjectName("heading")
        w.tree = QTreeWidget()
        w.tree.setHeaderHidden(True)
        w.tree.setObjectName("projectTree")
        w.tree.setItemDelegate(FilesDelegate(w))
        w.tree.setUniformRowHeights(True)
        w.tree.itemClicked.connect(w.tree_click)
        w.tree.setContextMenuPolicy(Qt.CustomContextMenu)
        w.tree.customContextMenuRequested.connect(w.mark)
        w.outline = DocumentOutline(w)
        self.expanded = {w.tree, w.outline}
        for view in (w.tree, w.outline):
            view.setMouseTracking(True)
            view.setHorizontalScrollBarPolicy(Qt.ScrollBarAlwaysOff)
            view.setVerticalScrollMode(QAbstractItemView.ScrollPerPixel)
            view.setFrameShape(QFrame.NoFrame)
        w.tools = [plain("", fn) for fn in (w.review, w.history, w.references, w.inspect)]
        for b in w.tools:
            b.setObjectName("desk")
        self.footer = panel("sideFooter")
        footer = box(self.footer, space=3, margins=(5, 0, 4, 0))
        self.aux = plain("", w.toggle_aux)
        self.aux.setObjectName("aux")
        self.aux.setFixedHeight(22)
        self.new = Tool("new", w.new, 24, 24)
        self.refresh = Tool("refresh", w.refresh, 24, 24)
        footer.addWidget(self.aux)
        footer.addStretch()
        footer.addWidget(self.new)
        footer.addWidget(self.refresh)
        self.pages = [
            self.eyebrow,
            w.project,
            self.rule,
            self.file_line,
            self.tool_line,
            w.files_head,
            w.outline_head,
            w.tree,
            w.outline,
            self.footer,
            *w.tools,
        ]
        for control in self.pages:
            control.setParent(self)
        self.rail = panel("rail")
        self.rail.setParent(self)
        rail = box(self.rail, True, 5, (0, 9, 0, 7))
        self.rail_files = Tool("folder", lambda: self.expand(True))
        self.rail_outline = Tool("outline", lambda: self.expand(False))
        self.rail_new = Tool("new", w.new)
        self.rail_refresh = Tool("refresh", w.refresh)
        self.rail_aux = plain("Aux", w.toggle_aux)
        self.rail_aux.setObjectName("aux")
        self.rail_aux.setFixedSize(38, 24)
        w.rail = []
        for role in ("MAIN", "REF", "FIG"):
            b = plain(role, partial(w.jump_role, role))
            b.setFixedSize(44, 46)
            w.rail.append(b)
        for item in (
            self.rail_files,
            self.rail_outline,
            *w.rail,
            None,
            self.rail_aux,
            self.rail_new,
            self.rail_refresh,
        ):
            if item:
                rail.addWidget(item, 0, Qt.AlignHCenter)
            else:
                rail.addStretch()

    def expand(self, files):
        w = self.w
        sizes = w.split.sizes()
        w.split.setSizes([220, (sum(sizes) - 220) // 2, (sum(sizes) - 220) // 2])
        w.section(files)

    def translate(self):
        w, tr = self.w, self.w.tr_ui
        if not w.root:
            w.project.setText(tr("No Manuscript"))
        for b, key in zip(w.tools, ("Review", "History", "References", "Inspector")):
            b.setText("  " + tr(key))
        for b, key in (
            (self.new, "New File in Project"),
            (self.refresh, "Refresh Project Tree"),
            (self.rail_files, "Project files"),
            (self.rail_outline, "Document outline"),
            (self.rail_new, "New file"),
            (self.rail_refresh, "Refresh project"),
            (self.aux, "Show / Hide .aux, .log, and build files"),
            (self.rail_aux, "Show / hide build files"),
        ):
            b.setToolTip(tr(key))
        self.arrange()

    def recolor(self):
        w, t = self.w, self.w.t
        self.pitch = max(30, math.ceil(w.ui_size * 2.05)) + 1
        for b, name in zip(w.tools, ("review", "history", "books", "inspect")):
            b.setIcon(symbol(name, t.muted, 15))
        for b, name, c in zip(w.rail, ("main", "books", "photo"), (t.red, t.purple, t.green)):
            b.setStyleSheet(
                f"background:transparent;color:{c};font-size:10px;font-weight:700;padding:0;border:0"
            )
            b.setIcon(symbol(name, c, 12))
            b.setIconSize(QSize(11, 11))
        self.eyebrow.setStyleSheet(f"color:{t.secondary};font-size:10px;font-weight:bold")
        for b in (self.aux, self.rail_aux):
            b.setStyleSheet(f"color:{t.red};border-color:{t.red}" if w.aux_visible else "")
        w.tree.doItemsLayout()
        w.outline.doItemsLayout()
        self.arrange()

    def resizeEvent(self, e):
        super().resizeEvent(e)
        self.arrange()

    def arrange(self, *_):
        w, tr = self.w, self.w.tr_ui
        width, height = self.width(), self.height()
        rail, slim = width < 96, width < 156
        self.rail.setGeometry(self.rect())
        self.rail.setVisible(rail)
        if rail:
            for b in self.pages:
                b.hide()
            return
        combined = not slim and height >= 480
        count = w.tree.topLevelItemCount()
        outlines = len(w.outline.nodes)
        files, outline = w.tree in self.expanded, w.outline in self.expanded
        w.tree.setIndentation(9 if slim else 14)
        w.tree.setVisible(files)
        w.outline.setVisible(outline)
        self.eyebrow.setVisible(not slim)
        self.eyebrow.setText(tr("MANUSCRIPT" if combined or files else "DOCUMENT OUTLINE"))
        self.eyebrow.setGeometry(14, 10, width - 26, 15)
        w.project.show()
        pad = 7 if slim else 14
        face = w.serif if w.project.text().isascii() else w.ui_face
        style = f"font: bold {15 if slim else min(24,w.ui_size+9)}px '{face}'"
        if style != w.project.styleSheet():
            w.project.setStyleSheet(style)
        w.project.setGeometry(pad, 8 if slim else 21, width - pad * 2, 31)
        self.rule.show()
        self.rule.setGeometry(pad, 42 if slim else 60, width - 2 * pad, 2)
        self.footer.setGeometry(0, height - 32, width, 32)
        self.footer.show()
        self.aux.setText("●" if slim else "●  Aux")
        self.new.setVisible(width >= 104)
        self.new.setEnabled(bool(w.root))
        self.refresh.setEnabled(bool(w.root))
        for b in (self.tool_line, *w.tools):
            b.setVisible(combined)
        self.file_line.setVisible(combined or (files and outline))
        self.file_line.setEnabled(files and outline)
        for b, key, visible, count_value in (
            (w.files_head, "FILES", files, count),
            (w.outline_head, "OUTLINE", outline, outlines),
        ):
            b.show()
            b.setIcon(
                symbol("down" if visible else "right", w.t.muted, 13)
                if combined
                else symbol(
                    "folder" if b is w.files_head else "outline", w.t.fg if visible else w.t.muted
                )
            )
            b.setText(
                "  " + tr(key) + "    /    " + str(count_value)
                if combined
                else ("" if slim or width < 190 else tr(key.title()))
            )
            b.setToolTip(tr(key.title()))
            b.setStyleSheet(
                ""
                if combined
                else f"text-align:center;background:{w.t.selected if visible else w.t.control};padding:0"
            )
        if combined:
            w.files_head.setGeometry(12, 77, width - 24, 23)
            self.tool_line.setGeometry(16, height - 141, width - 32, 1)
            for i, b in enumerate(w.tools):
                b.setGeometry(11, height - 131 + i * 22, width - 22, 22)
        else:
            y = 52 if slim else 72
            half = (width - pad * 2) // 2
            w.files_head.setGeometry(pad, y, half, 26)
            w.outline_head.setGeometry(pad + half, y, half, 26)
        self.position_lists()

    def save_split(self):
        self.prefs.setValue(self.SPLIT_KEY, self.file_fraction)
        self.prefs.sync()

    def position_lists(self, requested_height=None):
        w, width, height = self.w, self.width(), self.height()
        both = len(self.expanded) == 2
        combined = width >= 156 and height >= 480
        if combined:
            start, end, gap, pad = 107, height - 151, 44, 8
        else:
            # The compact layout keeps its two existing header buttons side by side.
            start, end, gap, pad = (84 if width < 156 else 104), height - 34, (10 if both else 0), 4
        available = max(0, end - start - gap)
        if both:
            minimum = min(2 * self.pitch, available // 2)
            split = round(available * self.file_fraction if requested_height is None else requested_height)
            split = max(minimum, min(available - minimum, split))
            if requested_height is not None and available and split != w.tree.height():
                self.file_fraction = split / available
        else:
            split = available if w.tree in self.expanded else 0
        w.tree.setGeometry(pad, start, width - 2 * pad, split)
        w.outline.setGeometry(pad, start + split + gap, width - 2 * pad, available - split)
        if combined:
            w.outline_head.setGeometry(12, start + split + 14, width - 24, 22)
        line_y = start + split + (2 if combined else 5)
        self.file_line.setGeometry(2 * pad, line_y - 4, width - 4 * pad, 9)
        self.file_line.raise_()


class DocumentTabs(QTabBar):
    def __init__(self, owner, preview):
        super().__init__()
        self.w, self.preview = owner, preview
        self.setUsesScrollButtons(True)
        self.setExpanding(False)
        self.setDrawBase(False)
        self.setFixedHeight(39)
        self.setMinimumWidth(0)
        self.setElideMode(Qt.ElideMiddle)
        self.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Fixed)
        self.setFocusPolicy(Qt.NoFocus)

    def permanent(self, i):
        return self.preview and i == 0

    def tabSizeHint(self, i):
        width = QFontMetrics(font(self.w.ui_size, 600, self.w.ui_face)).horizontalAdvance(self.tabText(i))
        return QSize(min(212, width + (46 if self.permanent(i) else 56)), 39)

    def minimumTabSizeHint(self, i):
        return QSize(80 if self.permanent(i) else 90, 39)

    def paintEvent(self, e):
        t = self.w.t
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        for i in range(self.count()):
            r = self.tabRect(i)
            if not r.intersects(e.rect()):
                continue
            active = i == self.currentIndex()
            title = self.tabText(i)
            kind = "pdf" if self.permanent(i) else icon_type(Path(title))
            if active:
                p.fillRect(r.x(), 37, r.width(), 2, QColor(t.accent))
            x = r.x() + 8
            glyph(p, kind, t.red if active else t.number, x, 12, 14)
            p.setFont(font(self.w.ui_size, 700 if active else 500, self.w.ui_face))
            p.setPen(QColor(t.fg if active and self.preview else t.text if active else t.current))
            label = r.adjusted(28, 0, -(9 if self.permanent(i) else 19), 0)
            p.drawText(
                label,
                Qt.AlignVCenter,
                p.fontMetrics().elidedText(title, Qt.ElideMiddle, max(1, label.width())),
            )

    def mouseReleaseEvent(self, e):
        if e.button() == Qt.MiddleButton:
            index = self.tabAt(e.position().toPoint())
            if index >= 0 and not self.permanent(index):
                self.tabCloseRequested.emit(index)
            return
        super().mouseReleaseEvent(e)


class Pane(QWidget):
    currentChanged = Signal(int)

    def __init__(self, owner, preview=False):
        super().__init__()
        self.w, self.preview = owner, preview
        self.setMinimumWidth(240)
        self.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Ignored)
        outer = box(self, True)
        self.head = panel("previewHead" if preview else "editorHead")
        self.head.setFixedHeight(39)
        self.top = box(self.head, margins=(19 if preview else 8, 0, 5 if preview else 15, 0))
        self.tabs = DocumentTabs(owner, preview)
        self.tabs.tabCloseRequested.connect(owner.close_preview if preview else owner.close_tab)
        self.top.addWidget(self.tabs, 1)
        outer.addWidget(self.head)
        self.find = None
        self.stack = QStackedWidget()
        self.stack.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Ignored)
        outer.addWidget(self.stack, 1)
        self.empty = panel("previewEmpty" if preview else "editorEmpty")
        self.empty.setParent(self.stack)
        self.empty.setAttribute(Qt.WA_TransparentForMouseEvents)
        labels = box(self.empty, True, 9, (15, 0, 15, 0))
        labels.addStretch()
        self.title = QLabel()
        self.help = QLabel()
        for item in (self.title, self.help):
            item.setAlignment(Qt.AlignCenter)
            item.setWordWrap(True)
            labels.addWidget(item)
        labels.addStretch()
        self.tabs.currentChanged.connect(self.select)
        if preview:
            self.controls = QWidget()
            self.ops = box(self.controls, space=3)
            page = owner.page
            zoom = owner.zoom
            owner.back_btn = Tool("back", lambda: self.currentWidget().go_back(), 22, 24, 14)
            self.prev = Tool("left", lambda: page(-1), 19, 24, 15)
            self.next = Tool("right", lambda: page(1), 19, 24, 15)
            self.out = Tool("zoomOut", lambda: zoom(0.85), 22, 24, 14)
            self.into = Tool("zoomIn", lambda: zoom(1.18), 22, 24, 14)
            self.fit = Tool("fit", lambda: zoom(0), 23, 24, 16)
            self.search = Tool("find", owner.find_pdf, 22, 24, 14)
            self.n, self.percent = QLabel(), QLabel()
            for label in (self.n, self.percent):
                label.setAlignment(Qt.AlignCenter)
            for b in [
                owner.back_btn,
                self.prev,
                self.n,
                self.next,
                self.out,
                self.percent,
                self.into,
                self.fit,
                self.search,
            ]:
                self.ops.addWidget(b)
            self.top.addWidget(self.controls)
        self.currentChanged.connect(self.update_controls)

    def translate(self):
        w, tr = self.w, self.w.tr_ui
        if self.preview:
            self.title.setText(tr("PDF Preview"))
            self.help.setText(
                tr("Press ⌘B to typeset your manuscript, or click any PDF or figure in the sidebar.")
            )
            if w.pdf.path is None:
                self.setTabText(0, tr("Compiled PDF"))
            for b, key in (
                (self.prev, "Previous Page"),
                (self.next, "Next Page"),
                (self.out, "Zoom Out (⌘-)"),
                (self.into, "Zoom In (⌘+)"),
                (self.fit, "Fit Width"),
                (self.search, "Search PDF (⌘F)"),
            ):
                b.setToolTip(tr(key).replace("Ctrl+F", "Ctrl+Shift+F"))
        else:
            self.title.setText(tr("Open a Manuscript"))
            self.help.setText(
                tr("Choose a LaTeX project folder (⌘O) or select a source file from the sidebar.")
            )
        for i in range(self.count()):
            if not self.tabs.permanent(i):
                self.tabs.tabButton(i, QTabBar.RightSide).setToolTip(tr("Close Tab"))
        if self.find and self.find.isVisible():
            self.find.open_bar(self.find.bottom.isVisible())
        self.update_controls()

    def open_search(self, replace=False):
        if self.find is None:
            self.find = Search(self)
            self.layout().insertWidget(1, self.find)
        self.find.open_bar(replace)

    def recolor(self):
        w, t = self.w, self.w.t
        self.title.setStyleSheet(f"font:bold {w.ui_size+5}px '{w.serif}';color:{t.secondary}")
        self.help.setStyleSheet(f"font-size:{w.ui_size}px;color:{t.muted}")
        if not self.title.text().isascii():
            self.title.setStyleSheet(f"font:bold {w.ui_size+5}px '{w.ui_face}';color:{t.secondary}")
        if self.preview:
            for l in (self.n, self.percent):
                l.setStyleSheet(f"font-size:12px;font-weight:600;color:{t.secondary}")
        self.tabs.updateGeometry()
        self.tabs.update()

    def resizeEvent(self, e):
        super().resizeEvent(e)
        self.update_controls()

    def moveEvent(self, e):
        super().moveEvent(e)
        if self.preview and hasattr(self.w, "link"):
            self.w.position_link()

    def update_controls(self, *_):
        if self.preview:
            w, pdf = self.w, self.currentWidget()
            if not pdf:
                return
            document = bool(pdf.pages)
            page = pdf.page_index() if document else 0
            self.n.setText(
                f"{page+1} / {len(pdf.pages)}" if document else w.tr_ui("No PDF") if not pdf.path else ""
            )
            self.percent.setText(f"{pdf.scale:.0%}" if document else "–")
            width = self.width()
            self.ops.setSpacing(6 if width >= 500 else 2 if width >= 370 else 0)
            self.n.setVisible(width >= 323 and (document or not pdf.path))
            self.percent.setVisible(width >= 400)
            self.prev.setEnabled(page > 0)
            self.next.setEnabled(page + 1 < len(pdf.pages))
            for b in (self.out, self.into, self.fit, self.search):
                b.setEnabled(document)
            for b in (self.prev, self.next, self.out, self.into, self.fit, self.search):
                b.setFixedWidth(22 if width >= 360 else 18)
            w.back_btn.setVisible(bool(pdf.history))
            self.empty.setVisible(pdf.path is None)
        else:
            self.empty.setVisible(not self.count())
        self.empty.setGeometry(self.stack.rect())
        self.empty.raise_()

    def select(self, index):
        if index >= 0:
            self.stack.setCurrentIndex(index)
        elif self.find is not None:
            self.find.hide()
        self.currentChanged.emit(index)

    def addTab(self, widget, title):
        self.stack.addWidget(widget)
        i = self.tabs.addTab(title)
        if not self.tabs.permanent(i):
            b = Tool("close", lambda: self.close_button(b), 17, 18, 13)
            b.recolor(self.w.t, self.w.t.number)
            b.setToolTip(self.w.tr_ui("Close Tab"))
            self.tabs.setTabButton(i, QTabBar.RightSide, b)
        return i

    def close_button(self, button):
        for i in range(self.count()):
            if self.tabs.tabButton(i, QTabBar.RightSide) is button:
                self.tabs.tabCloseRequested.emit(i)
                return

    def removeTab(self, i):
        self.stack.removeWidget(self.widget(i))
        self.tabs.removeTab(i)

    def setTabText(self, i, title):
        self.tabs.setTabText(i, title)

    def setTabToolTip(self, i, title):
        self.tabs.setTabToolTip(i, title)

    def currentIndex(self):
        return self.tabs.currentIndex()

    def currentWidget(self):
        return self.stack.currentWidget()

    def widget(self, index):
        return self.stack.widget(index)

    def setCurrentIndex(self, i):
        self.tabs.setCurrentIndex(i)

    def setCurrentWidget(self, widget):
        self.tabs.setCurrentIndex(self.stack.indexOf(widget))

    def count(self):
        return self.stack.count()


class StatusBar(QWidget):
    def __init__(self, w):
        super().__init__()
        self.setObjectName("footer")
        self.setAttribute(Qt.WA_StyledBackground)
        self.setFixedHeight(28)
        self.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Fixed)
        self.w = w
        w.globe = Tool("globe", w.languages, 22, 23, 16)
        self.name, self.cloud = Elide(), QLabel()
        w.status = Elide()
        w.online = plain("", w.versions)
        w.online.setObjectName("online")
        w.online.setFixedHeight(23)
        w.feature_btn = Tool("bulb", w.show_board, 23, 23, 16)
        self.words, w.cursor = Elide("", Qt.AlignRight), Elide("", Qt.AlignRight)
        grid = QGridLayout(self)
        grid.setContentsMargins(10, 0, 10, 0)
        grid.setSpacing(7)
        for i, items in (
            (0, (w.globe, self.name, self.cloud, w.status, None)),
            (2, (w.feature_btn, None, self.words, w.cursor)),
        ):
            wrap = QWidget()
            wrap.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Preferred)
            layout = box(wrap, space=10)
            for item in items:
                if item:
                    layout.addWidget(item)
                else:
                    layout.addStretch()
            grid.addWidget(wrap, 0, i)
            grid.setColumnStretch(i, 1)
        grid.addWidget(w.online, 0, 1, Qt.AlignCenter)

    def refresh(self):
        w = self.w
        self.name.setText("▸  " + w.root.name if w.root else "")
        self.name.setToolTip(str(w.root or ""))
        self.cloud.setText(w.tr_ui("Shadow Build"))
        self.cloud.setVisible(bool(w.root) and self.width() >= 985)
        self.name.setVisible(bool(w.root))
        self.name.setMaximumWidth(min(180, self.width() // 8))
        self.words.setVisible(self.width() >= 770)

    def resizeEvent(self, e):
        super().resizeEvent(e)
        self.refresh()

    def recolor(self):
        w, t = self.w, self.w.t
        for label in (self.name, self.cloud, w.status, w.cursor, self.words):
            label.setStyleSheet(
                f"color:{t.fg if label==self.words else t.secondary};"
                f"font-size:{11 if label==self.cloud else 12}px;"
                f"font-weight:{500 if label in (self.name,w.cursor) else 600}"
            )


def setup(w, engines, prefs, tr, serif, make_pdf, readonly):
    w.tr_ui, w.serif = tr, serif
    w.ui_size, w.ui_face = 13, "Segoe UI"
    w.t = colors("Nature Dark")
    w.aux_visible = prefs.value("showAux", False, bool)
    w.board = None
    w.bar = TitleBar(w, engines, prefs)
    w.sidebar = Sidebar(w, prefs)
    w.editors = Pane(w)
    w.editors.currentChanged.connect(w.switch_tab)
    w.editors.currentChanged.connect(w.hide_equation)
    w.viewer = Pane(w, True)
    w.pdf = make_pdf(w)
    w.viewer.addTab(w.pdf, tr("Compiled PDF"))
    w.viewer.currentChanged.connect(w.update_back)
    w.log = readonly()
    w.log.setObjectName("buildLog")
    w.drawer = BuildDrawer(w)
    w.drawer.hide()
    w.middle = QSplitter(Qt.Vertical)
    w.middle.addWidget(w.editors)
    w.middle.addWidget(w.drawer)
    w.middle.setChildrenCollapsible(False)
    w.split = QSplitter(Qt.Horizontal)
    w.split.setHandleWidth(1)
    for child in (w.sidebar, w.middle, w.viewer):
        w.split.addWidget(child)
    w.split.setChildrenCollapsible(False)
    w.split.setStretchFactor(0, 0)
    w.split.setStretchFactor(1, 1)
    w.split.setStretchFactor(2, 1)
    w.split.splitterMoved.connect(w.layout_side)
    w.footer = StatusBar(w)
    body = panel("body")
    layout = box(body, True)
    layout.addWidget(w.bar)
    layout.addWidget(w.split, 1)
    layout.addWidget(w.footer)
    w.link = Tool("linkPlus", w.toggle_link, 26, 24, 16)
    w.link.setParent(body)
    w.link.setObjectName("link")
    w.setCentralWidget(body)
    install_grips(w)
    w.initial_split = True


def apply(w, prefs):
    t = w.t = colors(w.theme.currentText())
    system = {"文件": "Microsoft YaHei UI", "ファイル": "Yu Gothic UI", "파일": "Malgun Gothic"}.get(
        w.tr_ui("File"), "Segoe UI"
    )
    w.ui_face = w.serif if prefs.value("uiSerif", False, bool) else system
    w.ui_size = max(11, min(18, prefs.value("uiSize", 13, int)))
    f = w.font_choice()
    w.setStyleSheet(stylesheet(t, w.ui_face, w.ui_size, f.family(), f.pixelSize()))
    for b in w.findChildren(Tool):
        b.recolor(t, t.number if b.glyph == "close" else None)
    for e in w.all_editors():
        e.refresh_style()
    w.bar.arrange()
    w.sidebar.recolor()
    w.drawer.recolor()
    w.footer.recolor()
    w.viewer.recolor()
    w.editors.recolor()
    w.link_style()
    w.update()


def word_counts(root, main, buffers, current, selection):
    """Read only project TeX inclusions, once each. Runs off the GUI thread."""
    import re

    environments = re.compile(
        r"\\begin\{(equation\*?|align\*?|gather\*?|multline\*?|tikzpicture|verbatim\*?|lstlisting|minted|comment)\}.*?\\end\{\1\}",
        re.S,
    )
    markup = re.compile(
        r"\$\$.*?\$\$|\\\[.*?\\\]|\\(?:cite|citep|citet|autocite|parencite|textcite|ref|eqref|autoref|cref|Cref|pageref|label|includegraphics|input|include|subfile|bibliography|bibliographystyle|addbibresource|usepackage|documentclass|begin|end|hspace|vspace|setlength|newcommand|renewcommand|pagestyle|thispagestyle|color|textcolor)\*?\s*(?:\[[^\]]*\])*\{[^}]*\}|\\[a-zA-Z@]+\*?(?:\[[^\]]*\])?|\\[^a-zA-Z\s]",
        re.S,
    )
    tokens = re.compile(r"[A-Za-z0-9]+(?:['’-][A-Za-z0-9]+)*|[\u3400-\u9fff\u3040-\u30ff]")

    def body(text):
        source = environments.sub(" ", re.sub(r"(?<!\\)%[^\n]*", " ", text))
        return source.split(r"\end{document}", 1)[0].split(r"\endinput", 1)[0]

    def count(text):
        return len(tokens.findall(markup.sub(" ", text)))

    total, visited = 0, set()
    pending = [main] if main else []
    while pending:
        path = pending.pop()
        if path in visited or not path.is_relative_to(root):
            continue
        visited.add(path)
        try:
            source = body(buffers[path] if path in buffers else path.read_text(encoding="utf-8-sig"))
        except (OSError, UnicodeError):
            continue
        if path == main:
            source = source.split(r"\begin{document}", 1)[-1]
        total += count(source)
        for name in re.findall(r"(?<!\\)\\(?:input|include|subfile)\s*\{([^}]+)\}", source):
            name = name.strip()
            if not name or "\\" in name or ":" in name or name.startswith("/"):
                continue
            if not Path(name).suffix:
                name += ".tex"
            if Path(name).suffix.lower() not in (".tex", ".ltx"):
                continue
            for directory in (main.parent, path.parent):
                try:
                    child = (directory / name).resolve()
                    if child.is_relative_to(root) and (child in buffers or child.is_file()):
                        pending.append(child)
                        break
                except (OSError, ValueError):
                    continue
    return count(body(selection)), count(body(buffers[current])), total


class Edition(QPushButton):
    def __init__(self, owner, name):
        super().__init__()
        self.w, self.name = owner, name
        self.setFixedHeight(76)
        self.setToolTip(name)
        self.setAccessibleName(name)
        self.setCursor(Qt.PointingHandCursor)

    def paintEvent(self, event):
        t, w = colors(self.name), self.w
        selected = w.theme.currentText() == self.name
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setBrush(QColor(t.bg))
        line = w.t.accent if selected else w.t.muted if self.underMouse() else w.t.edge
        p.setPen(QPen(QColor(line), 2 if selected else 1))
        p.drawRoundedRect(QRectF(self.rect()).adjusted(1, 1, -1, -1), 9, 9)
        for i, (text, color) in enumerate(
            [
                (r"\section{Light}", t.section),
                (r"\begin{equation}", t.environment),
                (r" I(r) = I_0 \cos^2 x", t.math),
            ]
        ):
            p.setFont(font(10, 700 if i == 0 else 400, w.serif))
            p.setPen(QColor(color))
            p.drawText(12, 16 + i * 12, text)
        p.setPen(QColor(t.rule))
        p.drawLine(10, 49, self.width() - 10, 49)
        p.setFont(font(12, 700 if selected else 500, w.serif))
        p.setPen(QColor(t.text))
        p.drawText(12, 66, self.name)
        if selected:
            p.setPen(Qt.NoPen)
            p.setBrush(QColor(t.section))
            p.drawEllipse(QRectF(self.width() - 23, 56, 10, 10))


def popup(w, anchor, width, maximum, align_right=True):
    surface = QWidget(w, Qt.Popup | Qt.FramelessWindowHint)
    surface.setAttribute(Qt.WA_DeleteOnClose)
    surface.setObjectName("popup")
    screen = w.screen().availableGeometry()
    surface.setFixedSize(min(width, screen.width() - 16), min(maximum, screen.height() - 26))
    pos = anchor.mapToGlobal(QPoint(anchor.width() - width if align_right else 0, anchor.height() + 6))
    surface.move(
        max(screen.x() + 5, min(pos.x(), screen.right() - width - 5)),
        max(screen.y() + 5, min(pos.y(), screen.bottom() - surface.height() - 5)),
    )
    return surface


def studio(w, prefs):
    tr, t = w.tr_ui, w.t
    pop = popup(w, w.theme, 404, 604)
    body = QWidget()
    scroll = QScrollArea()
    scroll.setFrameShape(QFrame.NoFrame)
    scroll.setWidgetResizable(True)
    scroll.setWidget(body)
    scroll.setStyleSheet(f"QScrollArea,QScrollArea>QWidget>QWidget {{background:{t.bar};border:none}}")
    box(pop, True, margins=(3, 3, 3, 3)).addWidget(scroll)
    outer = box(body, True, 7, (13, 10, 13, 12))

    def caption(msg):
        label = QLabel(tr(msg))
        label.setStyleSheet(f"color:{t.muted};font-size:10px;font-weight:700")
        return label

    head = QHBoxLayout()
    names = QVBoxLayout()
    names.setSpacing(1)
    title = QLabel(tr("Editorial Studio"))
    title.setStyleSheet(f"font:bold 18px '{w.serif if title.text().isascii() else w.ui_face}'")
    names.addWidget(title)
    names.addWidget(caption("THEMES & TYPOGRAPHY"))
    head.addLayout(names)
    head.addStretch()

    def launch(fn):
        pop.close()
        fn()

    def pick(name):
        launch(lambda: w.pick_theme(name))

    auto = plain(tr("Auto (macOS)").replace("macOS", "Windows"), partial(pick, None))
    auto.setCheckable(True)
    auto.setChecked(w.theme_auto)
    auto.setStyleSheet(f"font-size:11px;color:{t.red if w.theme_auto else t.secondary}")
    head.addWidget(auto)
    outer.addLayout(head)
    rule = panel("redRule")
    rule.setFixedHeight(2)
    outer.addWidget(rule)
    for section, choices in (("LIGHT EDITIONS", LIGHT), ("DARK EDITIONS", DARK)):
        outer.addWidget(caption(section))
        grid = QGridLayout()
        grid.setSpacing(7)
        for i, name in enumerate(choices):
            tile = Edition(w, name)
            tile.clicked.connect(lambda _, name=name: pick(name))
            grid.addWidget(tile, i // 2, i % 2)
        outer.addLayout(grid)
    typo = QGridLayout()
    typo.setSpacing(6)
    for i, key in enumerate(("Manuscript", "Interface")):
        label = QLabel(tr(key))
        label.setStyleSheet("font-size:12px;font-weight:600")
        typo.addWidget(label, i, 0)
        choices = QComboBox()
        choices.setStyleSheet("font-size:12px")
        if not i:
            choices.addItems(
                list(
                    dict.fromkeys(
                        [
                            w.serif,
                            "Georgia",
                            "Cambria",
                            "Consolas",
                            "Courier New",
                            "Microsoft YaHei UI",
                            w.font_choice().family(),
                        ]
                    )
                )
            )
            choices.setCurrentText(w.font_choice().family())
        else:
            choices.addItems([tr("Editorial Serif"), "Segoe UI"])
            choices.setCurrentIndex(0 if prefs.value("uiSerif", False, bool) else 1)
        choices.setSizePolicy(QSizePolicy.Ignored, QSizePolicy.Fixed)
        typo.addWidget(choices, i, 1)

        def change_face(index, i=i, choices=choices):
            prefs.setValue("uiSerif" if i else "font", index == 0 if i else choices.currentText())
            w.paint_theme()

        choices.activated.connect(change_face)
        size = QDoubleSpinBox()
        size.setDecimals(0)
        size.setRange(11 if i else 10, 18 if i else 32)
        size.setValue(w.ui_size if i else w.font_choice().pixelSize())
        size.setFixedWidth(62)
        size.setStyleSheet("font-size:12px")

        def adjust(value, i=i):
            prefs.setValue("uiSize" if i else "editorPx", int(value))
            w.paint_theme()

        size.valueChanged.connect(adjust)
        typo.addWidget(size, i, 2)
    typo.setColumnStretch(1, 1)
    outer.addLayout(typo)
    footer = QHBoxLayout()
    for title, fn in (("Sync PDF", w.sync), ("Build Log", w.toggle_log), ("Settings…", w.settings)):
        b = plain(tr(title), partial(launch, fn))
        b.setStyleSheet("font-size:12px;font-weight:600")
        footer.addWidget(b, 1)
    outer.addLayout(footer)
    pop.show()
    return pop


def snippets(w):
    tr = w.tr_ui
    pop = popup(w, w.bar.sum, 384, 427)
    outer = box(pop, True, 9, (14, 14, 14, 14))
    title = QLabel(tr("Symbols & Snippets Picker...").rstrip(".…"))
    title.setStyleSheet(f"font:bold 17px '{w.serif if title.text().isascii() else w.ui_face}'")
    outer.addWidget(title)
    search = QLineEdit()
    search.setPlaceholderText(tr("Search"))
    outer.addWidget(search)

    def insert(text):
        editor = w.current()
        pop.close()
        if editor:
            editor.setFocus()
            editor.insertPlainText(text)

    grid = QGridLayout()
    grid.setSpacing(4)
    names = "alpha beta gamma delta epsilon theta lambda mu pi rho sigma phi omega Gamma Delta Sigma Omega pm times infty sum int partial nabla".split()
    for i, (char, name) in enumerate(zip("αβγδεθλμπρσφωΓΔΣΩ±×∞∑∫∂∇", names)):
        b = plain(char, partial(insert, "\\" + name))
        b.setToolTip("\\" + name)
        b.setFixedSize(40, 30)
        b.setStyleSheet("font:16px 'Cambria Math';padding:0")
        grid.addWidget(b, i // 8, i % 8)
    outer.addLayout(grid)
    choices = QListWidget()
    entries = [
        r"\sum_{i=1}^n",
        r"\frac{}{}",
        r"\sqrt{}",
        r"\section{}",
        r"\subsection{}",
        r"\cite{}",
        "\\begin{equation}\n\n\\end{equation}",
        "\\begin{figure}\n\\centering\n\\includegraphics[width=\\linewidth]{}\n\\caption{}\n\\end{figure}",
        "\\begin{table}\n\\begin{tabular}{ll}\nA & B \\\\\n\\end{tabular}\n\\end{table}",
        *["\\" + n for n in names],
    ]
    for raw in entries:
        choices.addItem(raw.splitlines()[0])
        item = choices.item(choices.count() - 1)
        item.setData(Qt.UserRole, raw)
        item.setToolTip(raw)

    def filter_rows(text):
        for i, raw in enumerate(entries):
            choices.item(i).setHidden(text.lower() not in raw.lower())
        choices.setCurrentRow(
            next((i for i in range(choices.count()) if not choices.item(i).isHidden()), -1)
        )

    filter_rows("")
    search.textChanged.connect(filter_rows)
    search.returnPressed.connect(
        lambda: insert(entries[choices.currentRow()]) if choices.currentRow() >= 0 else None
    )
    choices.itemClicked.connect(lambda item: insert(item.data(Qt.UserRole)))
    choices.itemActivated.connect(lambda item: insert(item.data(Qt.UserRole)))
    outer.addWidget(choices)
    pop.show()
    search.setFocus()
    return pop


class BuildDrawer(QWidget):
    def __init__(self, w):
        super().__init__()
        self.w = w
        outer = box(self, True)
        header = panel("bar")
        header.setFixedHeight(32)
        controls = box(header, space=6, margins=(8, 0, 7, 0))
        self.stack = QStackedWidget()
        self.issues = QListWidget()
        self.issues.itemClicked.connect(self.locate)
        self.stack.addWidget(self.issues)
        self.stack.addWidget(w.log)
        self.buttons = []
        for i in (0, 1):
            b = plain("", partial(self.switch, i))
            b.setObjectName("plain")
            b.setCheckable(True)
            b.setFixedHeight(22)
            controls.addWidget(b)
            self.buttons.append(b)
        self.summary = Elide()
        controls.addWidget(self.summary, 1)
        self.close_btn = Tool("close", w.toggle_log, 22, 22, 14)
        controls.addWidget(self.close_btn)
        outer.addWidget(header)
        outer.addWidget(self.stack, 1)
        self.switch(1)

    def translate(self):
        for b, key in zip(self.buttons, ("Issues", "Build Log")):
            b.setText("   " + self.w.tr_ui(key) + "   ")
        self.close_btn.setToolTip(self.w.tr_ui("Hide Log"))

    def recolor(self):
        self.summary.setStyleSheet(f"color:{self.w.t.muted};font-size:11px")

    def switch(self, i):
        self.stack.setCurrentIndex(i)
        for n, b in enumerate(self.buttons):
            b.setChecked(i == n)

    def clear(self):
        self.issues.clear()
        self.summary.clear()

    def refresh(self):
        import re

        w = self.w
        self.clear()
        for s in w.log.toPlainText().splitlines():
            if re.search(r"^!|Warning:|Error:|(?:Over|Under)full \\|:\d+: ", s):
                self.issues.addItem(s.strip())
        self.summary.setText(str(self.issues.count()) + "  ·  " + w.status.text())
        if not self.issues.count():
            self.switch(1)

    def locate(self, item):
        import re

        hit = re.search(r"(.+?):(\d+):", item.text())
        if hit and self.w.root:
            path = next((p for p in self.w.paths if p.name == Path(hit[1]).name), None)
            if path and self.w.open(path):
                self.w.goto(int(hit[2]))


class Search(QWidget):
    def __init__(self, pane):
        super().__init__()
        self.pane, self.w = pane, pane.w
        self.query, self.replacement = QLineEdit(), QLineEdit()
        self.report = Elide()
        self.report.setMaximumWidth(80)
        self.last = None
        outer = box(self, True, 3, (7, 5, 7, 5))
        row = QHBoxLayout()
        row.setSpacing(3)
        self.prev = Tool("up", partial(self.seek, True), 23, 23, 14)
        self.next = Tool("down", self.seek, 23, 23, 14)
        self.close_btn = Tool("close", self.dismiss, 23, 23, 14)
        for b in (self.prev, self.next, self.close_btn):
            b.recolor(self.w.t)
        for b in (self.query, self.report, self.prev, self.next, self.close_btn):
            row.addWidget(b, 1 if b is self.query else 0)
        outer.addLayout(row)
        self.bottom = QWidget()
        lower = box(self.bottom, space=4)
        self.swap = plain("", self.replace)
        self.all = plain("", partial(self.replace, True))
        for b in (self.replacement, self.swap, self.all):
            lower.addWidget(b)
        outer.addWidget(self.bottom)
        self.query.returnPressed.connect(self.seek)
        self.query.textChanged.connect(self.reset)
        self.replacement.returnPressed.connect(self.replace)
        from PySide6.QtGui import QShortcut

        self.esc = QShortcut("Esc", self)
        self.esc.setContext(Qt.WidgetWithChildrenShortcut)
        self.esc.activated.connect(self.dismiss)

    def reset(self, *_):
        self.last = None
        self.report.clear()

    def open_bar(self, replace=False):
        tr = self.w.tr_ui
        placeholder = tr("Find in PDF (⌘F)..." if self.pane.preview else "Find in file (⌘F)...")
        self.query.setPlaceholderText(
            placeholder.replace("Ctrl+F", "Ctrl+Shift+F") if self.pane.preview else placeholder
        )
        self.replacement.setPlaceholderText(tr("Replace"))
        self.swap.setText(tr("Replace"))
        self.all.setText(tr("All"))
        self.close_btn.setToolTip(tr("Close (Esc)"))
        self.next.setToolTip(tr("Find Next"))
        self.prev.setToolTip(tr("Find Previous"))
        self.bottom.setVisible(replace)
        if not self.pane.preview:
            selected = self.w.current().textCursor().selectedText()
            if selected and "\u2029" not in selected:
                self.query.setText(selected)
        self.show()
        self.query.setFocus()
        self.query.selectAll()

    def dismiss(self):
        self.hide()
        if self.pane.currentWidget():
            self.pane.currentWidget().setFocus()

    def seek(self, backward=False):
        from PySide6.QtGui import QTextCursor, QTextDocument

        target, query = self.pane.currentWidget(), self.query.text()
        if not target or not query:
            return
        self.report.clear()
        if self.pane.preview:
            if not target.document:
                return
            step = -1 if backward else 1
            idx = target.page_index() + (step if self.last == (target.path, query) else 0)
            for n in range(len(target.pages)):
                i = (idx + n * step) % len(target.pages)
                page = target.document[i]
                text = page.get_textpage()
                match = query.casefold() in text.get_text_bounded().casefold()
                text.close()
                page.close()
                if match:
                    self.last = (target.path, query)
                    target.go(i)
                    self.report.setText(str(i + 1))
                    return
        else:
            flags = QTextDocument.FindBackward if backward else QTextDocument.FindFlags()
            old = target.textCursor()
            if target.find(query, flags):
                return
            target.moveCursor(QTextCursor.End if backward else QTextCursor.Start)
            if target.find(query, flags):
                return
            target.setTextCursor(old)
        self.report.setText(self.w.tr_ui("No matches"))

    def replace(self, every=False):
        from PySide6.QtGui import QTextCursor

        editor = self.w.current()
        query = self.query.text()
        if not editor or not query:
            return
        cursor = editor.textCursor()
        if every:
            source = editor.toPlainText()
            if query not in source:
                self.report.setText(self.w.tr_ui("No matches"))
                return
            cursor.select(QTextCursor.Document)
            cursor.insertText(source.replace(query, self.replacement.text()))
        elif cursor.selectedText().casefold() == query.casefold():
            cursor.insertText(self.replacement.text())
        self.seek()
