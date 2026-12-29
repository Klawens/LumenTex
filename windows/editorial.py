"""Windows drawing primitives. Metrics are device-independent Qt pixels."""
from functools import lru_cache
from types import SimpleNamespace
from PySide6.QtCore import Qt, QRectF, QPointF, QSize, QRect
from PySide6.QtGui import (
    QColor,
    QFont,
    QPainter,
    QPainterPath,
    QPen,
    QPolygonF,
    QPixmap,
    QIcon,
    QFontMetrics,
)
from PySide6.QtWidgets import QPushButton, QLabel, QComboBox

# In the same order as EditorTheme.swift. Never depend on the source tree at runtime.
FIELDS = (
    "bg text caret selection active gutter rule number current keyword section "
    "environment math string reference comment brace error warning"
).split()
THEMES = {
    "Nature Light": "faf8f4 1e2126 b81d24 d8e6f8 f2efe8 faf8f4 e4dfd5 9e988d 2d3036 1c4e80 b81d24 68369a 0e6b56 a84a10 8c5808 808780 636a75 c62828 b06800",
    "Apple White": "ffffff 24292f 0969da b6e3ff f6f8fa f6f8fa d8dee4 8c959f 24292f 0550ae cf222e 8250df 116329 953800 9a6700 6e7781 57606a cf222e 9a6700",
    "Solarized": "fdf6e3 586e75 268bd2 eee8d5 f5eedb f5eedb e6dfcb 93a1a1 586e75 268bd2 d33682 6c71c4 2aa198 cb4b16 b58900 93a1a1 657b83 dc322f b58900",
    "Latte": "eff1f5 4c4f69 dc8a78 ccd0da e6e9ef e6e9ef ccd0da 8c8fa1 4c4f69 1e66f5 d20f39 8839ef 179299 fe640b df8e1d 8c8fa1 6c6f85 d20f39 df8e1d",
    "Nature Dark": "191a1e e8e5df e85d68 2e3b52 21242b 191a1e 28292e 82838c c9c6be 9fb9e4 f17b82 c4a3dd 56c2b5 98c97f e6c078 8d919b a5abb8 f45b69 e6c078",
    "Tokyo Night": "1a1b26 c0caf5 7aa2f7 33467c 24283b 16161e 292e42 565f89 a9b1d6 7aa2f7 f7768e bb9af7 7dcfff 9ece6a e0af68 636da6 89ddff f7768e e0af68",
    "Mocha": "1e1e2e cdd6f4 f5e0dc 45475a 2a2b3c 181825 313244 6c7086 bac2de 89b4fa f38ba8 cba6f7 94e2d5 a6e3a1 f9e2af 7f849c 9399b2 f38ba8 fab387",
    "Nord Polar": "2e3440 eceff4 88c0d0 434c5e 3b4252 272c36 3b4252 616e88 d8dee9 81a1c1 bf616a b48ead 88c0d0 a3be8c ebcb8b 7b88a1 d8dee9 bf616a ebcb8b",
}
LIGHT = tuple(THEMES)[:4]
DARK = tuple(THEMES)[4:]


def colors(name):
    t = SimpleNamespace(**dict(zip(FIELDS, ("#" + c for c in THEMES[name].split()), strict=True)))
    t.dark = name in DARK
    chrome = (
        "bar side preview canvas edge fg secondary muted hover selected control outline "
        "accent red green purple blue pdf"
    ).split()
    values = (
        "1e1e1e 202023 1f2022 222326 3a3a3d fafafa cfcfd1 98989e 303033 39393b 2b2b2c 47474a "
        "da3946 ff727b 64c5ad c5a6ee 83a5cd da8c7a"
        if t.dark
        else "ffffff f4f2ef f9f9f8 e8e7e4 dedddd 161719 414145 78787d eae9e7 e2e0de f6f6f6 dddddd "
        "c82734 bf1e2a 117c67 7946ac 5384bb db6657"
    )
    vars(t).update(zip(chrome, ("#" + c for c in values.split()), strict=True))
    return t


