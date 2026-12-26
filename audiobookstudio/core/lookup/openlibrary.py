"""Open Library, for chapter names printed in books."""
import re

from .names import FRONT, NUMBER, PLAIN
from .web import fetch, line


def printed(title, author):
    """Chapter names printed in the book: lists from different editions, the most common first."""
    d = fetch("https://openlibrary.org/search.json", title=title, limit=3, fields="key,title", **({"author": author} if author else {}))
    found = {}
    for w in (d.get("docs") or [])[:2]:
        if not re.fullmatch(r"/works/OL\w+", w.get("key", "")):
            continue
        for e in fetch(f"https://openlibrary.org{w['key']}/editions.json", limit=200).get("entries") or []:
            names = contents(e.get("table_of_contents") or [])
            if names:
                n = found.setdefault(tuple(x.lower() for x in names), [0, names, [x.get("key", "")[-3:] for x in e.get("languages") or []]])
                n[0] += 1
        if found:
            break
    return [{"names": n, "language": (l or [""])[0]} for _, n, l in sorted(found.values(), key=lambda x: -x[0])]


def contents(toc):
    """The chapters in a printed table of contents, without the pages around them. [] if it is not usable."""
    rows = []
    for t in toc:
        t = t if isinstance(t, dict) else {"title": str(t)}
        name = line(t.get("title"))
        m = re.match(rf"^(?:chapter\s+)?({NUMBER})\s*[.:)–—-]+\s*(?=\S)", name, re.I)
        numbered = bool(m or re.search(rf"\b{NUMBER}\b", t.get("label") or "", re.I))
        name = re.sub(r"[\s\-–—.]+$", "", name[m.end():] if m else name)
        rows.append((numbered, name))
    if sum(n for n, _ in rows) > len(rows) / 2:
        rows = [r for r in rows if r[0]]
    else:
        rows = [r for r in rows if not FRONT.match(r[1])]
    names = [n for _, n in rows]
    if len(names) < 3 or not all(names) or max(map(len, names)) > 120 or all(PLAIN.match(n) for n in names):
        return []
    return names
