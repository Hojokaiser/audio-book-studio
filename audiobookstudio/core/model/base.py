"""What a project is made of, and small helpers."""
import os
import re
import uuid

FIELDS = [("title", "Title"), ("author", "Author"), ("narrator", "Narrator"), ("series", "Series"),
          ("part", "Number in series"), ("year", "Year"), ("genre", "Genre"), ("publisher", "Publisher"),
          ("language", "Language"), ("description", "Description")]


def empty():
    return {"v": 1, "tags": {}, "more": [], "cover": None, "books": [], "files": [], "chapters": [],
            "out": {"format": "auto", "copy": True, "bitrate": 0, "mono": False, "names": "prefix",
                    "encoder": "ffmpeg", "preset": "c"}}


def new_id():
    return uuid.uuid4().hex[:10]


def by_id(items, i):
    return next((x for x in items if x["id"] == i), None)


def clock(ms, tenths=False):
    s = ms // 1000
    out = f"{s // 3600}:{s // 60 % 60:02}:{s % 60:02}"
    return out + f".{ms % 1000 // 100}" if tenths else out


def parse_clock(text):
    """'1:02:03.5', '62:03' or '90' to milliseconds. ValueError if it is not a time."""
    bits = text.strip().replace(",", ".").split(":")
    if not 1 <= len(bits) <= 3 or not all(re.fullmatch(r"\d+", b) for b in bits[:-1]) \
            or not re.fullmatch(r"\d+(\.\d+)?", bits[-1]):
        raise ValueError(text)
    total = 0
    for b in bits:
        total = total * 60 + float(b)
    return round(total * 1000)


def natural(s):
    return [(0, int(x), "") if x.isdecimal() else (1, 0, x.lower()) for x in re.findall(r"\d+|\D+", s)]


def file_name(path):
    s = os.path.splitext(os.path.basename(path))[0].replace("_", " ")
    return re.sub(r"\s+", " ", s).strip() or os.path.basename(path)


def chapter(name, auto=True):
    """auto: the name was made up here, so the chapter may vanish when nothing uses it."""
    return {"id": new_id(), "name": name, "auto": auto}
