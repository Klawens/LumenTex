"""Local build, history and network operations. No Qt on worker threads."""

import difflib
import hashlib
import http.client
import json
import os
from pathlib import Path
import re
import shutil
import ssl
import subprocess as sp
import tempfile
import time
import urllib.request
import uuid
import zipfile

VERSION = "3.0.0"
BASE = Path(__file__).resolve().parent
REPO = "https://github.com/Klawens/LumenTex"
HOST = "hk.wwszxc.tax"
PIN = "87733ccce51f68905fa236febb176f5d87a0947e8cd49af6a8c77d95bb8634fd"
DATA = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "LumenTex"
SOURCES = {".tex", ".bib", ".cls", ".sty", ".bst", ".txt", ".md", ".ltx", ".tikz", ".csv", ".py"}
AUX = {
    ".aux",
    ".log",
    ".bbl",
    ".blg",
    ".bcf",
    ".out",
    ".toc",
    ".fls",
    ".fdb_latexmk",
    ".synctex.gz",
    ".run.xml",
}
ENGINES = ["pdflatex", "xelatex", "lualatex", "latexmk", "tectonic"]
NO_WINDOW = getattr(sp, "CREATE_NO_WINDOW", 0)


def atomic(path, payload):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(payload)
    try:
        os.replace(f.name, path)
    finally:
        Path(f.name).unlink(missing_ok=True)


def walk(root):
    for folder, dirs, files in os.walk(root):
        d = Path(folder)
        dirs[:] = [
            s
            for s in dirs
            if not s.startswith(".")
            and not (d / s).is_symlink()
            and not (d / s).is_junction()
            and (d / s) != DATA
        ]
        for name in files:
            p = d / name
            if (
                not name.startswith(".")
                and not p.is_symlink()
                and not any(name.endswith(x) for x in AUX)
            ):
                yield p


def project_id(root):
    return hashlib.sha256(str(root).casefold().encode()).hexdigest()[:24]


def decode(path):
    return path.read_bytes().decode("utf-8-sig").replace("\r\n", "\n")


def detect(root, paths):
    tex = [p for p in paths if p.suffix.lower() == ".tex"]
    tex.sort(key=lambda p: (len(p.parts), p.name.lower() != "main.tex", p.name))
    main, text = None, ""
    for path in tex:
        try:
            source = re.sub(r"(?m)(?<!\\)%.*", "", decode(path))
        except (OSError, UnicodeError):
            continue
        if not main or r"\documentclass" in source:
            main, text = path, source
        if r"\documentclass" in source:
            break

    def role(pattern, suffix, fallback):
        for name in re.findall(pattern, text):
            for prefix in [main.parent, root] if main else [root]:
                target = (prefix / name.split(",")[0]).resolve()
                if suffix and target.suffix != suffix:
                    target = target.with_suffix(suffix)
                if target.is_relative_to(root) and target.exists():
                    return target
        return next((p for p in paths if fallback(p)), None)

    ref = role(
        r"\\(?:bibliography|addbibresource)(?:\[.*?\])?\{([^}]+)", ".bib", lambda p: p.suffix == ".bib"
    )
    fig = role(r"\\(?:graphicspath\{\{|includegraphics(?:\[.*?\])?\{)([^}]+?)/", "", lambda p: False)
    if not fig:
        fig = next(
            (p.parent for p in paths if p.parent.name.lower() in {"figures", "figs", "fig", "images"}),
            None,
        )
    return dict(MAIN=main, REF=ref, FIG=fig)


def history(root):
    d = DATA / "history" / project_id(root)
    d.mkdir(exist_ok=True, parents=True)
    return d


def snapshot(root, title):
    path = history(root) / (time.strftime("%Y%m%d-%H%M%S-") + uuid.uuid4().hex[:5] + ".zip")
    with zipfile.ZipFile(path.with_suffix(".tmp"), "w", zipfile.ZIP_DEFLATED) as z:
        z.comment = title.encode()[:500]
        for f in walk(root):
            z.write(f, f.relative_to(root).as_posix())
    path.with_suffix(".tmp").replace(path)
    return path


