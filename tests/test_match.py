"""Only in the Odin version: choosing the source, comparing chapters by length, and taking over only what is ticked."""
import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
ODIN = "ABS_ODIN" in os.environ
if ODIN:
    from odin_core import ask
from audiobookstudio.core import model  # noqa: E402

RELEASES = {"releases": [{"id": "aa-1", "title": "The Trip", "date": "1988-02", "text-representation": {"language": "eng"},
    "artist-credit": [{"name": "Ann Writer", "joinphrase": " read by "}, {"name": "Rita Reader"}], "label-info": [{"label": {"name": "Big Tapes"}}]},
    {"id": "../evil", "title": "The Trip"}]}
TRACKS = {"media": [{"tracks": [{"title": "One, Part 1", "length": 60000}, {"title": "One, Part 2", "length": 30000}]},
                    {"tracks": [{"title": "Two", "length": 100000}, {"title": "Area 51", "recording": {"length": 50000}}]}]}


def web(**q):
    d = {"librivox": "404", "catalog/products": '{"products": []}', "release?": json.dumps(RELEASES), "release/aa-1": json.dumps(TRACKS),
         "search.json": json.dumps({"docs": [{"key": "/works/OL1W", "title": "The Trip", "author_name": ["Ann Writer"], "first_publish_year": 1950, "cover_i": 7}]}),
         "editions": json.dumps({"entries": [{"table_of_contents": ["Leaving", "The Road", "Home"]}]})}
    d.update(q)
    return [{"has": k, "text": v} for k, v in d.items()]


def find(source, **q):
    a = ask("search", web=web(**q), name="The Trip", extra="Ann Writer", to="com", n=240000, id=source)["r"]
    return a["list"] or [], a["bad"] or []


@unittest.skipUnless(ODIN, "only in the Odin version")
class Match(unittest.TestCase):
    def order(self, mine, found, timed=True):
        """found: (name, length)"""
        at, marks = 0, []
        for name, n in found:
            marks.append({"start": at, "name": name})
            at += n
        a = ask("arrange", places=mine, marks=marks, n=at, flag=timed)["r"]
        return a["order"], a["share"]

    def test_same_lengths(self):
        self.assertEqual(self.order([60000, 90000], [("A", 61000), ("B", 88000)]), ([0, 1], 100))

    def test_credits_are_skipped(self):
        self.assertEqual(self.order([600000, 900000, 300000], [("Opening Credits", 20000), ("A", 601000), ("B", 903000), ("C", 299000), ("End Credits", 40000)]),
                         ([1, 2, 3], 100))

    def test_one_of_mine_is_not_there(self):
        self.assertEqual(self.order([30000, 600000, 900000], [("A", 600000), ("B", 900000)]), ([-1, 0, 1], 98))

    def test_left_over_ones_follow(self):
        order, share = self.order([600000, 900000], [("A", 600000), ("X", 400000), ("B", 900000)])
        self.assertEqual((order, share), ([0, 2, 1], 100))

    def test_other_recording(self):
        self.assertEqual(self.order([600000, 900000], [("A", 800000), ("B", 1200000)]), ([0, 1], 0))

    def test_without_lengths(self):
        self.assertEqual(self.order([600000, 900000], [("A", 0), ("B", 0), ("C", 0)], False), ([0, 1, 2], 0))

    def test_musicbrainz(self):
        r, bad = find("musicbrainz")
        self.assertEqual((len(r), bad), (1, []))                      # an id that is none is dropped
        t = r[0]["tags"]
        self.assertEqual((t["author"], t["narrator"], t["year"], t["publisher"], t["language"]), ("Ann Writer", "Rita Reader", "1988", "Big Tapes", "English"))
        d = ask("details", web=web(), result=r[0])["r"]
        self.assertEqual((d["length"], [(m["name"], m["start"]) for m in d["lists"][0]["marks"]], d["lists"][0]["timed"]),
                         (240000, [("One", 0), ("Two", 90000), ("Area 51", 190000)], True))

    def test_open_library(self):
        r, _ = find("openlibrary")
        self.assertEqual((r[0]["tags"], r[0]["cover"]), ({"title": "The Trip", "author": "Ann Writer", "year": "1950"}, "https://covers.openlibrary.org/b/id/7-L.jpg"))
        d = ask("details", web=web(), result=r[0])["r"]
        self.assertEqual([(m["name"]) for m in d["lists"][0]["marks"]], ["Leaving", "The Road", "Home"])
        self.assertFalse(d["lists"][0]["timed"])

    def test_automatic_goes_on(self):
        r, bad = find("auto")
        self.assertEqual(([x["source"] for x in r], bad), (["MusicBrainz"], []))
        there = json.dumps({"products": [{"asin": "B1", "title": "The Trip", "runtime_length_min": 4}]})
        r, _ = find("auto", **{"catalog/products": there})
        self.assertEqual([x["source"] for x in r], ["Audible"])       # one that fits, so nobody else is asked

    def test_one_source_only(self):
        self.assertEqual(find("librivox"), ([], []))
        self.assertEqual(find("musicbrainz", **{"release?": "-"}), ([], ["MusicBrainz: no connection"]))

    def test_only_what_is_ticked(self):
        p = model.empty()
        model.add_files(p, [{"id": model.new_id(), "path": f"/b/{i}.mp3", "duration": 60000, "tags": {}, "marks": []} for i in (1, 2, 3)])
        r = {"source": "Audible", "id": "B1", "tags": {"title": "The Trip", "author": "Ann", "year": "1950"}}
        lists = [{"label": "x", "marks": [{"start": 0, "name": "A"}], "timed": False}]
        q = ask("take", p=p, result=r, extra="tags")["p"]
        self.assertEqual((q["tags"], q["more"], [c["name"] for c in q["chapters"]]), ({"title": "The Trip", "author": "Ann"}, [], ["1", "2", "3"]))
        q = ask("take", p=p, result=r, extra="more", lists=lists, names=["A", "", "C", "Rest"], n=3)["p"]
        self.assertEqual((q["tags"], q["more"], [c["name"] for c in q["chapters"]]), ({"year": "1950"}, [{"name": "ASIN", "value": "B1"}], ["A", "2", "C", "Rest"]))


if __name__ == "__main__":
    unittest.main()
