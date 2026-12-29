"""Local equation preview. Rendering never uses the project's build or output folder."""
from functools import lru_cache
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

import services as svc


_ENV = r"(?:equation|align|gather|multline)\*?"
_SPANS = [
    re.compile(r"\\begin\{(" + _ENV + r")\}.*?\\end\{\1\}", re.S),
    re.compile(r"\\\[(.*?)\\\]", re.S),
    re.compile(r"(?<!\\)\$\$(.*?)\$\$", re.S),
    re.compile(r"\\\((.*?)\\\)", re.S),
    re.compile(r"(?<![\\$])\$(?!\$)((?:\\[^\n]|[^\\$\n])+?)\$(?!\$)"),
]
_DECLARATION = re.compile(
    r"(?m)(?:^|(?<=\}))[ \t]*\\(?:newcommand|renewcommand|providecommand|DeclareMathOperator|def)"
    r"\*?\s*(?:\{\s*(\\[A-Za-z@]+)\s*\}|(\\[A-Za-z@]+))\s*(?:(?:\[[^\]\r\n]*\]\s*){0,2}|(?:#[1-9]\s*)+)\{"
)
_COMMAND = re.compile(r"\\(?:[A-Za-z@]+|.)")


def locate(text, utf16_position=0, selection=""):
    if selection:
        text = selection.replace("\u2029", "\n").strip()
    pos = len(text.encode("utf-16-le")[:2 * utf16_position].decode("utf-16-le", "ignore"))
    # Preserve character offsets while excluding unescaped comments from matching.
    clean = re.sub(r"(?<!\\)%[^\n]*", lambda m: " " * len(m[0]), text)
    for i, pattern in enumerate(_SPANS):
        for m in pattern.finditer(clean):
            if (selection and m.span() == (0, len(text))) or (not selection and m.start() <= pos <= m.end()):
                value = (m[0] if i == 0 else m[1]).strip()
                if value:
                    return (value, i < 3), m.start(), m.end()
    if selection and text and "$" not in text:
        return (text, False), 0, len(text)
    return None


def equation_at(text, utf16_position=0, selection=""):
    result = locate(text, utf16_position, selection)
    return result[0] if result else None


def declarations(sources, body):
    definitions = {}
    for source in sources:
        preamble = re.sub(r"(?<!\\)%[^\n]*", "", source).partition(r"\begin{document}")[0]
        end = 0
        for m in _DECLARATION.finditer(preamble):
            if m.start() < end:
                continue
            depth, index = 1, m.end()
            while depth and index < len(preamble):
                c = preamble[index]
                if c == "\\":
                    index += 1
                elif c == "{":
                    depth += 1
                elif c == "}":
                    depth -= 1
                index += 1
            if not depth:
                end = index
                definitions[m[1] or m[2]] = preamble[m.start():end].strip()
    pending = _COMMAND.findall(body)
    used = set()
    while pending:
        name = pending.pop()
        if name in definitions and name not in used:
            used.add(name)
            pending.extend(_COMMAND.findall(definitions[name]))
    return "\n".join(v for k, v in definitions.items() if k in used)


def document(span, sources, dark, table=False):
    body, display = span
    macros = declarations(sources, body)
    if table:
        pass
    elif display and re.match(r"\\begin\{" + _ENV + r"\}", body):
        body = re.sub(r"\\(begin|end)\{(equation|align|gather|multline)\}", r"\\\1{\2*}", body)
    elif display:
        body = "\\[\n" + body + "\n\\]"
    else:
        body = r"$\displaystyle " + body + "$"
    options = "preview,border=6pt,varwidth=540pt" if display else "border=4pt"
    color = "ECEFF4" if dark else "1F2328"
    return "\n".join([
        "\\documentclass[" + options + "]{standalone}",
        r"\usepackage{amsmath,amssymb,amsfonts,mathtools,bm,xcolor}",
        r"\usepackage{array,booktabs,tabularx,graphicx}\IfFileExists{multirow.sty}{\usepackage{multirow}}{}" if table else "",
        macros, r"\begin{document}", r"\definecolor{fg}{HTML}{" + color + r"}\color{fg}",
        body, r"\end{document}",
    ])


@lru_cache(maxsize=32)
def render(source):
    compiler = next((path for name in ("pdflatex", "xelatex", "lualatex")
                     if (path := shutil.which(name + (".exe" if os.name == "nt" else "")))), None)
    if not compiler:
        raise RuntimeError("No TeX compiler found for equation preview.")
    with tempfile.TemporaryDirectory(prefix="LumenTex-eq-", dir=svc.data_dir("temp")) as folder:
        root = Path(folder)
        (root / "eq.tex").write_text(source, encoding="utf-8")
        proc = subprocess.run(
            [compiler, "-no-shell-escape", "-interaction=nonstopmode", "-halt-on-error", "eq.tex"],
            env=svc.tex_environment(openin_any="p", openout_any="p"),
            cwd=root, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            timeout=12, creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0),
        )
        pdf = root / "eq.pdf"
        if proc.returncode or not pdf.is_file():
            lines = proc.stdout.decode("utf8", "replace").splitlines()
            problem = next((line[2:122] for line in lines if line.startswith("! ")), "")
            if problem.startswith("Undefined control sequence"):
                problem = "Unknown command in equation preview."
            raise RuntimeError(problem or "Equation preview unavailable. Check the build log.")
        if pdf.stat().st_size > 4_000_000:
            raise ValueError("Equation preview unavailable. Check the build log.")
        return pdf.read_bytes()
