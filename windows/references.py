"""Resolve a hover against literal inputs and in-memory sources under the project root."""
import re
from pathlib import Path

REF = re.compile(r"(?<!\\)\\(?:ref|eqref|autoref|[cC]ref|[vV]ref|pageref)\*?[ \t]*\{([^{}\r\n]+)\}")
CMD = re.compile(r"\\(label|input|include|subfile|begin|end)\s*\{([^{}]+)\}")
GRAPHIC = re.compile(r"\\includegraphics\*?\s*(?:\[[^\]]*\]\s*)*\{([^{}]+)\}")
TABLE = re.compile(r"\\begin\{(tabular\*?|tabularx)\}.*?\\end\{\1\}", re.S)
IGNORED = re.compile(r"\\begin\{(verbatim\*?|lstlisting|minted|comment)\}.*?\\end\{\1\}|\\verb\*?([^\sA-Za-z]).*?\2|(?<!\\)%[^\n]*", re.S)


def directives(text):
    for m in CMD.finditer(text):
        i = m.start()
        while i and text[i-1] == "\\":
            i -= 1
        if (m.start()-i) % 2 == 0:
            yield m


def mask(text):
    return IGNORED.sub(lambda m: re.sub(r"[^\n]", " ", m[0]), text)


def locate(text, position):
    for m in REF.finditer(text):
        if m.start() <= position <= m.end():
            if mask(text)[m.start()] != "\\":
                return None
            keys = m[1].split(",")
            index = text[m.start(1):max(m.start(1), min(m.end(1), position))].count(",")
            key = keys[index].strip()
            return (key, m.start(), m.end()) if key else None
    return None


def hit(text, position):
    result = locate(text, position)
    return result[0] if result else None


def resolve(key, root, main, current, buffers):
    root = root.resolve()
    base = main.parent
    directories = [base]
    matches, sources, seen = [], [], set()
    budget = 16_000_000

    def paths(name, bases):
        name = name.strip().strip('"')
        if not name or "\\" in name or "#" in name or Path(name).anchor:
            return
        for folder in bases:
            p = (folder / name).resolve()
            if p.is_relative_to(root):
                yield p

    def visit(path):
        nonlocal budget
        if not path.resolve().is_relative_to(root) or path in seen:
            return
        seen.add(path)
        if len(seen) > 256 or budget < 1:
            raise ValueError("Reference scan limit reached.")
        if path in buffers:
            text = buffers[path]
        elif path.is_file() and path.stat().st_size <= budget:
            text = path.read_text(encoding="utf-8-sig", errors="replace")
        else:
            return
        budget -= len(text.encode())
        code = mask(text)
        if path == main or r"\label" in code:
            sources.append(text)
        for dirs in re.findall(r"\\graphicspath\s*\{((?:\s*\{[^{}]*\}\s*)+)\}", code):
            for name in re.findall(r"\{([^{}]+)\}", dirs):
                directories.extend(paths(name, [base]))
        for m in directives(code):
            cmd, value = m[1], m[2].strip()
            if cmd == "end" and value == "document":
                break
            if cmd == "label" and value == key:
                matches.append((path, code, m.start()))
            if cmd in ("include", "input", "subfile"):
                for f in paths(value, [base, path.parent]):
                    f = f if f.suffix else f.with_suffix(".tex")
                    if f.suffix.lower() in (".tex", ".ltx") and (f in buffers or f.is_file()):
                        visit(f)
                        break
    visit(main)
    visit(current)
    if len(matches) != 1:
        return ("message", "Duplicate label: %@" if matches else "Label not found: %@", key, [])
    file, code, offset = matches[0]
    location = f"{key} · {file.name}  L{code.count(chr(10), 0, offset) + 1}"
    stack = []
    for m in directives(code):
        if m[1] == "begin":
            stack.append((m[2], m.start()))
        elif m[1] == "end" and stack and stack[-1][0] == m[2]:
            name, start = stack.pop()
            if not start < offset < m.start() or m.end() - start > 64000:
                continue
            name = name.rstrip("*")
            body = re.sub(r"\\label\s*\{[^{}]+\}", "", code[start:m.end()])
            if name in ("figure","subfigure","wrapfigure"):
                image = GRAPHIC.search(body)
                if not image:
                    break
                types = (".pdf",".png",".jpg",".jpeg",".bmp",".gif",".tif",".tiff",".webp")
                for p in paths(image[1], directories + [file.parent]):
                    candidates = [p] if p.suffix.lower() in types else [Path(str(p) + ext) for ext in types]
                    for candidate in candidates:
                        if candidate.resolve().is_relative_to(root) and candidate.is_file() and candidate.stat().st_size < 64_000_000:
                            return "figure", candidate, location, []
                return "message", "Image not found in project: %@", image[1], []
            if name in ("table","subtable","tabular","tabularx"):
                table = TABLE.search(body)
                if table:
                    return "table", table[0], location, sources
                break
            if name in ("align","equation","gather","multline"):
                return "equation", body, location, sources
    snippet = code[code.rfind("\n", 0, offset)+1:].split("\n",1)[0]
    return "source", snippet[:320], location, []