def diff(root, revision):
    result = []
    with zipfile.ZipFile(revision) as z:
        live = {p.relative_to(root).as_posix(): p for p in walk(root) if p.suffix in SOURCES}
        for name in sorted(set(live) | {n for n in z.namelist() if Path(n).suffix in SOURCES}):
            before = z.read(name).decode("utf-8-sig", "replace") if name in z.namelist() else ""
            after = decode(live[name]) if name in live else ""
            result.extend(
                difflib.unified_diff(before.splitlines(), after.splitlines(), name, name, lineterm="")
            )
    return "\n".join(result)


def compile_project(root, main, engine, overrides, stop, log):
    stage = DATA / "builds" / project_id(root) / uuid.uuid4().hex
    stage.mkdir(parents=True)
    for path in walk(root):
        if stop.is_set():
            raise InterruptedError()
        if path == main.with_suffix(".pdf"):
            continue
        target = stage / path.relative_to(root)
        target.parent.mkdir(parents=True, exist_ok=True)
        if path in overrides:
            target.write_text(overrides[path], encoding="utf-8")
        else:
            shutil.copyfile(path, target)
    source = stage / main.relative_to(root)

    def run(tool, *args):
        exe = shutil.which(tool + ".exe")
        if not exe or Path(exe).resolve().is_relative_to(root):
            raise RuntimeError(tool + " not found in PATH")
        with sp.Popen(
            [exe, *args],
            cwd=source.parent,
            stdout=sp.PIPE,
            stderr=sp.STDOUT,
            stdin=sp.DEVNULL,
            creationflags=NO_WINDOW,
        ) as process:
            while True:
                try:
                    out = process.communicate(timeout=0.3)[0]
                    break
                except sp.TimeoutExpired:
                    if stop.is_set():
                        process.kill()
                        raise InterruptedError()
            log(out.decode("utf-8", "replace")[-100000:])
            return process.returncode == 0

    args = [
        "-synctex=1",
        "-file-line-error",
        "-interaction=nonstopmode",
        "-halt-on-error",
        "-no-shell-escape",
        "./" + main.name,
    ]
    if engine == "tectonic":
        success = run(engine, "--untrusted", "--synctex", "./" + main.name)
    elif engine == "latexmk":
        success = run(engine, "-norc", "-pdf", *args)
    else:
        success = run(engine, *args)
        aux = source.with_suffix(".aux")
        if success and source.with_suffix(".bcf").is_file():
            success = run("biber", "./" + source.stem)
        elif success and aux.exists() and b"\\bibdata" in aux.read_bytes():
            success = run("bibtex", "./" + source.stem)
        if success:
            success = run(engine, *args) and run(engine, *args)
    pdf = source.with_suffix(".pdf")
    if stop.is_set() or not success or not pdf.is_file() or not pdf.read_bytes().startswith(b"%PDF"):
        raise RuntimeError("Build failed — see build log")
    if not overrides:
        atomic(main.with_suffix(".pdf"), pdf.read_bytes())
    return stage, pdf


def _pinned_json(path, body=None, limit=8192):
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname = False
    ctx.verify_mode = ssl.CERT_NONE  # Exact DER pin checked BEFORE sending any HTTP request.
    ctx.minimum_version = ssl.TLSVersion.TLSv1_2
    conn = http.client.HTTPSConnection(HOST, 33875, timeout=10, context=ctx)
    try:
        conn.connect()
        if hashlib.sha256(conn.sock.getpeercert(True)).hexdigest() != PIN:
            raise ValueError("Certificate mismatch")
        conn.request("POST" if body is not None else "GET", path,
                     json.dumps(body) if body is not None else None,
                     {"Content-Type": "application/json"})
        response = conn.getresponse()
        if response.status != 200:
            raise ValueError(str(response.status))
        data = response.read(limit + 1)
        if len(data) > limit:
            raise ValueError()
        return json.loads(data)
    finally:
        conn.close()


BOARD = "/v1/requests"


def feature_page(history, before=0):
    kind = "history" if history else "open"
    page = _pinned_json(f"{BOARD}/{kind}/{int(before)}", limit=160000)
    if not isinstance(page.get("more"), bool) or not isinstance(page.get("items"), list):
        raise ValueError()
    for item in page["items"]:
        if (not isinstance(item["id"], int) or not isinstance(item["message"], str)
                or not (item["version"] is None or isinstance(item["version"], str))):
            raise ValueError()
    return page


