"""Anonymous feature requests. Only a public LumenTex release can close a row."""
import asyncio
import datetime
import json
import logging
import re
import sqlite3
import time
import unicodedata
import urllib.request


MARKER = re.compile(r"LumenTex-Completed:[ \t]*(#[1-9][0-9]{0,8}(?:[ \t]*,[ \t]*#[1-9][0-9]{0,8}){0,99})")
TAG = re.compile(r"v(?:0|[1-9][0-9]{0,3})(?:\.(?:0|[1-9][0-9]{0,3})){2}")
PAGE = 30
API = "https://api.github.com/repos/Klawens/LumenTex/releases"


class TooMany(Exception):
    pass


def releases():
    # No API key, request identifiers or board data are sent to GitHub.
    result = []
    for page in range(1, 11):
        req = urllib.request.Request(f"{API}?per_page=100&page={page}",
                                     headers={"User-Agent": "LumenTex-feature-board"})
        with urllib.request.urlopen(req, timeout=12) as response:
            batch = json.loads(response.read(4_000_000))
        if not isinstance(batch, list):
            raise ValueError()
        result.extend(batch)
        if len(batch) < 100:
            break
    return result


class Board:
    def __init__(self, path):
        self.db = sqlite3.connect(path, timeout=0.25)
        self.db.execute("""CREATE TABLE IF NOT EXISTS requests(
            id INTEGER PRIMARY KEY AUTOINCREMENT, nonce TEXT UNIQUE NOT NULL,
            message TEXT NOT NULL, created REAL NOT NULL, version TEXT)""")
        self.db.execute("CREATE INDEX IF NOT EXISTS by_time ON requests(created)")
        self.db.execute("CREATE INDEX IF NOT EXISTS by_status ON requests(version IS NULL,id)")

    def submit(self, body, now=None):
        if not isinstance(body, dict) or set(body) != {"message", "nonce"}:
            raise ValueError()
        key, text = body["nonce"], body["message"]
        if not isinstance(key, str) or not re.fullmatch("[0-9a-f]{32}", key) or not isinstance(text, str):
            raise ValueError()
        text = unicodedata.normalize("NFC", text.strip())
        if not 1 <= len(text) <= 300 or any(
                unicodedata.category(c) in {"Cc", "Cs", "Zl", "Zp"} or
                unicodedata.bidirectional(c) in {"LRE", "RLE", "LRO", "RLO", "PDF", "LRI", "RLI", "FSI", "PDI"}
                for c in text) or all(unicodedata.category(c).startswith(("C", "Z", "M")) for c in text):
            raise ValueError()
        now = time.time() if now is None else now
        with self.db:
            existing = self.db.execute("SELECT id,message FROM requests WHERE nonce=?", (key,)).fetchone()
            if existing:
                if existing[1] != text:
                    raise ValueError()
                return {"id": existing[0]}
            # The TCP tunnel does not reliably preserve client IP addresses.
            for seconds, limit in [(60, 20), (86400, 500)]:
                if self.db.execute("SELECT count(*) FROM requests WHERE created>?", (now-seconds,)).fetchone()[0] >= limit:
                    raise TooMany()
            row = self.db.execute("INSERT INTO requests(nonce,message,created) VALUES(?,?,?)",
                                  (key, text, now))
            return {"id": row.lastrowid}

    def listing(self, state, before):
        if state not in ("open", "history") or not 0 <= before <= 999999999:
            raise ValueError()
        rows = self.db.execute("""SELECT id,message,version FROM requests
            WHERE (version IS NULL)=? AND id<? ORDER BY id DESC LIMIT ?""",
            (state == "open", before or 1000000000, PAGE + 1)).fetchall()
        return {"items": [dict(id=n, message=m, version=v) for n, m, v in rows[:PAGE]],
                "more": len(rows) > PAGE}

    def sync(self, entries):
        changes = []
        for release in entries:
            if release.get("draft") is not False or release.get("prerelease") is not False:
                continue
            tag = release.get("tag_name") or ""
            if not TAG.fullmatch(tag) or not release.get("published_at"):
                continue
            try:
                published = datetime.datetime.strptime(release["published_at"], "%Y-%m-%dT%H:%M:%SZ").replace(
                    tzinfo=datetime.timezone.utc).timestamp()
            except ValueError:
                continue
            for line in (release.get("body") or "").splitlines():
                marker = MARKER.fullmatch(line.strip())
                if marker:
                    for number in re.findall(r"#(\d+)", marker[1]):
                        changes.append((published, tag, int(number)))
        with self.db:
            for published, tag, n in sorted(changes):
                self.db.execute("""UPDATE requests SET version=? WHERE id=? AND created<=?
                                    AND version IS NULL""", (tag, n, published))

    async def watch(self):
        while True:
            try:
                self.sync(await asyncio.to_thread(releases))
            except Exception as exc:
                logging.warning("Release sync unavailable (%s)", type(exc).__name__)
            await asyncio.sleep(600)