def font(size=13, weight=400, face="Segoe UI"):
    f = QFont(face)
    f.setFamilies([face, "Microsoft YaHei UI", "Yu Gothic UI", "Malgun Gothic"])
    f.setPixelSize(round(size))
    f.setWeight(QFont.Weight(weight))
    f.setHintingPreference(QFont.PreferNoHinting)
    return f


def tint(value, alpha=255):
    c = QColor(value)
    c.setAlpha(alpha)
    return c


def icon_type(path):
    return {
        ".pdf": "pdf",
        ".bib": "books",
        ".png": "photo",
        ".jpeg": "photo",
        ".jpg": "photo",
        ".svg": "photo",
        ".tiff": "photo",
        ".bmp": "photo",
        ".webp": "photo",
    }.get(path.suffix.lower(), "doc")


def glyph(p, name, color, x, y, size=16):
    """Draw line icons with round strokes instead of relying on a platform symbol font."""
    if not name:
        return
    p.save()
    p.setRenderHint(QPainter.Antialiasing)
    p.translate(x, y)
    p.scale(size / 20, size / 20)
    c = QColor(color)
    p.setPen(QPen(c, 1.55, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin))
    p.setBrush(Qt.NoBrush)

    def line(*coords):
        p.drawPolyline(QPolygonF([QPointF(i, j) for i, j in zip(coords[::2], coords[1::2])]))

    def rect(x, y, w, h, radius=1.3):
        p.drawRoundedRect(QRectF(x, y, w, h), radius, radius)

    def circle(x, y, r):
        p.drawEllipse(QPointF(x, y), r, r)

    if name in ("doc", "new", "main"):
        path = QPainterPath()
        path.moveTo(4, 3)
        path.quadTo(4, 2, 5, 2)
        for xy in [(11, 2), (16, 7), (16, 17), (15, 18), (5, 18), (4, 17)]:
            path.lineTo(*xy)
        path.closeSubpath()
        if name == "main":
            p.setBrush(c)
        p.drawPath(path)
        if name == "main":
            p.setPen(QPen(QColor(0, 0, 0, 155), 1.15))
        line(10.7, 2.3, 10.7, 7.3, 15.7, 7.3)
        if name == "new":
            p.setBrush(c)
            circle(5, 14, 4.5)
            p.setPen(QPen(QColor("white"), 1.15))
            line(5, 11.5, 5, 16.5)
            line(2.5, 14, 7.5, 14)
        else:
            line(7, 11, 13, 11)
            line(7, 14, 11, 14)
    elif name == "books":
        rect(1, 4, 4, 14, 0.7)
        rect(7, 2, 4, 16, 0.7)
        line(2, 8, 4, 8)
        line(8, 14, 10, 14)
        p.rotate(-8)
        rect(12.5, 5, 3.5, 14, 0.6)
    elif name == "pdf":
        rect(3, 2, 14, 16)
        p.setPen(QPen(c, 1.1))
        line(5.5, 9, 7.3, 5, 9, 9)
        line(6, 8, 8, 8)
        line(11, 6, 14, 6)
        line(11, 8.5, 14, 8.5)
        line(5.7, 15, 5.7, 12, 14.3, 12, 14.3, 15, 11, 13.2, 9, 14.4)
    elif name in ("folder", "photo"):
        if name == "folder":
            line(2, 6, 2, 4, 7, 4, 9, 6, 17, 6, 18, 7, 18, 16, 2, 16, 2, 6)
            line(2, 8, 14, 8)
        else:
            rect(2, 6, 16, 12, 2)
            line(5, 3.5, 15, 3.5)
            line(7, 1, 13, 1)
            line(3, 15, 7, 12, 10, 14, 13, 10, 17, 14)
            circle(7, 9, 0.8)
    elif name == "sidebar":
        rect(2, 3.5, 16, 13, 2)
        line(8, 4, 8, 16)
        for row in (7, 10, 13):
            line(4.5, row, 5.5, row)
    elif name == "chip":
        rect(4, 4, 12, 12)
        rect(7, 7, 6, 6, 0.2)
        for _ in range(4):
            for i in (6, 10, 14):
                line(i, 1.8, i, 3.8)
            p.translate(20, 0)
            p.rotate(90)
    elif name in ("format", "review", "inspect", "outline"):
        for i, yy in enumerate((4, 10, 16)):
            if name == "format":
                line(2, yy, 18 if i != 1 else 12, yy)
            elif name == "review" and i:
                line(2 if i == 2 else 11, yy, 18, yy)
            else:
                circle(5, yy + 1 if name == "review" else yy, 3.6 if name == "review" else 2)
                line(11, yy, 18 if i != 1 else 16, yy)
        if name == "review":
            line(3.4, 5.3, 4.6, 6.5, 7, 3.5)
    elif name in ("refresh", "history", "back"):
        if name == "back":
            line(6, 3, 2, 7, 6, 11)
            line(2, 7, 13, 7)
            p.drawArc(QRectF(9, 7, 8, 9), 90 * 16, -180 * 16)
            line(13, 16, 9, 16)
        elif name == "refresh":
            p.drawArc(QRectF(3, 4, 14, 14), 0, -270 * 16)
            line(9, 1, 12, 4, 9, 7)
        else:
            p.drawArc(QRectF(3, 2.5, 15, 15), 180 * 16, -320 * 16)
            line(0, 8, 3, 11, 6, 8)
            line(10, 5, 10, 10, 13, 13)
    elif name in ("left", "right", "down", "up"):
        p.translate(10, 10)
        p.rotate({"left": 180, "right": 0, "down": 90, "up": 270}[name])
        line(-2.5, -5, 2.5, 0, -2.5, 5)
    elif name in ("close", "plus", "minus"):
        if name == "close":
            p.translate(10, 10)
            p.rotate(45)
            p.translate(-10, -10)
        line(3, 10, 17, 10)
        if name != "minus":
            line(10, 3, 10, 17)
    elif name in ("find", "zoomIn", "zoomOut"):
        circle(8, 8, 6)
        line(12.5, 12.5, 18, 18)
        if name != "find":
            line(5, 8, 11, 8)
        if name == "zoomIn":
            line(8, 5, 8, 11)
    elif name == "fit":
        line(3, 4, 17, 4)
        line(5, 2, 3, 4, 5, 6)
        line(15, 2, 17, 4, 15, 6)
        line(8, 8, 8, 17, 2, 17, 8, 8)
        line(12, 8, 12, 17, 18, 17, 12, 8)
    elif name == "globe":
        circle(10, 10, 8)
        p.drawEllipse(QRectF(6.5, 2, 7, 16))
        line(2, 10, 18, 10)
        line(4, 5, 16, 5)
        line(4, 15, 16, 15)
    elif name == "bulb":
        p.drawArc(QRectF(4, 1.5, 12, 12), -40 * 16, 260 * 16)
        line(5.5, 11.5, 7.5, 15, 12.5, 15, 14.5, 11.5)
        line(8.5, 18, 11.5, 18)
    elif name == "half":
        circle(10, 10, 7.4)
        p.setBrush(c)
        p.drawPie(QRectF(2.6, 2.6, 14.8, 14.8), 90 * 16, 180 * 16)
    elif name == "sum":
        p.setFont(font(19, 700, "Cambria"))
        p.drawText(QRectF(0, -1, 20, 21), Qt.AlignCenter, "Σ")
    elif name in ("play", "stop"):
        p.setBrush(c)
        if name == "stop":
            rect(4, 4, 12, 12, 2)
        else:
            p.drawPolygon(QPolygonF([QPointF(5, 3), QPointF(16, 10), QPointF(5, 17)]))
    elif name in ("link", "linkPlus"):
        p.translate(10, 10)
        p.rotate(-45)
        rect(-10, -3.5, 9, 7, 3.4)
        rect(1, -3.5, 9, 7, 3.4)
        line(-4, 0, 4, 0)
        if name == "linkPlus":
            p.rotate(45)
            line(3, 6, 9, 6)
            line(6, 3, 6, 9)
    p.restore()


