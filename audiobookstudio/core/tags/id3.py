"""MP3."""
from mutagen.id3 import (APIC, CHAP, COMM, CTOC, CTOCFlags, PictureType, TALB, TCOM, TCON, TDRC, TIT2, TLAN, TPE1,
                         TPE2, TPUB, TXXX)
from mutagen.mp3 import MP3

from .common import extra, mime, picture


def write_id3(p, path, marks):
    t, a = p["tags"], MP3(path)
    if a.tags is None:
        a.add_tags()
    i = a.tags
    i.clear()
    for k, frames in (("title", (TIT2, TALB)), ("author", (TPE1, TPE2)), ("narrator", (TCOM,)), ("year", (TDRC,)),
                      ("genre", (TCON,)), ("publisher", (TPUB,)), ("language", (TLAN,))):
        for cls in frames if t.get(k) else ():
            i.add(cls(encoding=3, text=[t[k]]))
    if t.get("description"):
        i.add(COMM(encoding=3, lang="eng", desc="", text=[t["description"]]))
    for k, v in [("SERIES", t.get("series")), ("SERIES-PART", t.get("part"))] + extra(p):
        if v:
            i.add(TXXX(encoding=3, desc=k, text=[v]))
    if p["cover"]:
        i.add(APIC(encoding=3, mime=mime(p["cover"]), type=PictureType.COVER_FRONT, desc="Cover", data=picture(p)))
    ids = [f"ch{n}" for n in range(len(marks))]
    for n, m in zip(ids, marks):
        i.add(CHAP(element_id=n, start_time=m["start"], end_time=m["end"], start_offset=0xFFFFFFFF,
                   end_offset=0xFFFFFFFF, sub_frames=[TIT2(encoding=3, text=[m["name"]])]))
    # one table of contents holds at most 255 entries, so long books get a table of tables
    # and each book gets its own table, for players that can show levels
    books = {b["id"]: b["name"] for b in p["books"]}
    groups, names = [], []
    for n, m in zip(ids, marks):
        if not groups or len(groups[-1]) == 250 or m.get("book") != last:
            groups.append([])
            names.append(books.get(m.get("book")))
        groups[-1].append(n)
        last = m.get("book")
    top = CTOCFlags.TOP_LEVEL | CTOCFlags.ORDERED
    if len(groups) == 1:
        i.add(CTOC(element_id="toc", flags=top, child_element_ids=ids, sub_frames=[]))
    elif groups:
        for n, (g, name) in enumerate(zip(groups, names)):
            i.add(CTOC(element_id=f"toc{n}", flags=CTOCFlags.ORDERED, child_element_ids=g,
                       sub_frames=[TIT2(encoding=3, text=[name])] if name else []))
        i.add(CTOC(element_id="toc", flags=top, child_element_ids=[f"toc{n}" for n in range(len(groups))], sub_frames=[]))
    i.update_to_v23()
    a.save(v2_version=3)            # the version most players read
