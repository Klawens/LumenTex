import asyncio
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path
import presence
from feature_board import Board, TooMany


def item(i, text="支持跨页预览"):
    return {"message": text, "nonce": "%032x" % i}


def release(text, tag="v2.4.0", **fields):
    return dict({"draft": False, "prerelease": False, "tag_name": tag,
                 "published_at": "2026-01-01T00:00:00Z", "body": text}, **fields)


class BoardTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name)/"test.sqlite"
        self.board = Board(self.path)

    def tearDown(self):
        self.board.db.close()
        self.tmp.cleanup()

    def test_confirmation_retry_and_persistence(self):
        for _ in range(2):
            self.assertEqual(self.board.submit(item(1)), {"id": 1})
        with self.assertRaises(ValueError):
            self.board.submit(item(1, "edited"))
        self.board.db.close()
        self.board = Board(self.path)
        self.assertEqual(self.board.listing("open",0)["items"],
                         [{"message":item(1)["message"],"version":None,"id":1,"platform":"unknown","kind":"feature"}])

    def test_migrate_old_board(self):
        path = self.path.with_name("legacy.sqlite")
        db = sqlite3.connect(path)
        db.execute("""CREATE TABLE requests(id INTEGER PRIMARY KEY AUTOINCREMENT, nonce TEXT UNIQUE NOT NULL,
                    message TEXT NOT NULL, created REAL NOT NULL, version TEXT)""")
        db.execute("INSERT INTO requests VALUES(1, ?, 'old', 1, 'v3.0.0')", ("a"*32,))
        db.commit()
        db.close()
        board = Board(path)
        self.addCleanup(board.db.close)
        self.assertEqual(board.listing("history", 0)["items"], [
            dict(id=1, message="old", version="v3.0.0", platform="unknown", kind="feature")])
        self.assertEqual(board.submit(dict(item(2), platform="mac", kind="feature")), {"id": 2})

    def test_feedback_metadata(self):
        bug = dict(item(1), platform="windows", kind="bug")
        for _ in range(2):
            self.assertEqual(self.board.submit(bug, now=1), {"id": 1})
        for bad in [dict(bug, platform="mac"), dict(bug, kind="feature"), item(1),
                    dict(item(2), kind="bug"), dict(item(2), platform="mac"),
                    dict(item(2), platform="mac", kind="other"),
                    dict(item(2), platform="unknown", kind="bug")]:
            with self.assertRaises(ValueError):
                self.board.submit(bad)
        self.board.sync([release("LumenTex-Completed: #1")])
        self.assertEqual(self.board.listing("history", 0)["items"][0],
                         dict(id=1, platform="windows", kind="bug", message=bug["message"], version="v2.4.0"))

    def test_completion(self):
        for n in range(1,6):
            self.board.submit(item(n), now=1 if n<5 else 2000000000)
        marker = "LumenTex-Completed: #2"
        self.board.sync([release(marker,draft=True),release(marker,prerelease=True),
                         release(marker,tag="nightly"), release("mentions #2"),
                         release("LumenTex-Completed: #2 or #3"), release("LumenTex-Completed: #3, #5",tag="v2.5.0"),
                         release("Notes\r\nLumenTex-Completed: #1, #3\r\n")])
        self.board.sync([release("LumenTex-Completed: #1", tag="v3.0.0")])
        self.assertEqual([r["id"] for r in self.board.listing("open",0)["items"]], [5,4,2])
        self.assertEqual([(r["id"],r["version"]) for r in self.board.listing("history",0)["items"]],
                         [(3,"v2.4.0"), (1,"v2.4.0")])

    def test_validation(self):
        for data in [item(1, " "),item(1,"x\ny"),item(1,"\u202eX"),item(1,"a"*301),
                     item(1,"\ud800"),item(1,None),dict(item(1),version="v9.0.0"),{}]:
            with self.assertRaises(ValueError):
                self.board.submit(data)
        self.board.submit(item(3,"🌲"*300))

    def test_rate_and_pagination(self):
        for n in range(20):
            self.board.submit(item(n),now=1)
        with self.assertRaises(TooMany):
            self.board.submit(item(21),now=2)
        self.assertEqual(self.board.submit(item(1),now=3)["id"],2)
        for n in range(20,32):
            self.board.submit(item(n),now=100)
        first=self.board.listing("open",0)
        self.assertTrue(first["more"])
        self.assertEqual([r["id"] for r in self.board.listing("open",first["items"][-1]["id"])["items"]],[2,1])

    def test_api(self):
        async def send(method, path, data=None):
            reader=asyncio.StreamReader()
            body=json.dumps(data).encode() if data else b""
            reader.feed_data(f"{method} {path} HTTP/1.1\r\nContent-Length: {len(body)}\r\n\r\n".encode()+body)
            reader.feed_eof()
            return await presence.respond(reader)
        presence.board, presence.route=self.board,b"/v1/requests-preview"
        try:
            self.assertEqual(asyncio.run(send("POST","/v1/requests-preview",item(5))),{"id":1})
            self.assertEqual(len(asyncio.run(send("GET","/v1/requests-preview/open/0"))["items"]),1)
            for verb, path in [("POST","/v1/requests"),("DELETE","/v1/requests-preview"),
                               ("PUT","/v1/requests-preview"),("POST","/v1/requests-preview/close")]:
                with self.assertRaises(ValueError):
                    asyncio.run(send(verb,path,item(7)))
            self.assertIn("total",asyncio.run(send("GET","/v1/online")))
        finally:
            presence.board, presence.route=None,b""
