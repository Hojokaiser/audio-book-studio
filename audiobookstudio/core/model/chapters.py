"""Chapters for a whole book at once."""
from .base import by_id, chapter, file_name, new_id
from .order import settle, used


def files_of(p, book=None):
    return [f for f in p["files"] if not book or f.get("book") == book]


def chapters_of(p, book=None):
    """The chapters these files lead to, in playing order."""
    ids = list(dict.fromkeys(a["chapter"] for f in files_of(p, book) for a in f["parts"] if a["chapter"]))
    return [by_id(p["chapters"], i) for i in ids]


def place(p, marks, book=None, snap=20000):
    """Replace the chapters of a book by these: [{start, name}], times from the start of its first file.

    A mark close to the start of a file moves there. Returns how many chapters there are now."""
    files, old = files_of(p, book), {c["id"] for c in chapters_of(p, book)}
    edges, pos = [], 0
    for f in files:
        edges.append(pos)
        pos += f["duration"]
    at = {}
    marks = sorted((m for m in marks if m["start"] < pos - 1000), key=lambda m: m["start"])
    for i, m in enumerate(marks):
        t, near = m["start"], min(edges, key=lambda e: abs(e - m["start"]))
        n = marks[i + 1]["start"] - t if i + 1 < len(marks) else pos - t
        if i == 0:
            t = 0
        elif abs(near - t) <= min(snap, max(n / 3, 1000)) and near not in at:
            t = near
        if all(abs(t - x) >= 500 for x in at):
            at[t] = chapter(m["name"], False)
    now = None
    for f, start in zip(files, edges):
        f["parts"] = []
        for t in sorted(t for t in at if start <= t < start + f["duration"]):
            if t > start and not f["parts"]:
                f["parts"].append({"id": new_id(), "start": 0, "chapter": now})
            now = at[t]["id"]
            f["parts"].append({"id": new_id(), "start": t - start, "chapter": now})
        if not f["parts"]:
            f["parts"].append({"id": new_id(), "start": 0, "chapter": now})
    p["chapters"] = [c for c in p["chapters"] if c["id"] not in old or c["id"] in used(p)] + [at[t] for t in sorted(at)]
    settle(p)
    return len(at)


def per_file(p, book=None):
    """One chapter for each file, named after its title or file name."""
    files, pos, marks = files_of(p, book), 0, []
    titles = [f["tags"].get("title", "") for f in files]
    distinct = len(files) > 1 and all(titles) and len(set(titles)) == len(titles)
    for f, t in zip(files, titles):
        marks.append({"start": pos, "name": t if distinct else file_name(f["path"])})
        pos += f["duration"]
    return place(p, marks, book, 0)


def rename_all(p, names, book=None):
    """Names in playing order. Chapters without one keep theirs."""
    for c, n in zip(chapters_of(p, book), names):
        c.update(name=n, auto=False)
