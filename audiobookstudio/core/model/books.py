"""Changes to whole books."""
from .base import by_id, new_id
from .editing import remove_file
from .order import settle


def move_book(p, bid, to):
    """Put a book with all its files before the one now at index `to`."""
    b = by_id(p["books"], bid)
    i = p["books"].index(b)
    p["books"].insert(to, b)
    del p["books"][i if to > i else i + 1]
    order = [x["id"] for x in p["books"]]
    p["files"].sort(key=lambda f: order.index(f["book"]))
    settle(p)


def start_book(p, fid, name=None):
    """Start a new book at this file, with the files after it in the same book."""
    if not p["books"]:
        p["books"].append({"id": new_id(), "name": "Book 1"})
        for f in p["files"]:
            f["book"] = p["books"][0]["id"]
    f = by_id(p["files"], fid)
    b = {"id": new_id(), "name": name or f"Book {len(p['books']) + 1}"}
    p["books"].append(b)
    i, old = p["files"].index(f), f["book"]
    for x in p["files"][i:]:
        if x["book"] == old:
            x["book"] = b["id"]
    settle(p)
    return b["id"]


def join_book(p, bid):
    """Undo a division: the files go to the book before it. The last book left means no books."""
    i = p["books"].index(by_id(p["books"], bid))
    to = p["books"][i - 1 if i else 1]["id"] if len(p["books"]) > 1 else None
    for f in p["files"]:
        if f["book"] == bid:
            f["book"] = to
    del p["books"][i]
    if len(p["books"]) == 1 and to:
        p["books"] = []
    if not p["books"]:
        for f in p["files"]:
            f["book"] = None
    settle(p)


def remove_book(p, bid):
    for f in [f for f in p["files"] if f["book"] == bid]:
        remove_file(p, f["id"])
