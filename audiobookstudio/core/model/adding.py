"""New files: their order, their books and their first chapters."""
import os
import re

from .base import FIELDS, chapter, file_name, natural, new_id
from .chapters import place
from .order import settle


def in_order(files):
    """A new batch by disc and track number if every file has one, else by file name."""
    def number(f, k):
        m = re.match(r"\d+", f["tags"].get(k, ""))
        return int(m[0]) if m else None
    keys = [(number(f, "disc") or 0, number(f, "track")) for f in files]
    if all(k[1] is not None for k in keys) and len(set(keys)) == len(keys):
        return [f for _, f in sorted(zip(keys, files), key=lambda x: x[0])]
    return sorted(files, key=lambda f: natural(f["path"]))


DISC = re.compile(r"[\s,:_-]*[(\[]?\b(cd|dis[ck]|part|side)\s*\d+[)\]]?$", re.I)


def folder(f):
    """Name of the folder a file is in, looking past 'CD 1' and the like."""
    d = os.path.dirname(f["path"])
    if DISC.sub("", os.path.basename(d)) == "":
        d = os.path.dirname(d)
    return DISC.sub("", os.path.basename(d))


def groups(files):
    """Split a batch into books: [(name, files)]. One group means it is a single book."""
    albums = [DISC.sub("", f["tags"].get("album", "")) for f in files]
    whole = all(len(f["marks"]) > 1 for f in files)         # finished books with chapters inside
    names = albums if all(albums) and len(set(albums)) > 1 else \
        [f["tags"].get("title") or file_name(f["path"]) for f in files] if whole and not all(albums) else \
        [folder(f) for f in files] if not all(albums) else albums
    out = {}
    for n, f in zip(names, files):
        out.setdefault(n, []).append(f)
    if len(out) == len(files) and not whole:                # single tracks, not books
        return [(names[0], files)]

    def place(item):
        m = re.match(r"\d+", item[1][0]["tags"].get("part", ""))
        return int(m[0]) if m else None
    order = [place(x) for x in out.items()]
    if None not in order and len(set(order)) == len(order):
        return sorted(out.items(), key=place)
    return sorted(out.items(), key=lambda x: natural(min((f["path"] for f in x[1]), key=natural)))


def add_files(p, files, as_book=False):
    """Add probed files at the end. Several books at once, or as_book, become books of their own."""
    parts = groups(files)
    if len(parts) == 1 and not as_book:
        add_batch(p, files, p["books"][-1]["id"] if p["books"] else None)
        return settle(p)
    title = p["tags"].get("title", "")
    if p["files"] and not p["books"]:                       # what is here already becomes the first book
        b = {"id": new_id(), "name": title or "Book 1"}
        p["books"].append(b)
        for f in p["files"]:
            f["book"] = b["id"]
    for name, group in parts:
        if len(parts) == 1 and not group[0]["tags"].get("album"):
            name = file_name(group[0]["path"]) if len(group) == 1 else name
        b = {"id": new_id(), "name": name or f"Book {len(p['books']) + 1}"}
        p["books"].append(b)
        add_batch(p, group, b["id"])
    if len(p["books"]) > 1 and p["tags"].get("title", "") in ("", *[b["name"] for b in p["books"]], *[
            f["tags"].get("album", "") for f in p["files"]]):
        p["tags"]["title"] = p["tags"].get("series", "")    # the title of one book is not that of all
        p["tags"].pop("part", None)
    settle(p)


def add_batch(p, files, book):
    """One chapter for each file, or for each chapter inside it."""
    files = in_order(files)
    titles = [f["tags"].get("title", "") for f in files]
    distinct = all(titles) and len(set(titles)) == len(titles)
    for f, title in zip(files, titles):
        marks = f.pop("marks")
        if len(marks) < 2:
            marks = [{"start": 0, "name": title if distinct and len(files) > 1 else file_name(f["path"])}]
        f["parts"], f["book"] = [], book
        for m in marks:
            c = chapter(m["name"])
            p["chapters"].append(c)
            f["parts"].append({"id": new_id(), "start": m["start"], "chapter": c["id"]})
        f["parts"][0]["start"] = 0
        p["files"].append(f)
        for k, _ in FIELDS:
            v = f["tags"].get("album" if k == "title" else k, "")
            if not v and k == "title" and len(files) == 1:
                v = title
            if v and not p["tags"].get(k):
                p["tags"][k] = v
        if f.get("cover") and not p["cover"]:
            p["cover"] = f["cover"]
