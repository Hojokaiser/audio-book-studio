"""Makes short test sounds, joins them and checks the results. Run: python3 -m unittest discover tests"""
import os
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
os.environ["XDG_DATA_HOME"] = tempfile.mkdtemp(prefix="abs-test-data-")
from audiobookstudio.core import audio, encoders, model  # noqa: E402

if os.environ.get("ABS_ODIN"):          # run the same checks against the Odin version
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import odin_core
    odin_core.install()


def ff(*a):
    subprocess.run(["ffmpeg", "-v", "error", "-y", *a], check=True, stdin=subprocess.DEVNULL)


def packets(path):
    """Checksums of the compressed sound packets."""
    out = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-map", "0:a:0", "-c", "copy", "-f", "framemd5", "-"],
                         capture_output=True, text=True, check=True).stdout
    return [x.split(",")[5].strip() for x in out.splitlines() if not x.startswith("#")]


def freq(path, at):
    """Main frequency (zero crossings) in half a second of sound."""
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ss", str(at), "-t", "0.5", "-map", "0:a:0", "-ac", "1",
                          "-ar", "16000", "-f", "s16le", "-"], capture_output=True, check=True).stdout
    s = memoryview(raw).cast("h")
    return sum((a < 0) != (b < 0) for a, b in zip(s, s[1:]))


