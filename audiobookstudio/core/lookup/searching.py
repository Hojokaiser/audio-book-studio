"""Searches all sources, and gets the chapters of one edition."""
import re
from concurrent.futures import ThreadPoolExecutor

from .. import model
from .audible import audible
from .librivox import librivox
from .names import merge
from .openlibrary import printed
from .web import fetch, line, why


def search(title, author="", store="com", length=0):
    """Editions of a book, those as long as the user's files first, and what went wrong: (list, [message])."""
    title, author, out, bad = title.strip(), author.strip(), [], []
    jobs = [("Audible", lambda: audible(title, author, store)), ("LibriVox", lambda: librivox(title, author))]
    with ThreadPoolExecutor(2) as pool:
        for name, j in [(n, pool.submit(f)) for n, f in jobs]:
            try:
                out += j.result()
            except (OSError, ValueError, KeyError, TypeError, AttributeError) as e:
                bad.append(f"{name}: {why(e)}")
    out.sort(key=lambda r: not same(r["length"], length))       # stable: otherwise in the order of the source
    return out, bad


def same(a, b):
    """Is this the same recording? Audible counts whole minutes, and shops add a few seconds of their own."""
    return bool(a and b) and abs(a - b) <= max(90_000, 0.004 * b)


def details(r):
    """Chapters of one search result: {"marks": [{start, name}], "length", "intro", "lists": [(label, marks, timed)]}."""
    t = r["tags"]
    with ThreadPoolExecutor(2) as pool:
        toc = pool.submit(printed, re.sub(r"\s*[(:].*", "", t["title"]) or t["title"], t["author"].split(",")[0])
        marks, length, intro = r.get("chapters"), r["length"], 0
        try:
            if marks is None:
                c = fetch(f"https://api.audible.{r['store']}/1.0/content/{r['id']}/metadata", response_groups="chapter_info",
                          chapter_titles_type="Flat")["content_metadata"]["chapter_info"]
                marks = [{"start": x["start_offset_ms"], "name": line(x["title"])} for x in c.get("chapters") or []]
                length, intro = c.get("runtime_length_ms") or length, c.get("brandIntroDurationMs") or 0
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            marks = []                          # some editions have none; the printed names may still help
        try:
            lists = toc.result()
        except (OSError, ValueError, KeyError, TypeError, AttributeError):
            lists = []
    out = [(f"{r['source']}, this edition", marks, True)] if marks else []
    lang = {"English": "eng", "German": "ger", "French": "fre", "Italian": "ita", "Spanish": "spa", "Portuguese": "por"}.get(t["language"])
    lists.sort(key=lambda x: bool(lang and x["language"] and x["language"] != lang))
    for x in lists[:5]:
        m = merge(marks, x["names"])
        where = f"Printed book{' (' + x['language'] + ')' if x['language'] else ''}, {len(x['names'])} names"
        out.append((where, m or [{"start": 0, "name": n} for n in x["names"]], bool(m)))
    return {"length": length, "intro": intro, "lists": out}


def guess(files):
    """Title and author from the tags of the files, or from the name of their folder."""
    f = files[0]
    title = f["tags"].get("album") or (f["tags"].get("title") if len(files) == 1 else "") or \
        (model.file_name(f["path"]) if len(files) == 1 else model.folder(f))
    author = f["tags"].get("author", "")
    if not f["tags"].get("album") and not author and title.count(" - ") == 1:
        author, title = title.split(" - ")
    title = re.sub(r"(?i)[\[(](un)?abridged[^\])]*[\])]|\bunabridged\b|\baudiobook\b", "", title)
    return re.sub(r"\s+", " ", title).strip(" -_"), author.strip()
