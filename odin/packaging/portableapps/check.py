#!/usr/bin/env python3
"""Opens a .paf.exe without Windows and compares every file in it with the folder.   check.py <file.paf.exe> <folder>"""
import collections, hashlib, lzma, pathlib, struct, sys

exe, folder = pathlib.Path(sys.argv[1]).read_bytes(), pathlib.Path(sys.argv[2])
at = exe.index(b"\xef\xbe\xad\xdeNullsoftInst") + 24   # after it: solid LZMA, five bytes of settings first
props, size = exe[at], struct.unpack_from("<I", exe, at + 1)[0]
raw = lzma.LZMADecompressor(lzma.FORMAT_RAW, filters=[{"id": lzma.FILTER_LZMA1, "dict_size": size, "lc": props % 9, "lp": props // 9 % 5, "pb": props // 45}]).decompress(exe[at + 5:])
pos, inside = 0, collections.Counter()
while pos + 4 <= len(raw):
    n = struct.unpack_from("<I", raw, pos)[0]
    if pos + 4 + n > len(raw):
        raise SystemExit("error: the end is cut off")
    inside[hashlib.sha256(raw[pos + 4:pos + 4 + n]).digest()] += 1
    pos += 4 + n
files = [p for p in folder.rglob("*") if p.is_file()]
bad = [p for p in files if hashlib.sha256(p.read_bytes()).digest() not in inside]
print(f"{len(files)} files, {len(raw) // 1000000} MB unpacked, {len(bad)} missing or different")
for p in bad[:10]:
    print("  ", p)
sys.exit(bool(bad))
