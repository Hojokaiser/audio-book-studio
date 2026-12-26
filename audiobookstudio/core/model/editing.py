"""Changes to single files and chapters."""
from .base import by_id, chapter, file_name, new_id
from .order import settle, tidy, used


def link(p, fid, pid, cid):
    """Lead a part to a chapter: an id, "new", or None. Returns True if the file moved."""
    f = by_id(p["files"], fid)
    a = by_id(f["parts"], pid)
    old, moved = a["chapter"], False
    if cid == old:
        return False
    if cid == "new":
        c = chapter(file_name(f["path"]) if len(f["parts"]) == 1 else "New chapter")
        p["chapters"].append(c)
        cid = c["id"]
    elif cid and len(f["parts"]) == 1:          # files of one chapter play in a row
        at = [i for i, x in enumerate(p["files"]) if any(y["chapter"] == cid for y in x["parts"])]
        i = p["files"].index(f)
        if at and i not in (at[0] - 1, at[-1] + 1) and not at[0] < i < at[-1]:
            p["files"].remove(f)
            p["files"].insert(at[0] if i < at[0] else at[-1] + 1, f)
            moved = True
        if at:
            f["book"] = next(x for x in p["files"] if x is not f and any(y["chapter"] == cid for y in x["parts"])).get("book")
    a["chapter"] = cid
    tidy(p, {old})
    settle(p)
    return moved


def move_file(p, fid, to, book=None):
    """Put a file before the one now at index `to`, into this book if one is given."""
    f = by_id(p["files"], fid)
    i = p["files"].index(f)
    p["files"].insert(to, f)
    del p["files"][i if to > i else i + 1]
    if book:
        f["book"] = book
    settle(p)


def move_chapter(p, cid, to):
    """Move a chapter by moving its files. False if a file is shared with another chapter."""
    u = used(p)
    mine = [f for f in p["files"] if any(a["chapter"] == cid for a in f["parts"])]
    if not mine or any(a["chapter"] != cid for f in mine for a in f["parts"]):
        return False
    after = next((c["id"] for c in p["chapters"][to:] if c["id"] in u and c["id"] != cid), None)
    rest = [f for f in p["files"] if f not in mine]
    at = rest.index(u[after][0][0]) if after else len(rest)
    if after and rest[at]["parts"][0]["chapter"] != after:
        return False                            # that place is in the middle of a file
    near = [f.get("book") for f in rest[max(0, at - 1):at + 1]]
    for f in mine:
        if near and f.get("book") not in near:
            f["book"] = near[-1]
    p["files"] = rest[:at] + mine + rest[at:]
    settle(p)
    return True


def remove_file(p, fid):
    f = by_id(p["files"], fid)
    p["files"].remove(f)
    tidy(p, {a["chapter"] for a in f["parts"]})
    settle(p)


def remove_chapter(p, cid):
    """The audio stays and plays on in the chapter before it."""
    for f in p["files"]:
        gone = [a for a in f["parts"] if a["chapter"] == cid]
        for a in gone:
            if a["start"] == 0:
                a["chapter"] = None
            else:
                f["parts"].remove(a)
    p["chapters"] = [c for c in p["chapters"] if c["id"] != cid]
    settle(p)


def split(p, fid, ms, name=None):
    """Start a new chapter inside a file. Returns its id, or None if there is a mark already."""
    f = by_id(p["files"], fid)
    if not 0 < ms < f["duration"] - 500 or any(abs(a["start"] - ms) < 500 for a in f["parts"]):
        return None
    k = sum(a["start"] < ms for a in f["parts"])
    c = chapter(name or f"Chapter {len(p['chapters']) + 1}")
    p["chapters"].append(c)
    f["parts"].insert(k, {"id": new_id(), "start": ms, "chapter": c["id"]})
    settle(p)
    return c["id"]


def remove_part(p, fid, pid):
    f = by_id(p["files"], fid)
    a = by_id(f["parts"], pid)
    f["parts"].remove(a)
    tidy(p, {a["chapter"]})
    settle(p)
