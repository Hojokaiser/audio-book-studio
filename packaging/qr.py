#!/usr/bin/env python3
"""Makes the QR code of the opening screen: odin/assets/site-qr.png. The address is SITE in odin/src/site_view.odin.

Needs libqrencode (libqrencode4) and FFmpeg. Afterwards it is read back with GStreamer's zbar and zxing, if they are there.
"""
import ctypes as c, pathlib, re, struct, zlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
url = re.search(r'^SITE :: "(.+)"', (ROOT / "odin/src/site_view.odin").read_text(), re.M)[1]


class Code(c.Structure):
    _fields_ = [("version", c.c_int), ("width", c.c_int), ("data", c.POINTER(c.c_ubyte))]


lib = c.CDLL("libqrencode.so.4")
lib.QRcode_encodeString8bit.restype = c.POINTER(Code)
q = lib.QRcode_encodeString8bit(url.encode(), 0, 1).contents       # smallest that fits, level M: a seventh may be damaged
n, EDGE, DOT = q.width, 4, 6                                       # four empty dots around it belong to the code
INK, PAPER = bytes.fromhex("17172b"), bytes.fromhex("d3d2e2")            # quieter than black on white, and still easy to scan
size = (n + 2 * EDGE) * DOT
rows = b""
for y in range(size):
    line = bytearray(b"\0")
    for x in range(size):
        i, k = x // DOT - EDGE, y // DOT - EDGE
        line += INK if 0 <= i < n and 0 <= k < n and q.data[k * n + i] & 1 else PAPER
    rows += line
chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
out = ROOT / "odin/assets/site-qr.png"
out.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", size, size, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(rows, 9)) + chunk(b"IEND", b""))
print(f"{url}: {n} dots, {size} pixels, {out.stat().st_size} bytes")