def submit_feature(message, nonce):
    data = _pinned_json(BOARD, {"message": message, "nonce": nonce})
    if not isinstance(data["id"], int) or data["id"] < 1:
        raise ValueError()
    return data["id"]


def pulse(session):
    stats = _pinned_json("/v1/online", dict(session=session, version=VERSION))
    groups = stats["versions"]
    if (
        len(groups) > 128
        or any(
            not re.fullmatch(r"\d{1,4}(?:\.\d{1,4}){2}", k) or not isinstance(n, int) or n < 1
            for k, n in groups.items()
        )
        or sum(groups.values()) != stats["total"]
        or not 0 <= stats["total"] <= 50000
    ):
        raise ValueError()
    return groups


def latest():
    with urllib.request.urlopen(
        "https://api.github.com/repos/Klawens/LumenTex/releases/latest", timeout=12
    ) as r:
        meta = json.loads(r.read(2000000))
    tag = meta["tag_name"]
    if meta["draft"] or meta["prerelease"] or not re.fullmatch(r"v\d+\.\d+\.\d+", tag):
        return
    if tuple(map(int, tag[1:].split("."))) <= tuple(map(int, VERSION.split("."))):
        return
    name = f"LumenTex-{tag[1:]}-Windows-x64.zip"
    asset = next(
        (
            a
            for a in meta["assets"]
            if a["name"] == name
            and a["browser_download_url"] == f"{REPO}/releases/download/{tag}/{name}"
        ),
        None,
    )
    return tag, asset


def download(asset):
    with urllib.request.urlopen(asset["browser_download_url"], timeout=60) as r:
        body = r.read(150_000_000)
    if len(body) != asset["size"] or asset.get("digest") != "sha256:" + hashlib.sha256(body).hexdigest():
        raise ValueError("Checksum mismatch")
    folder = Path(tempfile.mkdtemp(prefix="LumenTex-update-"))
    atomic(folder / asset["name"], body)
    os.startfile(folder)


THREAD_IN_USE = "This conversation is in use. Nothing was sent. Retry when it is free or send in a new branch with the same context."


class WriterConflict(RuntimeError):
    def __init__(self):
        super().__init__(THREAD_IN_USE)


def open_codex_thread(rpc, options, thread, branch, stop):
    if not thread:
        return rpc("thread/start", options)
    if branch:
        return rpc("thread/fork", options)
    info = rpc("thread/read", {"threadId": thread, "includeTurns": False})["thread"]
    if info["id"] != thread:
        raise RuntimeError("Unexpected conversation")
    if info.get("status", {}).get("type") == "active":
        raise WriterConflict()
    # Retry only rejected resumes. Never replay a turn containing source text.
    for delay in (0, 0.35, 1.75):
        if stop.wait(delay):
            raise InterruptedError("Codex stopped")
        try:
            return rpc("thread/resume", options)
        except WriterConflict:
            continue
    raise WriterConflict()


def effort_options(models, model=None):
    selected = next((m for m in models if model and m.get("model") == model), None)
    if selected is None and not model:
        selected = next((m for m in models if m.get("isDefault")), None)
    return [item["reasoningEffort"] for item in (selected or {}).get("supportedReasoningEfforts", [])
            if isinstance(item.get("reasoningEffort"), str) and item["reasoningEffort"]]