@lru_cache(maxsize=150)
def symbol(name, color, size=16):
    px = QPixmap(size * 3, size * 3)
    px.fill(Qt.transparent)
    p = QPainter(px)
    p.scale(3, 3)
    glyph(p, name, color, 0, 0, size)
    p.end()
    px.setDevicePixelRatio(3)
    return QIcon(px)


class Elide(QLabel):
    def __init__(self, text="", alignment=Qt.AlignLeft):
        super().__init__(text)
        self.setTextFormat(Qt.PlainText)
        self.setAlignment(alignment | Qt.AlignVCenter)
        self.setMinimumWidth(0)

    def minimumSizeHint(self):
        return QSize(0, super().minimumSizeHint().height())

    def sizeHint(self):
        return QSize(
            self.fontMetrics().horizontalAdvance(self.text()) + 3, self.fontMetrics().height() + 1
        )

    def setText(self, text):
        super().setText(text)
        self.updateGeometry()

    def paintEvent(self, event):
        p = QPainter(self)
        p.setPen(self.palette().windowText().color())
        short = self.fontMetrics().elidedText(self.text(), Qt.ElideMiddle, self.width())
        p.drawText(self.rect(), self.alignment(), short)


class Tool(QPushButton):
    def __init__(self, name, callback, width=32, height=26, size=16):
        super().__init__()
        self.glyph = name
        self.glyph_size = size
        self.setObjectName("tool")
        self.setFixedSize(width, height)
        self.setAutoDefault(False)
        self.setCursor(Qt.PointingHandCursor)
        self.clicked.connect(lambda _=False: callback())

    def setToolTip(self, text):
        super().setToolTip(text)
        self.setAccessibleName(text)

    def recolor(self, t, color=None):
        self.setIcon(symbol(self.glyph, color or t.secondary, self.glyph_size))
        self.setIconSize(QSize(self.glyph_size, self.glyph_size))


