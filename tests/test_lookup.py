"""Chapters for a whole book, and the lookup with recorded answers instead of the internet."""
import io
import os
import sys
import unittest
import urllib.error
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from test_engine import Engine, ff  # noqa: E402
from audiobookstudio.core import audio, lookup, model  # noqa: E402

BASE = Engine                   # not run again here
del Engine
AUDIBLE = {"products": [
    {"asin": "B1", "title": "The Trip", "subtitle": "A <b>Tale</b>", "authors": [{"name": "Ann Writer"}, {"name": "Tom T - translator"}],
     "narrators": [{"name": "Rita Reader"}], "runtime_length_min": 60, "release_date": "2020-01-02", "language": "english",
     "series": [{"title": "Trips", "sequence": "2"}], "product_images": {"500": "https://x/5.jpg", "1024": "https://x/1.jpg"},
     "publisher_summary": "<p>One &amp; two.</p><p>Three.</p>"},
    {"asin": "B2", "title": "The Trip", "runtime_length_min": 600}, {"asin": "B3"}]}
CHAPTERS = {"content_metadata": {"chapter_info": {"runtime_length_ms": 3600000, "brandIntroDurationMs": 2000, "chapters": [
    {"start_offset_ms": 0, "title": "Opening Credits"}, {"start_offset_ms": 20000, "title": "Chapter 1"},
    {"start_offset_ms": 900000, "title": "Chapter 2"}, {"start_offset_ms": 1800000, "title": "Chapter 3"}]}}}
TOC = [{"title": "List of Maps"}, {"label": "Chapter 1", "title": "Leaving"}, {"label": "Chapter 2", "title": "The Road"},
       {"label": "Chapter 3", "title": "Home"}]


def answer(url, **q):
    if "catalog/products" in url:
        return AUDIBLE
    if "chapter" in q.get("response_groups", ""):
        return CHAPTERS
    if "librivox" in url:
        raise urllib.error.HTTPError(url, 404, "", {}, io.BytesIO())
    if "search.json" in url:
        return {"docs": [{"key": "/works/OL1W"}]}
    if "editions" in url:
        return {"entries": [{"table_of_contents": TOC, "languages": [{"key": "/languages/eng"}]}, {}]}
    raise AssertionError(url)


def online(fn):
    # the packages export functions of the same name, so take the modules themselves
    mods = [sys.modules["audiobookstudio.core.lookup." + m] for m in ("audible", "librivox", "openlibrary", "searching")]
    for m in mods:
        fn = mock.patch.object(m, "fetch", answer)(fn)
    return fn


def project(*lengths):
    p = model.empty()
    model.add_files(p, [{"id": model.new_id(), "path": f"/b/{i}.mp3", "duration": n, "tags": {}, "marks": []}
                        for i, n in enumerate(lengths, 1)])
    return p


def marks(p):
    return [(m["name"], m["start"]) for m in model.markers(p)]


class Lookup(unittest.TestCase):
    @online
    def test_search_and_details(self):
        r, bad = lookup.search("The Trip", "Ann Writer", "com", 600 * 60000)
        self.assertEqual(([x["id"] for x in r], bad), (["B2", "B1"], []))       # the one of the same length comes first
        t = r[1]["tags"]
        self.assertEqual((t["author"], t["narrator"], t["series"], t["part"], t["year"], t["description"]),
                         ("Ann Writer", "Rita Reader", "Trips", "2", "2020", "One & two.\n\nThree."))
        d = lookup.details(r[1])
        self.assertEqual([[m["name"] for m in x[1]] for x in d["lists"]], [
            ["Opening Credits", "Chapter 1", "Chapter 2", "Chapter 3"],
            ["Opening Credits", "Chapter 1: Leaving", "Chapter 2: The Road", "Chapter 3: Home"]])
        self.assertEqual(lookup.best(d["lists"], 4), 1)
        self.assertEqual(d["lists"][1][1][2]["start"], 900000)

    def test_no_connection(self):
        def gone(*_, **__):
            raise urllib.error.URLError("x")
        with mock.patch.object(sys.modules["audiobookstudio.core.lookup.audible"], "fetch", gone), \
                mock.patch.object(sys.modules["audiobookstudio.core.lookup.librivox"], "fetch", gone):
            self.assertEqual(lookup.search("x"), ([], ["Audible: no connection", "LibriVox: no connection"]))

    def test_printed_contents(self):
        self.assertEqual(lookup.contents(TOC), ["Leaving", "The Road", "Home"])
        self.assertEqual(lookup.contents(["1. The Boy --", "2. The Glass --", "3. The Letters"]), ["The Boy", "The Glass", "The Letters"])
        self.assertEqual(lookup.contents(["Civil War", "Mild Days", "I Am Here"]), ["Civil War", "Mild Days", "I Am Here"])
        self.assertEqual(lookup.contents(["Chapter 1", "Chapter 2", "Chapter 3"]), [])
        self.assertEqual(lookup.contents([{"title": ""}] * 5), [])
        self.assertIsNone(lookup.merge([{"start": 0, "name": "Chapter 1"}], ["A", "B"]))

    def test_guess(self):
        f = {"path": "/x/Ann Writer - The Trip (Unabridged)/01.mp3", "tags": {}}
        self.assertEqual(lookup.guess([f, f]), ("The Trip", "Ann Writer"))
        f = {"path": "/x/y.mp3", "tags": {"album": "Trip [Unabridged]", "author": "Ann"}}
        self.assertEqual(lookup.guess([f, f]), ("Trip", "Ann"))


