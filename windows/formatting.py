"""Selection-aware sentence breaks. Scan the full source for TeX context."""
import re

TOKENS = re.compile(
    r"\\(?:verb\*?|lstinline)(?![a-zA-Z])(?:\[[^\]\r\n]*\])?([^\sA-Za-z*])[^\r\n]*?\1"
    r"|\\(?:begin|end)\s*\{([^{}\r\n]+)\}|\\(?:[a-zA-Z@]+|[^\r\n])|%[^\r\n]*|\$\$?"
    r"""|\r\n|[\r\n{}]|[.。．]+[”’」』】）》）)"'»]*[ \t]*"""
)
PROTECTED = set("""
    math displaymath equation align alignat aligned alignedat multline gather gathered flalign eqnarray
    split array cases matrix pmatrix bmatrix Bmatrix vmatrix Vmatrix subequations
    verbatim Verbatim lstlisting minted comment filecontents tikzpicture pgfpicture picture
    tabular tabularx longtable tabulary tblr longtblr thebibliography algorithm algorithmic
""".split())
ABBREVIATIONS = set("""
    e.g i.e cf vs viz fig figs eq eqs ref refs sec secs ch chap tab tabs alg algs approx
    no nos vol vols p pp dr mr mrs ms prof jr sr st dept ed eds rev incl resp esp eg ie
    z.b d.h abb bzw usw
""".split())


def abbreviation(text, pos, start):
    word = re.search(r"[a-zA-Z.]+$", text[max(start, pos - 24):pos])
    if not word:
        return pos - start <= 24 and text[start:pos].strip().isnumeric()
    token = word[0]
    if token.lower() == "al":
        return text[max(start, pos-5):pos].lower() in ("et al", "et~al")
    return (token.lower() in ABBREVIATIONS or (len(token) == 1 and token.isupper())
            or ("." in token and all(len(s) == 1 and s.isupper() for s in token.split("."))))


def edits(text, start=0, end=None):
    """Return non-overlapping (start, end, replacement) edits in Python string offsets."""
    if end is None:
        end = len(text)
    changes = []
    newline = "\r\n" if "\r\n" in text else ("\r" if "\r" in text and "\n" not in text else "\n")
    group = line = 0
    preamble = False
    math = env = None
    for match in TOKENS.finditer(text):
        token = match[0]
        pos, after = match.span()
        if pos >= end:
            break
        if token in ("\r", "\n", "\r\n"):
            line = after
        elif env:
            if token.startswith(r"\end") and match[2] == env:
                env = None
        elif math:
            if token == math:
                math = None
        elif token in ("$", "$$", r"\(", r"\["):
            math = {r"\(": r"\)", r"\[": r"\]"}.get(token, token)
        elif token == "{":
            group += 1
        elif token == "}":
            group = max(0, group-1)
        elif group:
            continue
        elif token == r"\documentclass":
            preamble = True
        elif match[2]:
            if match[2] == "document":
                preamble = token.startswith(r"\end")
            elif token.startswith(r"\begin") and match[2].rstrip("*") in PROTECTED:
                env = match[2]
        elif not preamble and token[0] in ".。．" and pos >= start and after < end:
            if len(token) > 1 and token[1] in ".。．":
                continue
            if text[after] in "\n\r%}]~\u2028\u2029":
                continue
            split = pos + len(token.rstrip(" \t"))
            if token[0] == "．" and pos and text[pos-1].isdigit() and text[after].isdigit() and after == pos+1:
                continue
            if token[0] == "." and (split == after or pos == line or abbreviation(text, pos, line)):
                continue
            indent = re.compile(r"[ \t]*").match(text, line)[0]
            changes.append((split, after, newline + indent))
    return changes
