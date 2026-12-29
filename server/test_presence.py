import unittest
from presence import Counts


class OnlineTests(unittest.TestCase):
    def test_refresh_migrate_expire(self):
        c = Counts()
        event = {"session": "a"*32, "version": "2.3.0"}
        self.assertEqual(c.snapshot(event, 0)["total"], 1)
        self.assertEqual(c.snapshot(event, 30)["total"], 1)
        other = {"session": "b"*32, "version": "2.3.1"}
        self.assertEqual(c.snapshot(other, 40)["versions"], {"2.3.0": 1, "2.3.1": 1})
        event.update(version="2.3.1")
        self.assertEqual(c.snapshot(event, 50)["versions"], {"2.3.1": 2})
        self.assertEqual(c.snapshot(now=120)["total"], 2)
        self.assertEqual(c.snapshot(now=130)["total"], 1)
        self.assertEqual(c.snapshot(now=140)["total"], 0)

    def test_platforms(self):
        counts = Counts()
        event = {"session": "a"*32, "version": "3.0.1", "platform": "mac"}
        counts.snapshot(event, 0)
        counts.snapshot(dict(event, session="b"*32, platform="windows"), 1)
        old = counts.snapshot({"session": "c"*32, "version": "3.0.0"}, 2)
        self.assertEqual(old["platforms"], {"mac": 1, "windows": 1, "unknown": 1})
        self.assertEqual(counts.snapshot(dict(event, platform="windows"), 3)["platforms"],
                         {"mac": 0, "windows": 2, "unknown": 1})
        self.assertEqual(counts.snapshot(now=92)["platforms"], {"mac": 0, "windows": 1, "unknown": 0})
        self.assertEqual(sum(counts.snapshot(now=93)["platforms"].values()), 0)
        for platform in ["linux", "unknown", None, []]:
            with self.assertRaises(ValueError):
                counts.snapshot(dict(event, platform=platform))

    def test_windows_only_release(self):
        counts = Counts()
        old = counts.snapshot({"session": "a"*32, "version": "3.0.1"})
        self.assertEqual(old["platforms"], {"mac": 0, "windows": 1, "unknown": 0})
        counts.snapshot({"session": "b"*32, "version": "3.0.2", "platform": "mac"})
        self.assertEqual(counts.snapshot()["platforms"], {"mac": 1, "windows": 1, "unknown": 0})

    def test_bad_input(self):
        c = Counts()
        for event in [{}, {"session": "a"*32, "version": "test"},
                      {"session": "a"*32, "version": "2.3.0", "path": "x"}]:
            with self.assertRaises(ValueError):
                c.snapshot(event)
        self.assertEqual(c.snapshot()["total"], 0)
