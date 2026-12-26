"""LibriVox, free recordings of books without copyright."""
import re
import urllib.error
import urllib.parse
import urllib.request

from .web import fetch, line, text


def librivox(title, author):
    try:
        d = fetch("https://librivox.org/api/feed/audiobooks", title="^" + re.sub(r"(?i)^(the|a|an) ", "", title), format="json",
                  extended=1, coverart=1, limit=8)
    except urllib.error.HTTPError as e:
        if e.code == 404:                       # its way of saying that nothing was found
            return []
        raise
    out = []
    for b in d.get("books") or []:
        by = ", ".join(f"{a.get('first_name') or ''} {a.get('last_name') or ''}".strip() for a in b.get("authors") or [])
        if author and author.split()[-1].lower() not in by.lower():
            continue
        s = b.get("sections") or []
        readers = list(dict.fromkeys(r["display_name"] for x in s for r in x.get("readers") or [] if r.get("display_name")))
        marks, at = [], 0
        for x in s:
            marks.append({"start": at, "name": line(x.get("title"))})
            at += int(x.get("playtime") or 0) * 1000
        out.append({"source": "LibriVox", "id": str(b["id"]), "length": at, "chapters": marks, "subtitle": "",
                    "thumb": b.get("coverart_thumbnail"), "cover": b.get("coverart_jpg"),
                    "tags": {"title": line(b["title"]), "author": by,
                             "narrator": ", ".join(readers) if len(readers) < 4 else "LibriVox volunteers",
                             "publisher": "LibriVox", "language": b.get("language") or "",
                             "description": text(b.get("description"))}})
    return out
