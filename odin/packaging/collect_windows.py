#!/usr/bin/env python3
"""Puts together the Windows app folder.   collect_windows.py <cache>/root/ucrt64 <AudioBookStudio.exe> <parts folder> <out folder>

Next to the program: SDL3. In parts/ffmpeg/bin: FFmpeg. Every DLL they import is followed to the end; it stops if one is neither
here nor part of Windows, because this cannot be tried out on Linux. curl is part of Windows since 2018.
"""
import pathlib, re, shutil, struct, sys

APP = pathlib.Path(__file__).resolve().parent.parent.parent
# the list of DLLs every Windows 10 has is kept in one place
WINDOWS = set(re.search(r'WINDOWS = set\("""(.*?)"""', (APP / "packaging/windows/collect.py").read_text(), re.S)[1].split())


def imports(path):
    """Names of the DLLs a 64-bit PE file needs, delay-loaded ones included."""
    b = path.read_bytes()
    pe = struct.unpack_from("<I", b, 0x3C)[0]
    if b[:2] != b"MZ" or b[pe:pe + 4] != b"PE\0\0" or struct.unpack_from("<H", b, pe + 4)[0] != 0x8664:
        raise SystemExit(f"error: {path} is not a 64-bit Windows program")
    n, opt = struct.unpack_from("<H", b, pe + 6)[0], struct.unpack_from("<H", b, pe + 20)[0]
    secs = [struct.unpack_from("<IIII", b, pe + 24 + opt + 40 * i + 8) for i in range(n)]

    def at(rva):
        return next(raw + rva - va for vs, va, rs, raw in secs if va <= rva < va + max(vs, rs))
    out = []
    for entry, size, name in ((1, 20, 12), (13, 32, 4)):
        rva = struct.unpack_from("<I", b, pe + 24 + 112 + 8 * entry)[0]
        i = at(rva) if rva else None
        while i is not None and any(b[i:i + size]):
            s = at(struct.unpack_from("<I", b, i + name)[0])
            out.append(b[s:b.index(0, s)].decode())
            i += size
    return out


def main(root, exe, parts, out):
    if out.exists():
        shutil.rmtree(out)
    have = {p.name.lower(): p for p in (root / "bin").glob("*.dll")}
    count, missing = 0, []
    for folder, roots in ((out, [exe, root / "bin/SDL3.dll"]), (out / "parts/ffmpeg/bin", [root / "bin/ffmpeg.exe", root / "bin/ffprobe.exe"])):
        folder.mkdir(parents=True)
        done = set()
        while roots:
            p = roots.pop()
            if p in done:
                continue
            done.add(p)
            shutil.copy2(p, folder / p.name)
            for d in imports(p):
                low = d.lower()
                if low in have:
                    roots.append(have[low])
                elif low.rsplit(".", 1)[0] not in WINDOWS and not low.startswith(("api-ms-win-", "ext-ms-win-")):
                    missing.append(f"{d}  for {p.name}")
        count += len(done)
    libs = sorted(parts.glob("*/*.dll"))
    beside = {p.name.lower() for p in out.glob("*.dll")}   # what the parts find next to the program
    for p in libs:
        missing += [f"{d}  for {p.name}" for d in imports(p) if d.lower() not in beside and d.lower().rsplit(".", 1)[0] not in WINDOWS and not d.lower().startswith(("api-ms-win-", "ext-ms-win-"))]
    shutil.copytree(parts, out / "parts", dirs_exist_ok=True)
    if missing:
        raise SystemExit("error: missing DLLs\n" + "\n".join(missing))
    shutil.copytree(root / "share/licenses", out / "licenses", ignore_dangling_symlinks=True)
    shutil.copy(root.parent.parent / "packages.txt", out / "licenses/PACKAGES.txt")
    print(f"{len(libs)} parts, {count} programs and DLLs, nothing missing")


main(*map(pathlib.Path, sys.argv[1:]))
