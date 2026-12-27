#!/usr/bin/env python3
"""Makes the PortableApps.com package.   make.py <Windows app folder> <version> <dist folder>

Out come AudioBookStudioPortable/ and AudioBookStudioPortable_<version>_English.paf.exe. LLVM_MINGW and NSIS: folders of the tools.
"""
import os, pathlib, re, shutil, struct, subprocess, sys

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent.parent
CACHE = pathlib.Path(os.environ.get("XDG_CACHE_HOME") or pathlib.Path.home() / ".cache")
MINGW = pathlib.Path(os.environ.get("LLVM_MINGW") or CACHE / "audiodeck-build/llvm-mingw/bin")
NSIS = pathlib.Path(os.environ.get("NSIS") or CACHE / "audiodeck-build/nsis/usr")
ID, FORMAT = "AudioBookStudioPortable", "3.7"


def icons(to):
    """The pictures the PortableApps.com menu shows."""
    import gi
    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf
    for n in (16, 32, 75, 128, 256):
        p = GdkPixbuf.Pixbuf.new_from_file_at_size(str(ROOT / "packaging/io.github.hojokaiser.AudioBookStudio.svg"), n, n)
        (to / f"appicon_{n}.png").write_bytes(p.save_to_bufferv("png", [], [])[1])
    shutil.copy(ROOT / "packaging/windows/icon.ico", to / "appicon.ico")


def main(app, version, dist):
    # 2026.12.25.18.24 becomes 2026.1225.1824.0: Windows takes four numbers up to 65535
    y, m, d, h, i = version.split(".")
    four = f"{int(y)}.{int(m) * 100 + int(d)}.{int(h) * 100 + int(i)}.0"
    out = dist / ID
    if out.exists():
        if (out / "Data").exists() and any((out / "Data").iterdir()):
            raise SystemExit(f"error: {out}/Data holds settings. Move that folder away first.")
        shutil.rmtree(out)
    info = out / "App/AppInfo"
    info.mkdir(parents=True)
    shutil.copytree(app, out / "App/AudioBookStudio")
    icons(info)
    fill = lambda name: (HERE / name).read_text().replace("@FORMAT@", FORMAT).replace("@FOUR@", four).replace("@VERSION@", version)
    (info / "appinfo.ini").write_text(fill("appinfo.ini").replace("\n", "\r\n"), newline="")
    (out / "help.html").write_text(fill("help.html"))
    (out / "Other/Source").mkdir(parents=True)
    for n in ("portable.c", "installer.nsi", "make.py", "appinfo.ini", "help.html"):
        shutil.copy(HERE / n, out / "Other/Source")
    shutil.copy(ROOT / "LICENSE", out / "Other/Source/LICENSE.txt")
    shutil.copy(ROOT / "NOTICE", out / "Other/Source/NOTICE.txt")
    work = CACHE / "audio-book-studio-build/portableapps"
    work.mkdir(parents=True, exist_ok=True)
    numbers = four.replace(".", ",")
    (work / "portable.rc").write_text(f'''1 ICON "icon.ico"
1 VERSIONINFO FILEVERSION {numbers} PRODUCTVERSION {numbers}
BEGIN
 BLOCK "StringFileInfo" BEGIN BLOCK "040904b0" BEGIN
  VALUE "FileDescription", "Audio Book Studio Portable"
  VALUE "ProductName", "Audio Book Studio Portable"
  VALUE "OriginalFilename", "{ID}.exe"
  VALUE "FileVersion", "{four}"
  VALUE "ProductVersion", "{four}"
 END END
 BLOCK "VarFileInfo" BEGIN VALUE "Translation", 0x409, 1200 END
END
''')
    cc = str(MINGW / "x86_64-w64-mingw32-")
    subprocess.run([cc + "windres", "-I", ROOT / "packaging/windows", work / "portable.rc", "-o", work / "portable.o"], check=True)
    subprocess.run([cc + "clang", "-Os", "-Wall", "-s", "-static", "-municode", "-mwindows", HERE / "portable.c", work / "portable.o", "-o", out / f"{ID}.exe"], check=True)
    paf = dist / f"{ID}_{version}_English.paf.exe"
    r = subprocess.run([NSIS / "bin/makensis", "-WX", "-V2", f"-DAPP={out}", f"-DOUT={paf}", f"-DVERSION={four}", f"-DSHOWN={version}", f"-DFORMAT={FORMAT}", HERE / "installer.nsi"],
                       env={**os.environ, "NSISDIR": str(NSIS / "share/nsis")}, capture_output=True, text=True)
    if r.returncode:
        paf.unlink(missing_ok=True)
        raise SystemExit("error: makensis\n" + r.stdout[-3000:] + r.stderr[-2000:])
    subprocess.run([sys.executable, HERE / "check.py", paf, out], check=True)
    print(f"{paf.name}: {paf.stat().st_size // 1000000} MB")


main(pathlib.Path(sys.argv[1]), sys.argv[2], pathlib.Path(sys.argv[3]).resolve())
