"""Internal PDF links and bibliography text fragments, in page points."""
import ctypes as ct
import re


def destination(document, index, width, height, x, y):
    import pypdfium2.raw as raw

    page = document[index]
    try:
        px, py = ct.c_double(), ct.c_double()
        if not raw.FPDF_DeviceToPage(page, 0, 0, width, height, 0, x, y, px, py):
            return None
        link = raw.FPDFLink_GetLinkAtPoint(page, px.value, py.value)
        if not link:
            return None
        dest = raw.FPDFLink_GetDest(document, link)
        if not dest:
            action = raw.FPDFLink_GetAction(link)
            if not action or raw.FPDFAction_GetType(action) != raw.PDFACTION_GOTO:
                return None
            dest = raw.FPDFAction_GetDest(document, action)
        if not dest:
            return None
        n = raw.FPDFDest_GetDestPageIndex(document, dest)
        if not 0 <= n < len(document):
            return None
        has_x, has_y, has_z = ct.c_int(), ct.c_int(), ct.c_int()
        x, y, zoom = ct.c_float(), ct.c_float(), ct.c_float()
        raw.FPDFDest_GetLocationInPage(dest, has_x, has_y, has_z, x, y, zoom)
        return n, x.value if has_x.value else None, y.value if has_y.value else None
    finally:
        page.close()


_START = re.compile(r"^(?:\[[^\]]{1,60}\]|\(\d+\)|\d+[.)](?:\s|$))")


def _entry(parts, x, y):
    lines = []
    for rect, text in parts:
        l, b, r, t = rect
        text = text.strip()
        if not text or t <= b or r <= l:
            continue
        if lines:
            (a, low, end, high), prev = lines[-1]
            if (abs(b + t - low - high) < (high - low) * 0.9
                    and l >= a and l - end < 12 and not _START.match(text)):
                lines[-1] = ((a, min(b, low), max(r, end), max(t, high)), prev + " " + text)
                continue
        lines.append((rect, text))
    scores = []
    for i, ((l, b, r, t), _) in enumerate(lines):
        dy = y - (b + t) / 2
        if -2 <= dy < max(32, (t - b) * 3) and l - 48 <= x <= r + 3:
            scores.append((max(0, dy) + abs(l - x) * 0.32, i))
    if not scores:
        return []
    _, i = min(scores)
    first, text = lines[i]
    result = [first]
    for rect, name in lines[i + 1:]:
        indent = rect[0] - first[0]
        gap = (result[-1][1] + result[-1][3] - rect[1] - rect[3]) / 2
        if (not 0 < gap < max(17, (first[3] - first[1]) * 1.92) or not -2 <= indent <= 55
                or (indent < 4 and (_START.match(name) or not _START.match(text)))):
            break
        result.append(rect)
    return result


def target(document, index, x, y):
    """Convert PDF coordinates to top-left page coordinates, accounting for rotation."""
    import pypdfium2.raw as raw

    page = document[index]
    try:
        width, height = page.get_size()

        def point(px, py):
            a, b = ct.c_int(), ct.c_int()
            raw.FPDF_PageToDevice(page, 0, 0, round(width*8), round(height*8), 0, px, py, a, b)
            return a.value/8, b.value/8

        if y is None:
            return (0, 0), []
        if x is None:
            x = page.get_bbox()[0]
        text = page.get_textpage()
        try:
            rects = [text.get_rect(i) for i in range(text.count_rects())]
            parts = ((rect, text.get_text_bounded(*rect)) for rect in rects
                     if y + 8 >= rect[1] and rect[3] >= y - 360)
            lines = []
            for l, b, r, t in _entry(parts, x, y):
                x1, y1 = point(l, b)
                x2, y2 = point(r, t)
                lines.append((min(x1,x2), min(y1,y2), abs(x2-x1), abs(y2-y1)))
            return point(x, y), lines
        finally:
            text.close()
    finally:
        page.close()
