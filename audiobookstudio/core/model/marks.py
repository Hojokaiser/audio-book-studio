"""The chapter marks of the finished file, and hints."""
from .base import by_id
from .order import used


def markers(p, lengths=None):
    """The chapter marks of the finished file: [{id, name, book, start, end}].

    lengths: exact file lengths by id, once they are known."""
    out, pos = [], 0
    names = {c["id"]: c["name"] for c in p["chapters"]}
    any_marks = any(a["chapter"] for f in p["files"] for a in f["parts"])
    for f in p["files"]:
        n, book = (lengths or {}).get(f["id"], f["duration"]), f.get("book")
        for a in f["parts"]:
            new = not out or out[-1]["book"] != book        # a book always starts with a mark
            if a["start"] < n and any_marks and (new or a["chapter"] and out[-1]["id"] != a["chapter"]):
                out.append({"id": a["chapter"], "name": names.get(a["chapter"], "Beginning"), "book": book,
                            "start": pos + a["start"]})
        pos += n
    for m, end in zip(out, [x["start"] for x in out[1:]] + [pos]):
        m["end"] = end
    return out


def label(p, m, first):
    """The name of a mark as players show it. Most show one flat list, so the book goes into the name."""
    b = by_id(p["books"], m["book"])
    how = p["out"]["names"]
    if not b or how == "plain" or how == "first" and not first:
        return m["name"]
    return b["name"] if m["name"] in ("", b["name"]) else f"{b['name']}: {m['name']}"


def labelled(p, lengths=None):
    """markers() with the final names."""
    out, last = markers(p, lengths), None
    for m in out:
        m["name"], last = label(p, m, m["book"] != last), m["book"]
    return out


def notes(p):
    """Things worth a look before exporting. None of them stop the export."""
    out, u, ms = [], used(p), markers(p)
    loose = sum(1 for f in p["files"] for a in f["parts"] if not a["chapter"])
    if loose:
        out.append(f"{loose} not connected. The audio is kept and plays on in the chapter before it.")
    spare = sum(c["id"] not in u for c in p["chapters"])
    if spare:
        out.append(f"{spare} unused chapter{'s' * (spare > 1)} will be left out.")
    ids = [m["id"] for m in ms if m["id"]]
    for c in p["chapters"]:
        if ids.count(c["id"]) > 1:
            out.append(f"“{c['name']}” is not in one piece, so it gets {ids.count(c['id'])} marks.")
        if not c["name"].strip():
            out.append("A chapter has no name.")
    if not p["tags"].get("title"):
        out.append("The book has no title. Add one under Tags.")
    return out