ENGINES = dict(
    pdflatex="pdfLaTeX", xelatex="XeLaTeX", lualatex="LuaLaTeX", latexmk="latexmk", tectonic="Tectonic"
)


class Capsule(QComboBox):
    def __init__(self, owner, kind):
        super().__init__()
        self.owner = owner
        self.kind = kind
        self.setFixedHeight(26)
        self.setCursor(Qt.PointingHandCursor)
        self.currentIndexChanged.connect(self.readjust)
        self.compact = False
        self.setFocusPolicy(Qt.StrongFocus)

    def display(self):
        value = self.currentText() or self.placeholderText()
        return ENGINES.get(value, value) if self.kind == "chip" else value

    def readjust(self, *_):
        theme = self.kind == "theme"
        width = QFontMetrics(font(12, 600)).horizontalAdvance(self.display()) + 46
        limit = {"doc": 172, "chip": 112, "theme": 140}[self.kind]
        self.setFixedWidth((38 if theme else 76) if self.compact else max(82, min(limit, width)))
        self.update()

    def paintEvent(self, event):
        t = self.owner.t
        p = QPainter(self)
        p.setRenderHint(QPainter.Antialiasing)
        p.setBrush(QColor(t.hover if self.underMouse() else t.control))
        p.setPen(QColor(t.accent if self.hasFocus() else t.outline))
        radius = 13 if self.kind == "theme" else 8
        p.drawRoundedRect(QRectF(self.rect()).adjusted(0.5, 0.5, -0.5, -0.5), radius, radius)
        if self.kind == "theme":
            p.setBrush(QColor(t.bg))
            p.setPen(QColor(t.muted))
            p.drawEllipse(QRectF(8, 6.5, 13, 13))
            p.setBrush(QColor(t.section))
            p.setPen(Qt.NoPen)
            p.drawPie(QRectF(8, 6.5, 13, 13), -90 * 16, 180 * 16)
        else:
            glyph(p, self.kind, t.muted, 8, 6, 14)
        p.setFont(font(12, 600))
        p.setPen(QColor(t.secondary))
        if self.width() > 41:
            p.drawText(
                QRect(25, 0, self.width() - 40, 26),
                Qt.AlignVCenter,
                p.fontMetrics().elidedText(self.display(), Qt.ElideMiddle, self.width() - 41),
            )
        glyph(p, "down", t.muted, self.width() - 15, 7, 12)

    def showPopup(self):
        if self.kind == "theme":
            self.owner.show_studio()
        else:
            self.view().setMinimumWidth(
                max(self.width(), min(460, self.view().sizeHintForColumn(0) + 36))
            )
            super().showPopup()

    def wheelEvent(self, event):
        if self.view().isVisible():
            super().wheelEvent(event)
        else:
            event.ignore()


