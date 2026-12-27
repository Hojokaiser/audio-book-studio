#!/usr/bin/env python3
"""Writes the QR code of the app's page into credit/credit.txt: "code", made from "page". Afterwards the maker has to seal it again.

Needs libqrencode (libqrencode4).
"""
import ctypes as c, json, pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent
FILE = ROOT / "credit/credit.txt"
seal, body = FILE.read_text().split("\n", 1)
says = json.loads(body)
url = says["page"]


class Code(c.Structure):
    _fields_ = [("version", c.c_int), ("width", c.c_int), ("data", c.POINTER(c.c_ubyte))]


lib = c.CDLL("libqrencode.so.4")
lib.QRcode_encodeString8bit.restype = c.POINTER(Code)
q = lib.QRcode_encodeString8bit(url.encode(), 0, 1).contents       # smallest that fits, level M: a seventh may be damaged
n = q.width
says["code"] = ["".join(str(q.data[y * n + x] & 1) for x in range(n)) for y in range(n)]
new = json.dumps(says, indent=1, ensure_ascii=False) + "\n"
if new != body:
    FILE.write_bytes(f"{seal}\n{new}".encode())
print(f"{url}: {n} dots")