class Engine(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        self.addCleanup(self.t.cleanup)
        self.d = self.t.name

    def tone(self, name, hz, sec, *opts, rate=44100, ch=2, meta=()):
        out = os.path.join(self.d, name)
        ff("-f", "lavfi", "-i", f"sine=f={hz}:r={rate}:d={sec}", "-ac", str(ch),
           *[x for m in meta for x in ("-metadata", m)], *opts, out)
        return out

    def book(self, *paths):
        p = model.empty()
        model.add_files(p, [audio.probe(x) for x in paths])
        return p

    def export(self, p, name):
        out = os.path.join(self.d, name)
        audio.export(p, out, lambda *_: None)
        self.assertFalse([x for x in os.listdir(self.d) if x.startswith(".audiobook-")])
        return out, audio.probe(out)

    def copied(self, opts, ext, out):
        a = [self.tone(f"{i} it's ü.{ext}", 300 * i, 4 + i / 3, *opts) for i in (1, 2, 3)]
        p = self.book(*a)
        self.assertEqual(audio.plan(p)["converted"], 0)
        path, f = self.export(p, out)
        want = [x for y in a for x in packets(y)]
        got = packets(path)
        self.assertEqual(got, want)
        self.assertEqual([m["name"] for m in f["marks"]], ["1 it's ü", "2 it's ü", "3 it's ü"])
        for m, hz in zip(f["marks"], (300, 600, 900)):     # each chapter starts on its own tone
            self.assertAlmostEqual(freq(path, m["start"] / 1000 + 0.15), hz, delta=12)
            if m["start"]:
                self.assertAlmostEqual(freq(path, m["start"] / 1000 - 0.7), hz - 300, delta=12)
        return p, path, f

    def test_copy_mp3_cbr(self):
        self.copied(["-b:a", "96k"], "mp3", "o.mp3")

    def test_copy_mp3_vbr(self):
        self.copied(["-q:a", "5"], "mp3", "o.mp3")

    def test_copy_aac(self):
        self.copied(["-c:a", "aac"], "m4a", "o.m4b")

    def test_copy_opus(self):
        self.copied(["-c:a", "libopus", "-b:a", "48k"], "opus", "o.opus")

    def test_copy_flac(self):
        self.copied([], "flac", "o.mka")

    def test_mixed(self):
        a = [self.tone("1.mp3", 300, 6), self.tone("2.mp3", 600, 6), self.tone("3.mp3", 900, 3, rate=22050, ch=1),
             self.tone("4.wav", 1200, 3)]
        p = self.book(*a)
        pl = audio.plan(p)
        self.assertEqual((pl["format"], pl["copied"], pl["converted"]), ("mp3", 2, 2))
        path, f = self.export(p, "o.mp3")
        self.assertEqual(packets(path)[:len(packets(a[0]))], packets(a[0]))
        for m, hz in zip(f["marks"], (300, 600, 900, 1200)):
            self.assertAlmostEqual(freq(path, m["start"] / 1000 + 0.3), hz, delta=15)

    def test_mixed_opus(self):
        p = self.book(self.tone("1.opus", 300, 6), self.tone("2.wav", 600, 3))
        path, f = self.export(p, "o.opus")
        self.assertAlmostEqual(freq(path, f["marks"][1]["start"] / 1000 + 0.3), 600, delta=15)

    def test_convert_every_format(self):
        a = [self.tone("1.mp3", 300, 4), self.tone("2.flac", 600, 4, rate=48000), self.tone("3.wav", 900, 4, rate=96000)]
        for fmt in audio.FORMATS:
            p = self.book(*a)
            p["out"].update(format=fmt, copy=False)
            path, f = self.export(p, "all" + audio.EXT[fmt])
            self.assertEqual(len(f["marks"]), 3, fmt)
            self.assertAlmostEqual(f["duration"], 12000, delta=150)
            for m, hz in zip(f["marks"], (300, 600, 900)):
                self.assertAlmostEqual(freq(path, m["start"] / 1000 + 0.2), hz, delta=15)

    def test_surround_to_mp3(self):
        """A voice that is only in the centre of 5.1 sound must still be heard in the stereo MP3."""
        path = os.path.join(self.d, "centre.flac")
        ff("-f", "lavfi", "-i", "sine=600:d=4:r=48000", "-af", "pan=5.1|FC=c0", path)
        p = self.book(path)
        self.assertEqual(p["files"][0]["channels"], 6)
        p["out"].update(format="mp3", copy=False)
        self.assertEqual(audio.plan(p)["channels"], 2)
        path, f = self.export(p, "centre.mp3")
        self.assertAlmostEqual(freq(path, 2), 600, delta=15)
        self.assertEqual(f["channels"], 2)

    def test_tags(self):
        pic = os.path.join(self.d, "c.png")
        ff("-f", "lavfi", "-i", "color=red:s=64x64", "-frames:v", "1", pic)
        want = {"title": "Tïtle = 1; #x", "author": "A. Author", "narrator": "N. Voice", "series": "Saga", "part": "2",
                "year": "2019", "genre": "Fantasy", "publisher": "Pub", "language": "eng", "description": "Line 1\nLine 2"}
        for fmt in audio.FORMATS:
            p = self.book(self.tone("1.mp3", 300, 3), self.tone("2.mp3", 600, 3))
            p["tags"], p["cover"], p["more"] = dict(want), pic, [{"name": "ASIN", "value": "B00"}]
            p["chapters"][0]["name"] = "Käpitel = 1; #\\ 日本"
            p["out"]["format"] = fmt
            path, f = self.export(p, "t" + audio.EXT[fmt])
            got = {k: f["tags"].get(k) for k in want}
            self.assertEqual(got, want, fmt)
            self.assertEqual(f["marks"][0]["name"], p["chapters"][0]["name"], fmt)
            if fmt != "mka":
                self.assertTrue(f.get("cover"), fmt)
            d = audio.inspect(path)
            raw = {k.lower(): v for k, v in {**d["streams"][0].get("tags", {}), **d["format"].get("tags", {})}.items()}
            self.assertEqual(raw.get("asin"), "B00", fmt)

    def test_edit_finished_book(self):
        """Open a finished book, rename a chapter, write it again: sound untouched, marks kept."""
        for ext, opts in (("mp3", []), ("m4b", ["-c:a", "aac", "-f", "ipod"])):
            p = self.book(*[self.tone(f"{i}{ext}." + ("mp3" if ext == "mp3" else "m4a"), 300 * i, 4, *opts) for i in (1, 2)])
            one, f1 = self.export(p, "one." + ext)
            q = self.book(one)
            self.assertEqual(len(q["chapters"]), 2)
            q["chapters"][1]["name"] = "New"
            two, f2 = self.export(q, "two." + ext)
            self.assertEqual(packets(one), packets(two))
            self.assertEqual([m["start"] for m in f1["marks"]], [m["start"] for m in f2["marks"]])
            self.assertEqual(f2["marks"][1]["name"], "New")

    def test_trilogy(self):
        """Finished books and loose files become one file with books and chapters."""
        from mutagen.id3 import ID3
        for n, hz in ((1, 300), (2, 900)):
            os.mkdir(os.path.join(self.d, f"Book {n}"))
        a = [self.tone(f"Book {n}/{c}.mp3", 300 * (2 * n + c - 2), 3) for n in (2, 1) for c in (1, 2)]
        p = self.book(*a)
        self.assertEqual([b["name"] for b in p["books"]], ["Book 1", "Book 2"])
        for c, n in zip(p["chapters"], "1212"):
            c["name"] = "Chapter " + n
        want = [f"Book {n}: Chapter {c}" for n in (1, 2) for c in (1, 2)]
        for fmt in audio.FORMATS:
            p["out"]["format"] = fmt
            path, f = self.export(p, "tri" + audio.EXT[fmt])
            self.assertEqual([m["name"] for m in f["marks"]], want, fmt)
            for m, hz in zip(f["marks"], (300, 600, 900, 1200)):
                self.assertAlmostEqual(freq(path, m["start"] / 1000 + 0.3), hz, delta=15)
        toc = {t.element_id: t for t in ID3(os.path.join(self.d, "tri.mp3")).getall("CTOC")}
        self.assertEqual(toc["toc"].child_element_ids, ["toc0", "toc1"])
        self.assertEqual([str(toc[f"toc{i}"].sub_frames["TIT2"]) for i in (0, 1)], ["Book 1", "Book 2"])
        self.assertEqual(toc["toc1"].child_element_ids, ["ch2", "ch3"])

    def own(self, tool, kind, profile, ch, seams=3):
        """Real encoders are used if TEST_FDKAAC or TEST_EXHALE name them."""
        exe = os.environ.get("TEST_" + tool.upper())
        if not exe:
            self.skipTest(f"no {tool}")
        encoders.choose(tool, exe)
        p = self.book(*[self.tone(f"{i}.wav", 300 * i, 7, ch=ch) for i in (1, 2, 3)])
        p["out"].update(format="m4b", encoder=kind)
        path, f = self.export(p, f"{kind}{ch}.m4b")
        # FFmpeg calls mono HE-AAC stereo, because it could contain version 2 data
        self.assertEqual((f["profile"], f["channels"], len(f["marks"])), (profile, 2 if kind == "fdk-he" else ch, 3))
        self.assertAlmostEqual(f["duration"], 21000, delta=60 * seams + 50)
        for m, hz in zip(f["marks"], (300, 600, 900)):
            self.assertAlmostEqual(freq(path, m["start"] / 1000 + 0.3), hz, delta=15)
            if m["start"]:
                self.assertAlmostEqual(freq(path, m["start"] / 1000 - 0.8), hz - 300, delta=15)
        return p, path, f

    def test_own_fdk_lc(self):
        self.own("fdkaac", "fdk-lc", "LC", 2)

    def test_own_fdk_he(self):
        self.own("fdkaac", "fdk-he", "HE-AAC", 1)

    def test_own_fdk_he2(self):
        self.own("fdkaac", "fdk-he2", "HE-AACv2", 2)

    def test_own_exhale(self):
        for ch in (1, 2):
            self.own("exhale", "exhale", "xHE-AAC", ch)

    def test_own_exhale_pieces(self):
        """Sound beyond exhale's limit is cut at a chapter and nothing is lost."""
        old, audio.encoding.PIECE = audio.encoding.PIECE, 44100 * 2 * 5
        self.addCleanup(setattr, audio, "PIECE", old)
        p, path, _ = self.own("exhale", "exhale", "xHE-AAC", 1, seams=6)
        f = p["files"][0]
        model.split(p, f["id"], 3000)
        w = audio.Pieces(f, audio.plan(p), self.d, None, [])
        self.assertEqual(w.cut, 3 * 44100 * 2)

    def test_own_fdk_mixed(self):
        exe = os.environ.get("TEST_FDKAAC") or self.skipTest("no fdkaac")
        encoders.choose("fdkaac", exe)
        a = [self.tone("1.m4a", 300, 6, "-c:a", "aac"), self.tone("2.wav", 600, 4)]
        p = self.book(*a)
        p["out"]["encoder"] = "exhale"
        self.assertEqual(audio.plan(p)["encoder"], "ffmpeg")        # xHE-AAC cannot follow copied AAC-LC
        p["out"]["encoder"] = "fdk-he"
        self.assertEqual((audio.plan(p)["encoder"], audio.plan(p)["copied"]), ("fdk-lc", 1))
        path, f = self.export(p, "o.m4b")
        self.assertEqual(packets(path)[:len(packets(a[0]))], packets(a[0]))
        self.assertAlmostEqual(freq(path, f["marks"][1]["start"] / 1000 + 0.3), 600, delta=15)

    def test_own_refused(self):
        for tool in encoders.TOOLS:
            encoders.forget(tool)
            with self.assertRaises(encoders.EncoderError):
                encoders.choose(tool, "/bin/echo")
            self.assertIsNone(encoders.path(tool))
        p = self.book(self.tone("1.wav", 300, 2))
        p["out"]["encoder"] = "exhale"
        self.assertIn("exhale", audio.check(p)[0])

    def test_long_chapters(self):
        """Apple's players use a chapter track. It has to hold every chapter, also long ones."""
        p = self.book(self.tone("1.m4a", 300, 700, "-b:a", "24k", rate=22050, ch=1))
        for at in (70, 150, 600):
            model.split(p, p["files"][0]["id"], at * 1000)
        for copy in (True, False):
            p["out"].update(format="m4b", copy=copy)
            path, f = self.export(p, "long.m4b")
            self.assertEqual([round(m["start"] / 1000) for m in f["marks"]], [0, 70, 150, 600])
            rows = subprocess.run(["ffprobe", "-v", "quiet", "-ignore_chapters", "1", "-select_streams", "1", "-show_entries", "packet=pts_time,duration_time", "-of", "csv=p=0", path],
                                  capture_output=True, text=True).stdout.split()
            self.assertEqual([[round(float(x)) for x in r.split(",")[:2]] for r in rows], [[0, 70], [70, 80], [150, 450], [600, 100]])

    def test_many_chapters(self):
        p = self.book(self.tone("1.mp3", 300, 700, "-b:a", "32k", ch=1))
        for i in range(1, 600):
            model.split(p, p["files"][0]["id"], i * 1000)
        for fmt in ("mp3", "m4b"):
            p["out"]["format"] = fmt
            self.assertEqual(len(self.export(p, "m" + audio.EXT[fmt])[1]["marks"]), 600)

    def test_silences(self):
        out = os.path.join(self.d, "s.mp3")
        ff("-f", "lavfi", "-i", "sine=f=300:d=40", "-af", "volume=0:enable='between(t,10,13)+between(t,25,28)'", out)
        got = audio.silences(out, 40000, 2, 5000, lambda *_: None)
        self.assertEqual(len(got), 2)
        self.assertAlmostEqual(got[0], 12600, delta=150)

    def test_safety(self):
        a = self.tone("1.mp3", 300, 3)
        with self.assertRaises(audio.AudioError):
            audio.export(self.book(a), a, lambda *_: None)
        b = self.tone("2.wav", 300, 60)

        def stop(f, _):
            if f > 0.01:
                raise audio.Cancelled
        with self.assertRaises(audio.Cancelled):
            audio.export(self.book(b), os.path.join(self.d, "x.m4b"), stop)
        self.assertEqual(sorted(os.listdir(self.d)), ["1.mp3", "2.wav"])
        bad = os.path.join(self.d, "bad.mp3")
        with open(bad, "wb") as f:
            f.write(b"nothing here" * 50)
        with self.assertRaises(audio.AudioError):
            audio.probe(bad)


class Model(unittest.TestCase):
    def setUp(self):
        self.p = model.empty()
        model.add_files(self.p, [{"id": f"f{i}", "path": f"/x/{i}.mp3", "duration": 10000, "tags": {}, "marks": []}
                                 for i in (10, 2, 1, 3)])
        self.c = [c["id"] for c in self.p["chapters"]]

    def order(self):
        return [f["id"] for f in self.p["files"]]

    def names(self):
        return [m["name"] for m in model.markers(self.p)]

    def test_natural_order(self):
        self.assertEqual(self.order(), ["f1", "f2", "f3", "f10"])

    def test_link_groups_files(self):
        f = self.p["files"][3]
        self.assertTrue(model.link(self.p, "f10", f["parts"][0]["id"], self.c[0]))
        self.assertEqual(self.order(), ["f1", "f10", "f2", "f3"])
        self.assertEqual(self.names(), ["1", "2", "3"])
        self.assertEqual(model.markers(self.p)[0]["end"], 20000)

    def test_named_chapter_survives(self):
        self.p["chapters"][1].update(name="Mine", auto=False)
        model.link(self.p, "f2", self.p["files"][1]["parts"][0]["id"], None)
        self.assertIn("Mine", [c["name"] for c in self.p["chapters"]])
        self.assertEqual(self.names(), ["1", "3", "10"])

    def test_move(self):
        model.move_file(self.p, "f1", 4)
        self.assertEqual(self.names(), ["2", "3", "10", "1"])
        model.move_file(self.p, "f1", 0)
        self.assertEqual(self.order(), ["f1", "f2", "f3", "f10"])
        self.assertTrue(model.move_chapter(self.p, self.c[3], 1))
        self.assertEqual(self.order(), ["f1", "f10", "f2", "f3"])
        self.assertTrue(model.move_chapter(self.p, self.c[0], 4))
        self.assertEqual(self.order(), ["f10", "f2", "f3", "f1"])

    def test_split_and_remove(self):
        c = model.split(self.p, "f2", 4000, "Half")
        self.assertEqual(self.names(), ["1", "2", "Half", "3", "10"])
        self.assertIsNone(model.split(self.p, "f2", 4100))
        model.remove_chapter(self.p, c)
        self.assertEqual(self.names(), ["1", "2", "3", "10"])
        model.remove_chapter(self.p, self.c[0])
        self.assertEqual(self.names(), ["Beginning", "2", "3", "10"])
        model.remove_file(self.p, "f1")
        self.assertEqual(self.names(), ["2", "3", "10"])

    def test_books(self):
        p, books = self.p, lambda: [(b["name"], [f["id"] for f in self.p["files"] if f["book"] == b["id"]]) for b in self.p["books"]]
        labels = lambda: [m["name"] for m in model.labelled(p)]
        b2 = model.start_book(p, "f3")
        self.assertEqual(books(), [("Book 1", ["f1", "f2"]), ("Book 2", ["f3", "f10"])])
        self.assertEqual(labels(), ["Book 1: 1", "Book 1: 2", "Book 2: 3", "Book 2: 10"])
        p["out"]["names"] = "first"
        self.assertEqual(labels(), ["Book 1: 1", "2", "Book 2: 3", "10"])
        model.move_book(p, b2, 0)
        self.assertEqual(self.order(), ["f3", "f10", "f1", "f2"])
        self.assertEqual(self.names(), ["3", "10", "1", "2"])
        model.move_file(p, "f1", 1, b2)
        self.assertEqual(books(), [("Book 2", ["f3", "f1", "f10"]), ("Book 1", ["f2"])])
        model.link(p, "f2", p["files"][3]["parts"][0]["id"], None)      # a book keeps its own mark
        self.assertEqual(self.names(), ["3", "1", "10", "Beginning"])
        model.add_files(p, [{"id": "n", "path": "/y/New.mp3", "duration": 10000, "tags": {}, "marks": []}], True)
        self.assertEqual(books()[-1], ("New", ["n"]))
        model.remove_book(p, p["books"][-1]["id"])
        model.join_book(p, b2)
        self.assertEqual((p["books"], {f["book"] for f in p["files"]}), ([], {None}))

    def test_book_detection(self):
        def f(path, album="", marks=0, **t):
            return {"id": path, "path": path, "duration": 9000, "tags": {"album": album, **t},
                    "marks": [{"start": i * 1000, "name": str(i)} for i in range(marks)]}
        names = lambda *x: [n for n, _ in model.groups(list(x))]
        self.assertEqual(names(f("/a/2.m4b", "Two", 3, part="2"), f("/a/1.m4b", "Zero", 3, part="1")), ["Zero", "Two"])
        self.assertEqual(len(names(f("/b/CD 1/1.mp3"), f("/b/CD 2/1.mp3"), f("/b/CD 2/2.mp3"))), 1)
        self.assertEqual(len(names(f("/b/1.mp3", "X"), f("/b/2.mp3", "X"))), 1)
        self.assertEqual(len(names(f("/b/1.mp3", "X"), f("/b/2.mp3", "Y"))), 1)
        p = model.empty()
        model.add_files(p, [f("/a/1.mp3", "One", series="Saga"), f("/a/2.mp3", "One", series="Saga")])
        self.assertEqual((p["books"], p["tags"]["title"]), ([], "One"))
        model.add_files(p, [f("/b/1.mp3", "Two")], True)
        self.assertEqual(([b["name"] for b in p["books"]], p["tags"]["title"]), (["One", "Two"], "Saga"))

    def test_clock(self):
        self.assertEqual([model.parse_clock(x) for x in ("1:02:03.5", "62:03", "90")], [3723500, 3723000, 90000])
        for x in ("", "a", "1:2:3:4", "1:-2", "1::2"):
            self.assertRaises(ValueError, model.parse_clock, x)


if __name__ == "__main__":
    unittest.main()
