"""Lets the tests run against the Odin version: ABS_ODIN=$PWD/odin/bin/audio-book-studio tests/run.sh

Every core function the tests call is replaced by a call of that program. The checks stay the same.
"""
import json
import os
import subprocess
import sys

from audiobookstudio.core import audio, encoders, lookup, model

EXE = os.path.abspath(os.environ["ABS_ODIN"])


def ask(do, error=audio.AudioError, **q):
    r = subprocess.run([EXE, "--call"], input=json.dumps({"do": do, **q}), capture_output=True, text=True)
    if r.returncode or not r.stdout:
        raise RuntimeError(f"{do}: {r.returncode} {r.stderr[-800:]}")
    a = json.loads(r.stdout)
    if a["error"] == "cancelled":
        raise audio.Cancelled
    if a["error"]:
        raise error(a["error"])
    return a


def back(p, new):
    """Change the project in place, keeping the same objects, as the Python version does."""
    for f in new["files"]:
        f["book"], f["cover"] = f["book"] or None, f["cover"] or None
        for a in f["parts"]:
            a["chapter"] = a["chapter"] or None
    old = {x["id"]: x for k in ("files", "chapters", "books") for x in p.get(k) or []}
    for k in ("files", "chapters", "books"):
        l = []
        for x in new[k] or []:
            o = old.get(x["id"], x)
            o.update(x)
            l.append(o)
        new[k] = l
    new["cover"] = new["cover"] or None
    p.clear()
    p.update(new)


def change(do, *names, **fixed):
    def fn(p, *args, **kw):
        a = ask(do, p=p, **fixed, **dict(zip(names, args)), **kw)
        back(p, a["p"])
        return a["r"] if a["r"] != "" else None
    return fn


def read(do, *names):
    return lambda *args: ask(do, **dict(zip(names, args)))["r"]


def probe(path):
    f = ask("probe", path=path)["r"]
    f["cover"] = f["cover"] or None
    f["marks"] = f["marks"] or []
    return f


def export(p, dest, tell):
    stop = 9
    try:
        tell(1.0, "")
    except audio.Cancelled:
        stop = 0.01
    return ask("export", p=p, path=dest, stop=stop, n=audio.encoding.PIECE)["r"]


class Pieces:
    def __init__(self, f, pl, *_):
        self.cut = ask("cut", p={"files": [f], "out": {"format": "m4b", "copy": False, "encoder": "exhale"}}, files=[f],
                       n=audio.encoding.PIECE)["r"]


def web():
    """The tests put recorded answers in place of the internet. Ask them for each address and pass those on."""
    import urllib.error
    out = []
    for key, mod, url, q in (("catalog/products", "audible", "https://api/1.0/catalog/products", {}),
                             ("chapter_info", "searching", "https://api/content", {"response_groups": "chapter_info"}),
                             ("librivox", "librivox", "https://librivox.org/api", {}),
                             ("search.json", "openlibrary", "https://openlibrary.org/search.json", {}),
                             ("editions", "openlibrary", "https://openlibrary.org/works/OL1W/editions.json", {})):
        try:
            text = json.dumps(sys.modules["audiobookstudio.core.lookup." + mod].fetch(url, **q))
        except urllib.error.HTTPError as e:
            text = str(e.code)
        except urllib.error.URLError:
            text = "-"
        out.append({"has": key, "text": text})
    return out


def search(title, author="", store="com", length=0):
    a = ask("search", web=web(), name=title, extra=author, to=store, n=length)["r"]
    return a["list"] or [], a["bad"] or []


def details(r):
    a = ask("details", web=web(), result=r)["r"]
    a["lists"] = [(x["label"], x["marks"], x["timed"]) for x in a["lists"]]
    return a


def groups(files):
    return [(n, None) for n in ask("groups", files=files)["r"]]


def summary(p, pl):
    return tuple(ask("summary", p=p)["r"])


def install():
    model.add_files = change("add_files", "files", "flag")
    model.link = change("link", "id", "part", "to")
    model.move_file = change("move_file", "id", "n", "book")
    model.remove_file = change("remove_file", "id")
    model.move_chapter = change("move_chapter", "id", "n")
    model.remove_chapter = change("remove_chapter", "id")
    model.split = change("split", "id", "n", "name")
    model.start_book = change("start_book", "id", "name")
    model.move_book = change("move_book", "id", "n")
    model.join_book = change("join_book", "id")
    model.remove_book = change("remove_book", "id")
    model.place = change("place", "marks", "book", "m")
    model.per_file = change("per_file", "book")
    model.rename_all = change("rename_all", "names", "book")
    model.markers = read("markers", "p")
    model.labelled = read("labelled", "p")
    model.notes = read("notes", "p")
    model.groups = groups
    model.parse_clock = lambda x: ask("parse_clock", ValueError, name=x)["r"]
    audio.probe, audio.export, audio.Pieces, audio.summary = probe, export, Pieces, summary
    audio.plan = read("plan", "p")
    audio.check = read("check", "p", "path")
    audio.silences = lambda path, dur, pause, apart, _: ask("silences", path=path, m=dur, x=pause, n=apart)["r"]
    audio.places = lambda files, n, _: ask("places", files=files, n=n)["r"]
    encoders.choose = lambda tool, path: ask("choose", encoders.EncoderError, name=tool, path=path)["r"]
    encoders.forget = lambda tool: ask("forget", name=tool) and None
    encoders.path = lambda tool: ask("encoder_path", name=tool)["r"] or None
    lookup.search, lookup.details = search, details
    lookup.best = lambda lists, n: ask("best", lists=[{"label": a, "marks": b, "timed": c} for a, b, c in lists], n=n)["r"]
    lookup.contents = lambda toc: ask("contents", extra=json.dumps(toc))["r"] or []
    lookup.merge = lambda marks, names: ask("merge", marks=marks, names=names)["r"] or None
    lookup.guess = lambda files: tuple(ask("guess", files=files)["r"])
