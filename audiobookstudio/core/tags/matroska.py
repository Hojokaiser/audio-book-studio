"""Chapters and tags in FFmpeg's own text format, and the cover for Matroska."""
from .common import mime, pairs


def ffmeta(p, marks):
    def esc(s):
        for ch in "\\=;#\n":
            s = s.replace(ch, "\\" + ch)
        return s
    out = [";FFMETADATA1"]
    if p:
        out += [f"{esc(k)}={esc(v)}" for k, v in pairs(p)]
    for m in marks:
        out += ["[CHAPTER]", "TIMEBASE=1/1000", f"START={m['start']}", f"END={m['end']}", f"title={esc(m['name'])}"]
    return "\n".join(out) + "\n"


def attach(p):
    if not p["cover"]:
        return []
    m = mime(p["cover"])
    return ["-attach", p["cover"], "-metadata:s:t", "mimetype=" + m,
            "-metadata:s:t", "filename=cover" + (".png" if m.endswith("png") else ".jpg")]