class Placing(unittest.TestCase):
    def test_times_across_files(self):
        p = project(600000, 600000, 600000)
        n = model.place(p, [{"start": s, "name": x} for s, x in ((3000, "A"), (300000, "B"), (1195000, "C"), (9999999, "D"))])
        self.assertEqual((n, marks(p)), (3, [("A", 0), ("B", 300000), ("C", 1200000)]))   # C moved to its file
        self.assertEqual([c["name"] for c in p["chapters"]], ["A", "B", "C"])
        self.assertEqual([len(f["parts"]) for f in p["files"]], [2, 1, 1])
        self.assertEqual(model.notes(p)[:-1], [])                                         # nothing loose or unused
        self.assertEqual(model.per_file(p), 3)
        self.assertEqual(marks(p), [("1", 0), ("2", 600000), ("3", 1200000)])

    def test_credits_and_first_chapter_do_not_collide(self):
        p = project(600000, 600000)
        model.place(p, [{"start": 0, "name": "Credits"}, {"start": 9000, "name": "One"}, {"start": 600500, "name": "Two"}])
        self.assertEqual(marks(p), [("Credits", 0), ("One", 9000), ("Two", 600000)])

    def test_only_one_book_changes(self):
        p = project(100000, 100000)
        b = model.start_book(p, p["files"][1]["id"], "Second")
        model.place(p, [{"start": 0, "name": "X"}, {"start": 50000, "name": "Y"}], b)
        self.assertEqual(marks(p), [("1", 0), ("X", 100000), ("Y", 150000)])
        model.rename_all(p, ["Z"], b)
        self.assertEqual(marks(p)[1][0], "Z")


class Amount(BASE):
    """Real sound with pauses."""
    def talk(self, name, *pauses):
        """Ten seconds of tone, a pause of each given length, and ten seconds of tone after each."""
        src = [f"sine=f=300:r=22050:d=10[t{i}];anullsrc=r=22050:cl=mono:d={x}[s{i}]" for i, x in enumerate(pauses)]
        flow = "".join(f"[t{i}][s{i}]" for i in range(len(pauses)))
        out = os.path.join(self.d, name)
        ff("-filter_complex", ";".join(src + [f"sine=f=300:r=22050:d=10[e];{flow}[e]concat=n={2 * len(pauses) + 1}:v=0:a=1"]), out)
        return audio.probe(out)

    def test_longest_pauses_win(self):
        f = self.talk("a.mp3", 1, 3, 1.2, 4)
        at = audio.places([f], 3, lambda *_: None)
        self.assertEqual(len(at), 3)
        for a, b in zip(at, (0, 24, 49.2)):     # where the tone comes back after the long ones
            self.assertAlmostEqual(a / 1000, b - .4 if b else 0, delta=.3)
        p = model.empty()
        model.add_files(p, [f])
        model.place(p, [{"start": t, "name": f"Chapter {i}"} for i, t in enumerate(at, 1)], None, 0)
        _, g = self.export(p, "o.mp3")
        self.assertEqual([m["name"] for m in g["marks"]], ["Chapter 1", "Chapter 2", "Chapter 3"])
        self.assertAlmostEqual(g["marks"][2]["start"], at[2], delta=60)

    def test_fewer_chapters_than_files(self):
        fs = [self.talk(f"{i}.mp3", 1) for i in range(4)]
        at = audio.places(fs, 2, lambda *_: None)
        starts = [sum(f["duration"] for f in fs[:i]) for i in range(4)]
        self.assertEqual((at[0], len(at), at[1] in starts), (0, 2, True))


for n in [n for n in dir(BASE) if n.startswith("test_")]:       # inherited helpers only
    setattr(Amount, n, None)

if __name__ == "__main__":
    unittest.main()
