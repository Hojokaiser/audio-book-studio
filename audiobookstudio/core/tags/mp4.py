"""M4B."""
from mutagen.mp4 import MP4, MP4Cover, MP4FreeForm

from .common import extra, mime, picture


def write_mp4(p, path):
    t, a = p["tags"], MP4(path)
    if a.tags is None:
        a.add_tags()
    for k, atoms in (("title", ("\xa9nam", "\xa9alb")), ("author", ("\xa9ART", "aART")),
                     ("narrator", ("\xa9wrt", "\xa9nrt")), ("year", ("\xa9day",)), ("genre", ("\xa9gen",)),
                     ("description", ("desc", "ldes", "\xa9cmt")), ("publisher", ("\xa9pub",))):
        for at in atoms if t.get(k) else ():
            a.tags[at] = [t[k]]
    free = [("SERIES", t.get("series")), ("SERIES-PART", t.get("part")), ("LANGUAGE", t.get("language")),
            ("PUBLISHER", t.get("publisher"))] + extra(p)
    for k, v in free:
        if v:
            a.tags["----:com.apple.iTunes:" + k] = [MP4FreeForm(v.encode())]
    a.tags["stik"] = [2]            # "audiobook", so Apple players put it on the right shelf
    a.tags["pgap"] = True
    if p["cover"]:
        kind = MP4Cover.FORMAT_PNG if mime(p["cover"]).endswith("png") else MP4Cover.FORMAT_JPEG
        a.tags["covr"] = [MP4Cover(picture(p), kind)]
    a.save()
