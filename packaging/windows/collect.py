#!/usr/bin/env python3
"""Puts together the Windows app folder from the files fetch.py unpacked.

  collect.py <cache>/root/ucrt64 <out folder> <llvm-mingw bin folder>

Copies only what the app reaches: programs, plugins, and every DLL they import, followed to the end.
Stops if a DLL is neither here nor part of Windows, because this cannot be tried out on Linux.
"""
import pathlib, py_compile, re, shutil, struct, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
APP = HERE.parent.parent
GST = """coreelements playback typefindfunctions audioconvert audioresample audioparsers autodetect volume pbtypes
directsound isomp4 matroska ogg opus vorbis flac mpg123 libav wavparse id3demux apetag""".split()
TYPELIBS = "Adw-1 Gtk-4.0 Gst-1.0".split()
# DLLs every Windows 10 has
WINDOWS = set("""advapi32 avicap32 avrt bcrypt bcryptprimitives cfgmgr32 combase comctl32 comdlg32 crypt32 cryptbase d2d1 d3d10 d3d10_1 d3d11
d3d12 d3d9 d3dcompiler_47 dcomp dnsapi dsound dwmapi dwrite dxgi dxva2 evr gdi32 gdiplus hid imm32 iphlpapi kernel32 ksuser mf mfplat mfreadwrite
mfuuid mmdevapi mpr msimg32 msvcrt mswsock ncrypt netapi32 ntdll ole32 oleacc oleaut32 opengl32 powrprof propsys psapi
rpcrt4 secur32 setupapi shcore shell32 shlwapi ucrtbase urlmon user32 userenv usp10 uxtheme version vfw32 wininet winhttp winmm winspool wldap32
ws2_32 wsock32 wtsapi32 winusb runtimeobject wintrust normaliz bthprops""".split())


def imports(path):
    """Names of the DLLs a PE file needs, delay-loaded ones included."""
    b = path.read_bytes()
    pe = struct.unpack_from("<I", b, 0x3C)[0]
    if b[:2] != b"MZ" or b[pe:pe + 4] != b"PE\0\0":
        raise SystemExit(f"error: {path} is not a Windows program")
    n, opt = struct.unpack_from("<H", b, pe + 6)[0], struct.unpack_from("<H", b, pe + 20)[0]
    if struct.unpack_from("<HH", b, pe + 4)[0] != 0x8664:
        raise SystemExit(f"error: {path} is not for 64-bit PCs")
    secs = [struct.unpack_from("<IIII", b, pe + 24 + opt + 40 * i + 8) for i in range(n)]

    def at(rva):
        for vs, va, rs, raw in secs:
            if va <= rva < va + max(vs, rs):
                return raw + rva - va
        raise SystemExit(f"error: broken import table in {path}")
    out, dirs = [], pe + 24 + 112
    for entry, size, name in ((1, 20, 12), (13, 32, 4)):
        rva = struct.unpack_from("<I", b, dirs + 8 * entry)[0]
        i = at(rva) if rva else None
        while i is not None and any(b[i:i + size]):
            s = at(struct.unpack_from("<I", b, i + name)[0])
            out.append(b[s:b.index(0, s)].decode())
            i += size
    return out