def stylesheet(t, ui_face, ui_size, editor, size):
    return f"""
    QMainWindow,QDialog,QWidget#body,QWidget#bar,QWidget#footer,QWidget#popup {{
        background:{t.bar}; color:{t.fg};
    }}
    QWidget {{color:{t.fg}; selection-background-color:{t.selection};selection-color:{t.text}}}
    QLabel,QCheckBox,QPushButton,QMenu,QComboBox,QTreeWidget,QListWidget,QLineEdit,
    QAbstractItemView,QTabBar,QSpinBox,QDoubleSpinBox {{
        font-family:'{ui_face}';font-size:{ui_size}px;
    }}
    QWidget#bar {{border-bottom:1px solid {t.edge}}}
    QWidget#footer,QWidget#sideFooter {{border-top:1px solid {t.edge}}}
    QWidget#sidebar,QWidget#rail,QWidget#sideFooter {{background:{t.side}}}
    QWidget#previewHead {{background:{t.preview};border-bottom:1px solid {t.edge}}}
    QWidget#editorHead {{background:{t.bg};border-bottom:1px solid {t.edge}}}
    QWidget#editorEmpty,QWidget#editorBody {{background:{t.bg}}}
    QWidget#previewEmpty,QScrollArea#pdf,QWidget#paperStack {{background:{t.canvas};border:0}}
    QWidget#line {{background:{t.edge}}}
    QWidget#redRule {{background:{t.accent}}}
    QWidget#popup {{border:1px solid {t.outline};border-radius:10px}}
    QSplitter::handle {{background:{t.edge}}}
    QSplitter::handle:horizontal {{width:1px}}
    QSplitter::handle:vertical {{height:1px}}
    QPlainTextEdit,QLineEdit,QListWidget,QAbstractItemView,QDoubleSpinBox {{
        background:{t.bg};color:{t.text};border:1px solid {t.edge};border-radius:6px;padding:5px;
    }}
    QLineEdit:focus,QDoubleSpinBox:focus {{border-color:{t.muted}}}
    QPlainTextEdit {{font-family:"{editor}";font-size:{size}px}}
    QPlainTextEdit#source {{border:0;border-radius:0;padding:0}}
    QPlainTextEdit#buildLog {{border:0;font-family:'Consolas';font-size:12px}}
    QTreeWidget#projectTree,QTreeWidget#outline {{
        padding:0;background:{t.side};border:0;outline:0;
    }}
    QTreeWidget#projectTree::branch {{background:{t.side};image:none;border:none}}
    QTreeWidget#projectTree::item,QTreeWidget#outline::item {{border:none;padding:0;background:transparent}}
    QTabWidget::pane {{border:0}}
    QTabBar::tab {{padding:6px 13px;background:transparent;color:{t.secondary};border-bottom:2px solid transparent}}
    QTabBar::tab:selected {{color:{t.fg};border-bottom-color:{t.accent}}}
    QTabBar::tab:hover {{background:{t.hover}}}
    QTabBar QToolButton {{background:{t.bar};border:none;color:{t.fg};width:17px}}
    QPushButton,QComboBox {{
        background:{t.control};color:{t.fg};border:1px solid {t.outline};border-radius:7px;padding:4px 10px;
    }}
    QPushButton#tool,QPushButton#online,QPushButton#desk,QPushButton#heading,QPushButton#plain {{
        background:transparent;border:none;padding:0;color:{t.secondary};font-weight:600;
    }}
    QPushButton#desk {{text-align:left;padding-left:5px;font-size:{max(11, ui_size-1)}px}}
    QPushButton#heading {{text-align:left;font-size:10px;font-weight:700;padding-left:3px}}
    QPushButton#online {{font-size:11px;font-weight:600}}
    QPushButton#aux {{font-size:11px;font-weight:600;color:{t.muted};padding:0 5px;border-radius:6px}}
    QPushButton#link {{padding:0;background:{t.bar};border:1px solid {t.edge};border-radius:7px}}
    QPushButton:hover,QComboBox:hover,QPushButton#tool:hover,QPushButton#desk:hover,
    QPushButton#heading:hover,QPushButton#online:hover,QPushButton#plain:hover,
    QPushButton#link:hover,QMenu::item:selected,QListWidget::item:hover {{background:{t.hover}}}
    QPushButton:pressed,QPushButton#tool:pressed,QPushButton#desk:pressed,
    QPushButton#plain:checked,QPushButton#heading:pressed {{background:{t.selected}}}
    QPushButton:focus,QPushButton#tool:focus {{border:1px solid {t.muted}}}
    QPushButton:disabled,QComboBox:disabled,QPushButton#tool:disabled {{color:{t.muted}}}
    QPushButton#compile,QPushButton#primary {{
        background:qlineargradient(x1:0,y1:0,x2:0,y2:1,stop:0 #be2028,stop:1 #99171e);
        color:white;border:1px solid #ce4147;border-radius:8px;font-size:13px;font-weight:700;padding:0 7px;
    }}
    QPushButton#compile:hover,QPushButton#primary:hover {{background:#cc2832}}
    QPushButton#compile:pressed,QPushButton#primary:pressed {{background:#8e1019}}
    QMenu {{background:{t.bar};padding:5px;border:1px solid {t.outline};border-radius:8px}}
    QMenu::item {{padding:5px 26px 5px 25px;border-radius:4px;color:{t.fg}}}
    QMenu::separator {{height:1px;background:{t.edge};margin:4px}}
    QMenu::item:disabled {{color:{t.muted}}}
    QComboBox QAbstractItemView {{background:{t.bar};outline:0;selection-background-color:{t.selected};
        selection-color:{t.fg};border:1px solid {t.outline};padding:3px}}
    QComboBox QAbstractItemView::item,QListWidget::item {{padding:5px;border-radius:4px}}
    QScrollBar:horizontal,QScrollBar:vertical {{background:transparent;border:none;margin:0}}
    QScrollBar:vertical {{width:8px}}
    QScrollBar:horizontal {{height:8px}}
    QScrollBar::handle:vertical,QScrollBar::handle:horizontal {{
        background:rgba(136,136,140,108);border-radius:3px;margin:1px;min-height:26px;min-width:26px;
    }}
    QScrollBar::handle:vertical:hover,QScrollBar::handle:horizontal:hover {{background:{t.muted}}}
    QScrollBar::add-line,QScrollBar::sub-line {{height:0;width:0;border:0}}
    QScrollBar::add-page,QScrollBar::sub-page {{background:transparent}}
    QToolTip {{background:{t.bar};color:{t.fg};border:1px solid {t.outline};padding:4px}}
    """
