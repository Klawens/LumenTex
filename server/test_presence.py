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

    def test_bad_input(self):
        c = Counts()
        for event in [{}, {"session": "a"*32, "version": "test"},
                      {"session": "a"*32, "version": "2.3.0", "path": "x"}]:
            with self.assertRaises(ValueError):
                c.snapshot(event)
        self.assertEqual(c.snapshot()["total"], 0)
