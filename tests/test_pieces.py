"""The puzzle pieces of a chapter. Only the Odin version has them."""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ODIN = bool(os.environ.get("ABS_ODIN"))
if ODIN:
    from odin_core import ask


@unittest.skipUnless(ODIN, "only in the Odin version")
class Pieces(unittest.TestCase):
    def setUp(self):
        """Files A to E; A, B and C are chapter x, D is y, E is z (named by hand)."""
        self.p = ask("add_files", p={"v": 1}, files=[
            {"id": n, "path": f"/x/{n}.mp3", "duration": 60000, "codec": "mp3", "rate": 44100, "channels": 2,
             "parts": [{"id": n + "0", "start": 0, "chapter": ""}]} for n in "ABCDE"])["p"]
        self.p["chapters"] = [{"id": i, "name": i, "auto": i != "z"} for i in "xyz"]
        for f, c in zip(self.p["files"], "xxxyz"):
            f["parts"] = [{"id": f["id"] + "0", "start": 0, "chapter": c}]

    def do(self, what, **q):
        a = ask(what, p=self.p, **q)
        self.p = a["p"]
        return a["r"]

    def see(self):
        """Files in order, each with the chapters it leads to."""
        return " ".join(f["id"] + "".join(a["chapter"] if len(a["chapter"]) == 1 else "+" for a in f["parts"]) for f in self.p["files"])

    def test_order(self):
        self.assertEqual(self.see(), "Ax Bx Cx Dy Ez")
        self.assertTrue(self.do("join", id="C", part="C0", to="x", n=0))
        self.assertEqual(self.see(), "Cx Ax Bx Dy Ez")
        self.assertTrue(self.do("join", id="C", part="C0", to="x", n=1))
        self.assertEqual(self.see(), "Ax Cx Bx Dy Ez")
        self.assertTrue(self.do("join", id="A", part="A0", to="x", n=2))
        self.assertEqual(self.see(), "Cx Bx Ax Dy Ez")

    def test_from_another_chapter(self):
        self.assertTrue(self.do("join", id="E", part="E0", to="x", n=1))
        self.assertEqual(self.see(), "Ax Ex Bx Cx Dy")
        self.assertEqual([c["id"] for c in self.p["chapters"]], ["x", "y", "z"])      # a name the user gave stays
        self.assertTrue(self.do("join", id="D", part="D0", to="x", n=4))
        self.assertEqual([c["id"] for c in self.p["chapters"]], ["x", "z"])

    def test_pull_out(self):
        for part, want in (("A", "A+ Bx Cx Dy Ez"), ("B", "Ax Cx B+ Dy Ez"), ("C", "Ax Bx C+ Dy Ez")):
            self.setUp()
            self.assertTrue(self.do("pull_out", id=part, part=part + "0"))
            self.assertEqual(self.see(), want)
            self.assertEqual(len(self.p["chapters"]), 4)

    def test_plus(self):
        self.assertEqual(self.do("next_piece", id="x"), "D0")
        self.assertEqual(self.do("next_piece", id="z"), "")

    def test_split_file(self):
        """Pieces inside one file cannot change places, and nothing can go between them."""
        self.p["files"][1]["parts"].append({"id": "B1", "start": 30000, "chapter": "x"})
        before = self.see()
        self.assertFalse(self.do("join", id="B", part="B1", to="x", n=0))
        self.assertFalse(self.do("join", id="E", part="E0", to="x", n=2))
        self.assertEqual(self.see(), before)
        self.assertTrue(self.do("join", id="E", part="E0", to="x", n=3))
        self.assertEqual(self.see(), "Ax Bxx Ex Cx Dy")


if __name__ == "__main__":
    unittest.main()
