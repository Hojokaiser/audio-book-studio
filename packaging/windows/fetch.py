#!/usr/bin/env python3
"""Downloads the Windows builds of Python, GTK, GStreamer and FFmpeg from MSYS2 and unpacks them.

  fetch.py <cache folder>     packages go to <cache>/pkg, the unpacked files to <cache>/root

Every package is checked against the SHA-256 sum in MSYS2's own list. Needs Python 3.14 (Zstandard).
"""
import hashlib, io, os, pathlib, re, shutil, sys, tarfile, urllib.request
from compression import zstd
from concurrent.futures import ThreadPoolExecutor

URL, PRE = "https://repo.msys2.org/mingw/ucrt64/", "mingw-w64-ucrt-x86_64-"
WANT = "python python-gobject python-mutagen gtk4 libadwaita gst-plugins-base gst-plugins-good gst-libav ffmpeg".split()
# big and never reached by this app
SKIP = {PRE + x for x in "tk tcl python-pip python-setuptools gcc binutils headers crt winpthreads-git".split()}


def main(cache):
    pkg, root = cache / "pkg", cache / "root"
    pkg.mkdir(parents=True, exist_ok=True)
    raw = urllib.request.urlopen(URL + "ucrt64.db", timeout=60).read()
    info, gives = {}, {}
    with tarfile.open(fileobj=io.BytesIO(zstd.decompress(raw) if raw[:4] == b"\x28\xb5\x2f\xfd" else raw)) as t:
        for m in t:
            if m.name.endswith("/desc"):
                d = {k: v.strip().split("\n") for k, v in
                     re.findall(r"%(\w+)%\n(.*?)(?:\n\n|\Z)", t.extractfile(m).read().decode(), re.S)}
                info[d["NAME"][0]] = d
                for x in d.get("PROVIDES", []):
                    gives.setdefault(re.split("[<>=]", x)[0], d["NAME"][0])
    todo, need = [PRE + x for x in WANT], {}
    while todo:
        n = todo.pop()
        n = n if n in info else gives.get(n)
        if n and n not in need and n not in SKIP:
            need[n] = info[n]
            todo += [re.split("[<>=]", x)[0] for x in info[n].get("DEPENDS", [])]

    def get(d):
        out, want = pkg / d["FILENAME"][0], d["SHA256SUM"][0]
        if not (out.exists() and hashlib.sha256(out.read_bytes()).hexdigest() == want):
            data = urllib.request.urlopen(URL + d["FILENAME"][0], timeout=120).read()
            if hashlib.sha256(data).hexdigest() != want:
                raise SystemExit(f"error: wrong checksum for {out.name}")
            out.write_bytes(data)
        return out
    with ThreadPoolExecutor(6) as pool:
        files = list(pool.map(get, need.values()))
    if root.exists():
        shutil.rmtree(root)
    for f in files:
        with tarfile.open(f, "r:zst") as t:
            t.extractall(root, [m for m in t if m.name.startswith("ucrt64/") and not re.match(
                r"ucrt64/(include|share/(doc|man|info|gtk-doc|gir-1.0|vala))/", m.name)], filter="data")
    (cache / "packages.txt").write_text("".join(f"{n[len(PRE):]} {d['VERSION'][0]}  {' '.join(d.get('LICENSE', ['?']))}  {d['URL'][0]}\n"
                                                for n, d in sorted(need.items())))
    print(len(files), "packages ready")


main(pathlib.Path(sys.argv[1]))
