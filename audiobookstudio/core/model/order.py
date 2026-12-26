"""Keeps files, books and chapters in one order."""
from .base import by_id


def used(p):
    """Chapter id to the parts that lead to it, in playing order."""
    out = {}
    for f in p["files"]:
        for a in f["parts"]:
            if a["chapter"]:
                out.setdefault(a["chapter"], []).append((f, a))
    return out


def settle(p):
    """Files of a book stay together, and chapters follow the playing order.

    Unused chapters stay behind their neighbour."""
    if p["books"]:
        ids, order, last = {b["id"] for b in p["books"]}, [], p["books"][0]["id"]
        for f in p["files"]:
            if f.get("book") not in ids:
                f["book"] = last
            last = f["book"]
            if last not in order:
                order.append(last)
        p["files"].sort(key=lambda f: order.index(f["book"]))
        p["books"] = [by_id(p["books"], i) for i in order]
    rank = {c: i for i, c in enumerate(used(p))}
    last, keys = -1, {}
    for c in p["chapters"]:
        last = keys[c["id"]] = rank.get(c["id"], last)
    p["chapters"].sort(key=lambda c: (keys[c["id"]], c["id"] not in rank))


def tidy(p, ids):
    """Drop these chapters if nothing leads to them and nobody named them."""
    u = used(p)
    p["chapters"] = [c for c in p["chapters"] if c["id"] not in ids or c["id"] in u or not c["auto"]]
