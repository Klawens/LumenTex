"""In-memory online counts and optional persistent feature board behind TLS."""
import asyncio
import heapq
import json
import re
import ssl
import time
import sqlite3
import sys
from pathlib import Path

if __name__ == "__main__":
    sys.path.append(str(Path(__file__).resolve().parent))  # systemd uses python -I
from feature_board import Board, TooMany, PLATFORMS
from collections import Counter

TTL = 90
MAX_SESSIONS = 50000
MAX_VERSIONS = 128
VERSION = re.compile(r"(?:0|[1-9][0-9]{0,3})(?:\.(?:0|[1-9][0-9]{0,3})){2}")
SESSION = re.compile(r"[0-9a-f]{32}")


class Counts:
    def __init__(self):
        self.active = {}
        self.deadlines = []
        self.versions = Counter()
        self.platforms = Counter(dict.fromkeys((*PLATFORMS, "unknown"), 0))

    def expire(self, now):
        while self.deadlines and self.deadlines[0][0] <= now:
            expiry, key = heapq.heappop(self.deadlines)
            if self.active.get(key, (None,))[0] == expiry:
                self.remove(key)

    def remove(self, key):
        _, version, platform = self.active.pop(key)
        self.platforms[platform] -= 1
        self.versions[version] -= 1
        if not self.versions[version]:
            del self.versions[version]

    def snapshot(self, body=None, now=None):
        now = time.monotonic() if now is None else now
        self.expire(now)
        if body is not None:
            if not isinstance(body, dict) or set(body) not in ({"session", "version"}, {"session", "version", "platform"}):
                raise ValueError()
            platform = body.get("platform", "unknown")
            if "platform" in body and platform not in PLATFORMS:
                raise ValueError()
            key, version = body["session"], body["version"]
            if not (isinstance(key, str) and SESSION.fullmatch(key)
                    and isinstance(version, str) and VERSION.fullmatch(version)):
                raise ValueError()
            # Only Windows shipped as 3.0.1, before explicit platform reporting.
            if platform == "unknown" and version == "3.0.1":
                platform = "windows"
            if (key not in self.active and len(self.active) >= MAX_SESSIONS
                    or version not in self.versions and len(self.versions) >= MAX_VERSIONS):
                raise OverflowError()
            old = self.active.get(key)
            if not old or now - (old[0] - TTL) >= 5 or old[1:] != (version, platform):
                if old:
                    self.remove(key)
                self.active[key] = (now + TTL, version, platform)
                self.platforms[platform] += 1
                self.versions[version] += 1
                heapq.heappush(self.deadlines, (now + TTL, key))
                if len(self.deadlines) > MAX_SESSIONS * 2:
                    self.deadlines = [(v[0], k) for k, v in self.active.items()]
                    heapq.heapify(self.deadlines)
        return {"total": len(self.active), "versions": dict(self.versions), "platforms": dict(self.platforms)}


counts = Counts()
board = None
route = b""


async def respond(reader):
    headers = (await reader.readuntil(b"\r\n\r\n")).split(b"\r\n")
    if headers[0] == b"GET /v1/online HTTP/1.1":
        return counts.snapshot()
    if board:
        page = re.fullmatch(rb"GET " + route + rb"/(open|history)/([0-9]{1,9}) HTTP/1\.1", headers[0])
        if page:
            return board.listing(page[1].decode(), int(page[2]))
    submission = board is not None and headers[0] == b"POST " + route + b" HTTP/1.1"
    if not submission and headers[0] != b"POST /v1/online HTTP/1.1":
        raise ValueError()
    lengths = [line.split(b":", 1)[1].strip() for line in headers if line.lower().startswith(b"content-length:")]
    if (len(lengths) != 1 or not lengths[0].isdigit() or not 1 <= int(lengths[0]) <= (4096 if submission else 160)
            or any(line.lower().startswith(b"transfer-encoding:") for line in headers)):
        raise ValueError()
    body = json.loads(await reader.readexactly(int(lengths[0])))
    if not isinstance(body, dict):
        raise ValueError()
    return board.submit(body) if submission else counts.snapshot(body)


async def handle(reader, writer):
    try:
        status, payload = "200 OK", b"{}"
        try:
            payload = json.dumps(await asyncio.wait_for(respond(reader), 4)).encode()
        except (ValueError, asyncio.IncompleteReadError, asyncio.LimitOverrunError, asyncio.TimeoutError):
            status = "400 Bad Request"
        except TooMany:
            status = "429 Too Many Requests"
        except (RecursionError, OverflowError, sqlite3.Error):
            status = "503 Service Unavailable"
        writer.write((f"HTTP/1.1 {status}\r\nContent-Type: application/json\r\n"
                      f"Content-Length: {len(payload)}\r\nCache-Control: no-store\r\n"
                      "Connection: close\r\n\r\n").encode() + payload)
        await asyncio.wait_for(writer.drain(), 3)
    except (ConnectionError, asyncio.TimeoutError):
        pass
    finally:
        writer.close()


async def main():
    global board, route
    if len(sys.argv) > 1:
        mode = sys.argv[1]
        if mode not in {"preview", "live"}:
            raise ValueError("Unknown board mode")
        route = b"/v1/requests-preview" if mode == "preview" else b"/v1/requests"
        board = Board(Path.home() / ".local/share/lumentex-board" / (mode + ".sqlite3"))
    tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    tls.minimum_version = ssl.TLSVersion.TLSv1_2
    tls.load_cert_chain("tls.crt", "tls.key")
    server = await asyncio.start_server(handle, "127.0.0.1", 43751, ssl=tls,
                                        ssl_handshake_timeout=4, limit=4096)
    watcher = asyncio.create_task(board.watch()) if board else None
    async with server:
        while True:
            await asyncio.sleep(5)
            counts.expire(time.monotonic())


if __name__ == "__main__":
    asyncio.run(main())
