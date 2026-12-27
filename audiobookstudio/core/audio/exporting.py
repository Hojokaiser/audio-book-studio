"""Writes the finished book: sound, chapters, tags and cover."""
import os
import shutil
import tempfile

from .. import model, tags
from . import encoding
from .common import AudioError, EXT, FF
from .joining import join
from .planning import check, plan
from .reading import inspect
from .running import watch


def export(p, dest, progress):
    """Write the book. progress(fraction, text) may raise Cancelled."""
    bad = check(p, dest)
    if bad:
        raise AudioError("\n".join(bad))
    pl = plan(p)
    folder = os.path.dirname(os.path.abspath(dest))
    if not dest.lower().endswith(EXT[pl["format"]]):
        raise AudioError(f"The file name has to end in {EXT[pl['format']]}")
    seconds = sum(f["duration"] for f in p["files"]) / 1000
    size = sum(os.path.getsize(f["path"]) for f in p["files"]) if pl["copied"] or pl["format"] == "mka" \
        else seconds * pl["kbps"] * 125
    if pl["encoder"] == "exhale":
        size += min(encoding.PIECE, max(f["duration"] for f in p["files"]) / 1000 * pl["rate"] * pl["channels"] * 2) / 2.1
    if shutil.disk_usage(folder).free < size * 2.1:
        raise AudioError(f"Not enough free space. About {size * 2.1 / 1e9:.1f} GB is needed while the book is written.")
    with tempfile.TemporaryDirectory(prefix=".audiobook-", dir=folder) as tmp:
        sound, lengths = join(p, pl, tmp, progress)
        progress(0.94, "Writing chapters and tags")
        marks = model.labelled(p, lengths)
        meta, out = os.path.join(tmp, "meta.txt"), os.path.join(tmp, "out" + EXT[pl["format"]])
        with open(meta, "w", encoding="utf-8") as f:
            f.write(tags.ffmeta(p if pl["format"] == "mka" else None, [] if pl["format"] == "mp3" else marks))
        cmd = FF + ["-i", "file:" + sound, "-f", "ffmetadata", "-i", meta, "-map", "0:a:0", "-map_metadata", "1",
                    "-map_chapters", "1", "-c", "copy"]
        cmd += {"m4b": ["-movflags", "+faststart", "-movie_timescale", "1000", "-brand", "M4B ", "-f", "ipod"], "mp3": ["-id3v2_version", "0"],
                "opus": [], "mka": tags.attach(p)}[pl["format"]]
        watch(cmd + [out], lambda: progress(0.95, "Writing chapters and tags"))
        tags.write(p, out, pl["format"], marks)
        made = inspect(out)
        if len(made.get("chapters") or []) != len(marks):
            raise AudioError(f"The book should have {len(marks)} chapters but has {len(made.get('chapters') or [])}.")
        progress(0.99, "Finishing")
        os.replace(out, dest)
    return pl, marks
