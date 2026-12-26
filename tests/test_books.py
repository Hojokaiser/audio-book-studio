"""Every book as a file of its own, clearing, and converting side by side. Only the Odin version has them."""
import json
import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

ODIN = bool(os.environ.get("ABS_ODIN"))
if ODIN:
    from odin_core import ask


def file(n, folder, codec="mp3", channels=1, **tags):
    return {"id": n, "path": f"/x/{folder}/{n}.{codec}", "duration": 60000, "codec": codec, "profile": "LC", "rate": 44100,
            "channels": channels, "bitrate": 64000, "tags": tags, "parts": []}


def sound(path, *how, seconds=4, tone=440):
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", f"sine={tone}:d={seconds}:r=44100", *how, path], check=True)


def packets(path):
    out = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-map", "0:a", "-c", "copy", "-f", "framemd5", "-"], capture_output=True, text=True, check=True).stdout
    return [l.split(",")[5].strip() for l in out.splitlines() if l and l[0] != "#"]


@unittest.skipUnless(ODIN, "only in the Odin version")
class Books(unittest.TestCase):
    def setUp(self):
        self.p = ask("add_files", p={"v": 1, "out": {"format": "auto", "copy": True, "encoder": "ffmpeg", "preset": "c", "names": "prefix"}}, files=[
            file("a1", "One", album="One", author="Ann"), file("a2", "One", album="One", author="Ann"),
            file("a3", "One", channels=2, album="One", author="Ann"),
            file("b1", "Two", "aac", album="Two", author="Bob"), file("b2", "Two", "aac", album="Two", author="Bob")])["p"]

    def do(self, what, **q):
        a = ask(what, p=self.p, **q)
        self.p = a["p"]
        return a["r"]

    def test_tags_stay_with_their_book(self):
        self.assertEqual([(b["tags"]["title"], b["tags"]["author"]) for b in self.p["books"]], [("One", "Ann"), ("Two", "Bob")])

    def test_apart_converts_less(self):
        self.assertEqual(self.do("count"), [2, 3])
        self.do("set_apart", flag=True)
        self.assertEqual(self.do("count"), [4, 1])
        u = self.do("units")
        self.assertEqual([len(x["files"]) for x in u], [3, 2])
        self.assertEqual([x["tags"]["title"] for x in u], ["One", "Two"])
        self.assertEqual([len(x["chapters"]) for x in u], [3, 2])
        self.assertFalse(any(x["books"] for x in u))

    def test_own_settings(self):
        self.do("set_apart", flag=True)
        b = self.p["books"][1]
        b["own"], b["out"] = True, {**self.p["out"], "format": "mp3"}
        self.assertEqual(self.do("count"), [2, 3])
        self.do("set_apart", flag=False)            # one file has one kind of sound
        self.assertEqual({x["out"]["format"] for x in self.do("units")}, {"auto"})

    def test_first_book_keeps_what_was_typed(self):
        p = ask("add_files", p={"v": 1}, files=[file("a", "One", album="One")])["p"]
        p["tags"]["narrator"], p["more"] = "Nora", [{"name": "ASIN", "value": "1"}]
        p = ask("add_files", p=p, files=[file("b", "Two", album="Two")], flag=True)["p"]
        self.assertEqual(p["books"][0]["tags"]["narrator"], "Nora")
        self.assertEqual(p["books"][0]["more"][0]["value"], "1")
        self.assertNotIn("narrator", p["books"][1]["tags"])

    def test_old_projects_get_their_tags(self):
        for b in self.p["books"]:
            b["tags"] = {}
        self.do("set_apart", flag=True)
        self.assertEqual(self.p["books"][1]["tags"]["author"], "Bob")

    def test_clearing(self):
        self.do("clear_chapters")
        self.assertEqual(len(self.p["files"]), 5)
        self.assertFalse(self.p["chapters"])
        self.assertTrue(all(len(f["parts"]) == 1 and not f["parts"][0]["chapter"] for f in self.p["files"]))
        self.do("clear_books")
        self.assertFalse(self.p["books"])
        self.assertEqual([f["id"] for f in self.p["files"]], ["a1", "a2", "a3", "b1", "b2"])
        self.assertEqual(self.do("units")[0]["tags"]["author"], "Ann")

    def test_add_to_a_book(self):
        one = self.p["books"][0]["id"]
        self.do("add_to", files=[file("a4", "One")], book=one)
        self.assertEqual([f["id"] for f in self.p["files"]], ["a1", "a2", "a3", "a4", "b1", "b2"])
        self.assertEqual(self.do("place_of", book=one), "/x/One")
        self.assertEqual(self.do("place_of"), "/x")

    def test_name_and_title(self):
        b = self.p["books"][0]["id"]
        self.do("name_book", book=b, name="Uno")
        self.assertEqual((self.p["books"][0]["name"], self.p["books"][0]["tags"]["title"]), ("Uno", "Uno"))
        self.p["books"][0]["tags"]["title"] = "My title"
        self.do("name_book", book=b, name="Eins")
        self.assertEqual(self.p["books"][0]["tags"]["title"], "My title")

    def converted(self, ext, *codec):
        """Two files fit and four do not: the two stay as they are, the four are converted side by side."""
        with tempfile.TemporaryDirectory() as d:
            files = []
            for i in range(6):
                f = f"{d}/{i}{ext}"
                sound(f, *codec, "-ac", "1" if i < 2 else "2", seconds=8 if i < 2 else 2 + i / 2, tone=300 + 90 * i)
                files.append(ask("probe", path=f)["r"])
            order = [files[i] for i in (2, 0, 3, 4, 1, 5)]
            p = ask("add_files", p={"v": 1, "out": {"format": "auto", "copy": True, "encoder": "ffmpeg", "preset": "c", "names": "prefix"}}, files=order)["p"]
            self.assertEqual(ask("count", p=p)["r"], [2, 4])
            home = {".m4a": ".m4b", ".flac": ".mka"}.get(ext, ext)
            n = ask("export", p=p, path=f"{d}/out{home}", stop=9)["r"]
            self.assertEqual(n, 6)
            text = "|".join(packets(f"{d}/out{home}"))
            for i in (0, 1):
                mine = packets(f"{d}/{i}{ext}")[3:-3]
                self.assertIn("|".join(mine), text)
            self.assertFalse([x for x in os.listdir(d) if x.startswith(".audiobook")])
            info = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_format", "-of", "json", f"{d}/out{home}"], capture_output=True, text=True).stdout)
            self.assertAlmostEqual(float(info["format"]["duration"]), 16 + 3 + 3.5 + 4 + 4.5, delta=0.05 if ext == ".flac" else 0.6)

    def test_side_by_side_mp3(self): self.converted(".mp3", "-c:a", "libmp3lame", "-b:a", "64k")
    def test_side_by_side_m4b(self): self.converted(".m4a", "-c:a", "aac", "-b:a", "64k")
    def test_side_by_side_opus(self): self.converted(".opus", "-c:a", "libopus", "-b:a", "48k")
    def test_side_by_side_flac(self): self.converted(".flac", "-c:a", "flac")

    def test_flac_from_matroska(self):
        """Rounded packet lengths must not add up: 60 s are 60 s, also mixed with other containers."""
        with tempfile.TemporaryDirectory() as d:
            for i, e in enumerate(("mka", "flac", "mka")):
                sound(f"{d}/{i}.{e}", "-ac", "1", "-c:a", "flac", seconds=60)
            fs = [ask("probe", path=f"{d}/{i}.{e}")["r"] for i, e in enumerate(("mka", "flac", "mka"))]
            for name, some in (("mixed", fs), ("alike", [fs[0], fs[2]])):
                p = ask("add_files", p={"v": 1, "out": {"format": "auto", "copy": True, "encoder": "ffmpeg"}}, files=some)["p"]
                self.assertEqual(ask("export", p=p, path=f"{d}/{name}.mka", stop=9)["r"], len(some))
                q = json.loads(subprocess.run(["ffprobe", "-v", "error", "-show_format", "-show_chapters", "-of", "json", f"{d}/{name}.mka"], capture_output=True, text=True).stdout)
                self.assertAlmostEqual(float(q["format"]["duration"]), 60 * len(some), delta=0.05)
                self.assertAlmostEqual(float(q["chapters"][-1]["start_time"]), 60 * (len(some) - 1), delta=0.05)

    def test_same_title(self):
        for asked, title, extra, want in (("The Lost Lighthouse", "The Lighthouse Keeper and the Lost Manuscript", "", False),
                ("Treasure Island", "Treasure Island", "", True), ("Treasure Island", "The Treasure Island (Unabridged)", "", True),
                ("The Hobbit", "The Hobbit", "Or There and Back Again", True), ("Dune", "Dune Messiah", "", False), ("Dune", "Dune", "Book One", True),
                ("Harry Potter 1 Philosopher's Stone", "Stone", "", False), ("Home Waters", "Water", "", False), ("Der Prozess", "Der Prozeß", "", False), ("The Lost Lighthouse", "The Lighthouse", "", False)):
            self.assertEqual(ask("alike", name=asked, to=title, extra=extra)["r"], want, (asked, title))

    def test_a_missing_file_is_named(self):
        with tempfile.TemporaryDirectory() as d:
            for i in range(3):
                sound(f"{d}/{i}.mp3", "-ac", "1" if i else "2", "-b:a", "64k")
            fs = [ask("probe", path=f"{d}/{i}.mp3")["r"] for i in range(3)]
            p = ask("add_files", p={"v": 1, "out": {"format": "auto", "copy": True, "encoder": "ffmpeg"}}, files=fs)["p"]
            open(f"{d}/0.mp3", "wb").write(b"no sound" * 1000)
            with self.assertRaisesRegex(Exception, "0.mp3"):
                ask("export", p=p, path=f"{d}/out.mp3", stop=9)


if __name__ == "__main__":
    unittest.main()