def main(root, out, mingw):
    if out.exists():
        shutil.rmtree(out)
    have = {p.name.lower(): p for p in (root / "bin").glob("*.dll")}
    pydll = next(p for n, p in have.items() if re.fullmatch(r"libpython3\.\d+\.dll", n))
    pyver = pydll.name[len("libpython"):-4]
    roots = []

    def put(src, below):
        dst = out / below
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
        if src.suffix.lower() in (".dll", ".exe", ".pyd"):
            roots.append(src)

    for n in ("ffmpeg.exe", "ffprobe.exe", pydll.name):
        put(root / "bin" / n, "bin/" + n)
    for p in GST:
        put(root / f"lib/gstreamer-1.0/libgst{p}.dll", f"lib/gstreamer-1.0/libgst{p}.dll")

    # Python: its library without tests and tools
    lib = root / f"lib/python{pyver}"
    skip = {"test", "idlelib", "ensurepip", "tkinter", "turtledemo", "pydoc_data", "__pycache__", "site-packages"}
    for p in lib.rglob("*"):
        r = p.relative_to(lib)
        if p.is_file() and not (set(r.parts) & skip or r.parts[0].startswith("config-") or
                                re.match(r"_(tkinter|test|ctypes_test|xx)|xx", p.name)):
            put(p, f"lib/python{pyver}/{r.as_posix()}")
    for pack in ("gi", "cairo", "mutagen"):
        for p in (lib / "site-packages" / pack).rglob("*"):
            if p.is_file() and "__pycache__" not in p.parts:
                put(p, f"lib/python{pyver}/site-packages/{pack}/{p.relative_to(lib / 'site-packages' / pack).as_posix()}")

    # introspection files, the ones they name, and the DLLs they stand for
    todo, seen = list(TYPELIBS), set()
    names = {p.stem: p for p in (root / "lib/girepository-1.0").glob("*.typelib")}
    while todo:
        n = todo.pop()
        if n in seen:
            continue
        if n not in names:
            raise SystemExit(f"error: no typelib {n}")
        seen.add(n)
        b = names[n].read_bytes()
        put(names[n], f"lib/girepository-1.0/{n}.typelib")
        todo += [x for x in names if re.search(rb"(?<![\w.-])" + re.escape(x.encode()) + rb"(?![\w.])", b)]
        for d in {x.decode() for x in re.findall(rb"[\w.+-]+\.dll", b)}:
            if d.lower() not in have:
                raise SystemExit(f"error: {n} needs {d}")
            put(have[d.lower()], "bin/" + d)
    for n in ("libGLESv2.dll", "libEGL.dll"):       # optional: drawing with the graphics card
        if n.lower() in have:
            put(have[n.lower()], "bin/" + n)

    done, missing = set(), {}
    while roots:
        p = roots.pop()
        if p in done:
            continue
        done.add(p)
        for d in imports(p):
            low = d.lower()
            if low in have:
                if have[low] not in done:
                    put(have[low], "bin/" + have[low].name)
            elif low.rsplit(".", 1)[0] not in WINDOWS and not low.startswith(("api-ms-win-", "ext-ms-win-")):
                missing.setdefault(d, set()).add(p.name)
    if missing:
        raise SystemExit("error: missing DLLs\n" + "\n".join(f"{d}  for {', '.join(sorted(w))}" for d, w in missing.items()))

    shutil.copytree(root / "share/icons/Adwaita", out / "share/icons/Adwaita", ignore=shutil.ignore_patterns("cursors"))
    put(root / "share/icons/hicolor/index.theme", "share/icons/hicolor/index.theme")
    for p in (root / "share/glib-2.0/schemas").glob("org.gtk.gtk4.*"):
        put(p, "share/glib-2.0/schemas/" + p.name)
    subprocess.run(["glib-compile-schemas", str(out / "share/glib-2.0/schemas")], check=True)
    if (root / "etc/fonts").is_dir():
        shutil.copytree(root / "etc/fonts", out / "etc/fonts", symlinks=False, ignore_dangling_symlinks=True)
    # for the book lookup, next to the certificates Windows has: Mozilla's list, without any added on this PC
    certs = [p.read_text() for p in sorted(pathlib.Path("/usr/share/ca-certificates/mozilla").glob("*.crt"))]
    if len(certs) < 50:
        raise SystemExit("error: the ca-certificates package is missing")
    (out / "etc/ssl").mkdir(parents=True, exist_ok=True)
    (out / "etc/ssl/cert.pem").write_text("\n".join(certs))
    shutil.copytree(root / "share/licenses", out / "licenses", ignore_dangling_symlinks=True)
    shutil.copy(root.parent.parent / "packages.txt", out / "licenses/PACKAGES.txt")

    shutil.copytree(APP / "audiobookstudio", out / "app/audiobookstudio", ignore=shutil.ignore_patterns("__pycache__"))
    shutil.copy(APP / "audio-book-studio", out / "app/start.py")
    (out / "app/credit").mkdir()
    for n in ("credit/credit.txt", "credit/credit.key", "NOTICE"):
        shutil.copy(APP / n, out / "app/credit")
    if pyver == f"{sys.version_info[0]}.{sys.version_info[1]}":     # starts faster; only the same Python can prepare it
        for p in list(out.rglob("*.py")):
            if p.name != "start.py":
                py_compile.compile(p, dfile=p.relative_to(out).as_posix(), invalidation_mode=py_compile.PycInvalidationMode.UNCHECKED_HASH)

    rc, res = out / "icon.rc", out / "icon.o"
    rc.write_text('1 ICON "icon.ico"\n')
    subprocess.run([mingw / "x86_64-w64-mingw32-windres", "-I", HERE, rc, "-o", res], check=True)
    rc.unlink()
    exe = out / "AudioBookStudio.exe"
    subprocess.run([mingw / "x86_64-w64-mingw32-clang", "-Os", "-s", "-municode", "-mwindows", f'-DPYDLL=L"{pydll.name}"',
                    HERE / "launcher.c", res, "-o", exe], check=True)
    res.unlink()
    odd = [d for d in imports(exe) if d.lower().rsplit(".", 1)[0] not in WINDOWS and not d.lower().startswith("api-ms-win-")]
    if odd:
        raise SystemExit(f"error: the launcher needs {odd}")
    print(f"{len(done)} programs and DLLs, nothing missing; Python {pyver}")


main(*map(pathlib.Path, sys.argv[1:]))
