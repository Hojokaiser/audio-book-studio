#!/usr/bin/env python3
"""Draws the Windows icon and the Store pictures from the SVG. Run it after changing the SVG."""
import pathlib
import struct

import gi
gi.require_version("GdkPixbuf", "2.0")
from gi.repository import GdkPixbuf  # noqa: E402

HERE = pathlib.Path(__file__).resolve().parent
SVG = str(HERE / "io.github.hojokaiser.AudioBookStudio.svg")


def png(w, h=None, share=1.0):
    h = h or w
    n = round(min(w, h) * share)
    icon = GdkPixbuf.Pixbuf.new_from_file_at_size(SVG, n, n)
    out = GdkPixbuf.Pixbuf.new(GdkPixbuf.Colorspace.RGB, True, 8, w, h)
    out.fill(0)
    icon.copy_area(0, 0, n, n, out, (w - n) // 2, (h - n) // 2)
    return out.save_to_bufferv("png", [], [])[1]


for name, size in {"Square150x150Logo": (150, 150, .7), "Square44x44Logo": (44,), "StoreLogo": (50,),
                   "Wide310x150Logo": (310, 150, .7)}.items():
    (HERE / f"windows/assets/{name}.png").write_bytes(png(*size))
(HERE.parent / "odin/assets/icon.png").write_bytes(png(256))
sizes = [16, 24, 32, 48, 64, 256]
data, at = [png(n) for n in sizes], 6 + 16 * len(sizes)
out = struct.pack("<HHH", 0, 1, len(sizes))
for n, d in zip(sizes, data):
    out += struct.pack("<BBBBHHII", n % 256, n % 256, 0, 0, 1, 32, len(d), at)
    at += len(d)
(HERE / "windows/icon.ico").write_bytes(out + b"".join(data))