def codex(thread, branch, prompt, stop, emit, process_ref, *, session=None, effort=None, levels_only=False):
    exe = shutil.which("codex.exe")
    if not exe:
        alt = list(
            (Path(os.environ["APPDATA"]) / "npm/node_modules/@openai").glob("**/bin/**/codex.exe")
        )
        alt += list(
            (Path(os.environ["APPDATA"]) / "npm/node_modules/@openai").glob("**/codex/codex.exe")
        )
        if not alt:
            raise FileNotFoundError("Install Codex CLI (codex.exe) and sign in first.")
        exe = str(alt[0])
    args = [
        exe,
        "app-server",
        "--listen",
        "stdio://",
        "--disable",
        "shell_tool",
        "--disable",
        "apps",
        "--disable",
        "multi_agent",
        "-c",
        'web_search="disabled"',
        "-c",
        "mcp_servers={}",
    ]
    # A dialog owns one writer. Search and capability queries are short-lived.
    p = session.get("process") if session is not None else None
    reuse = p is not None and p.poll() is None and thread and session["thread"] == thread and not branch
    if not reuse:
        if p is not None and p.poll() is None:
            p.terminate()
            p.wait()
        if session is not None:
            session.clear()
        if stop.is_set():
            raise InterruptedError("Codex stopped")
        p = sp.Popen(args, stdin=sp.PIPE, stdout=sp.PIPE, stderr=sp.DEVNULL, creationflags=NO_WINDOW)
        process_ref.append(p)
    retain = False

    def send(obj):
        p.stdin.write((json.dumps(obj) + "\n").encode())
        p.stdin.flush()

    def read():
        line = p.stdout.readline(4_000_000)
        if stop.is_set() or not line:
            raise InterruptedError("Codex stopped")
        obj = json.loads(line)
        if "id" in obj and "method" in obj:
            send({"id": obj["id"], "error": {"code": -32601, "message": "Unavailable"}})
        return obj

    def rpc(name, params):
        ident = uuid.uuid4().hex
        send(dict(id=ident, method=name, params=params))
        while True:
            obj = read()
            if obj.get("id") == ident:
                if "error" in obj:
                    detail = obj["error"]["message"]
                    if name == "thread/resume" and "active writer" in detail.lower():
                        raise WriterConflict()
                    raise RuntimeError(detail[:250])
                return obj["result"]

    try:
        if not reuse:
            rpc("initialize", {"clientInfo": {"name": "lumentex", "title": "LumenTex", "version": VERSION}})
            send({"method": "initialized", "params": {}})
        if levels_only:
            models = rpc("model/list", {"limit": 100})["data"]
            return models
        if prompt is None:
            return rpc("thread/list", {"limit": 60, "archived": False})["data"]
        options = {"sandbox": "read-only", "approvalPolicy": "never", "cwd": str(DATA)}
        if thread:
            options.update(threadId=thread, excludeTurns=True)
        opened = session["opened"] if reuse else open_codex_thread(rpc, options, thread, branch, stop)
        tid = opened["thread"]["id"]
        if (
            opened["sandbox"]["type"] != "readOnly"
            or opened["approvalPolicy"] != "never"
            or not tid
            or (thread and (tid == thread) == branch)
        ):
            raise RuntimeError("Select an idle read-only conversation")
        if opened["thread"].get("status", {}).get("type") == "active":
            if thread and not branch:
                raise WriterConflict()
            raise RuntimeError("This conversation is busy. Nothing was sent.")
        if stop.is_set():
            raise InterruptedError("Codex stopped")
        props = {
            "reply": {"type": "string"},
            "edits": {
                "type": "array",
                "items": {
                    "type": "object",
                    "additionalProperties": False,
                    "required": ["file", "before", "after"],
                    "properties": {k: {"type": "string"} for k in ("file", "before", "after")},
                },
            },
        }
        schema = {
            "type": "object",
            "additionalProperties": False,
            "properties": props,
            "required": list(props),
        }
        params = {"threadId": tid, "input": [{"type": "text", "text": prompt}], "outputSchema": schema}
        if effort:
            models = rpc("model/list", {"limit": 100})["data"]
            if effort not in effort_options(models, opened.get("model")):
                raise RuntimeError("This model does not support that reasoning effort. Reconnect and choose another level.")
            params["effort"] = effort
        if stop.is_set():
            raise InterruptedError("Codex stopped")
        turn = rpc("turn/start", params)["turn"]["id"]
        text = final = ""
        while True:
            item = read()
            v = item.get("params", {})
            if v.get("threadId") != tid:
                continue
            if item.get("method") == "turn/completed" and v["turn"]["id"] == turn:
                if v["turn"]["status"] != "completed":
                    raise RuntimeError("Codex interrupted")
                answer = json.loads(final or text)
                if session is not None and not stop.is_set():
                    session.update(process=p, thread=tid, opened=opened)
                    retain = True
                return tid, answer
            if v.get("turnId") != turn:
                continue
            if item.get("method") == "item/agentMessage/delta":
                text += v["delta"]
                emit(text[:20000])
            if item.get("method") == "item/completed" and v["item"]["type"] == "agentMessage":
                final = v["item"]["text"]
    finally:
        if not retain:
            if session is not None:
                session.clear()
            if p.poll() is None:
                p.terminate()
            p.wait()
