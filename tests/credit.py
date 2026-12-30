#!/usr/bin/env python3
"""Does only a copy with its true credit start?  credit.py linux|windows <program folder> <work folder>

The program folder holds the start program and parts/ (odin/bin, bin/ of an unpacked AppImage, App/AudioBookStudio of the portable version).
Four copies: unchanged, one letter changed, built without the credit file, and without the whole credit part. Windows runs with Wine.
"""
import concurrent.futures as cf, os, pathlib, shutil, subprocess, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
system, app, work = sys.argv[1], pathlib.Path(sys.argv[2]).resolve(), pathlib.Path(sys.argv[3]).resolve()
win = system == "windows"
LIB = "maker.dll" if win else "maker.so"
EXE = "AudioBookStudio.exe" if win else "audio-book-studio"
PAGE = "This copy was changed"
IMAGE = (app.parent / "AppRun").exists()
if work.exists(): shutil.rmtree(work)
work.mkdir(parents=True)


def without_file():
    """The part, compiled from the same sources with no credit/ beside them."""
    odin = ROOT / "odin"; src = odin / "build/test-credit" / system / "maker"
    shutil.rmtree(src.parent, ignore_errors=True); shutil.copytree(odin / "build" / system / "tree/maker", src, symlinks=True)
    out = src.parent / LIB
    if win: cmd = [odin / "build-windows.sh", "part", src / "src", out]
    else:
        o = pathlib.Path(os.environ.get("ODIN") or os.path.realpath(ROOT / "../../../tools/odin/odin"))
        cmd = ["flatpak", "run", "--user", "--no-documents-portal", f"--filesystem={odin}", f"--filesystem={o.parent}", "--command=sh", "org.freedesktop.Sdk//26.08", "-c",
               f"export PATH=/usr/lib/sdk/llvm22/bin:$PATH; {o} build {src}/src -build-mode:dll -out:{out} '-extra-linker-flags:-s -Wl,-Bsymbolic'"]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if not out.exists(): sys.exit(r.stdout + r.stderr)
    return out.read_bytes()


def copy(name):
    top = app.parent if IMAGE else app; to = work / name / "app" # linked where possible, so a changed file is made anew
    shutil.copytree(top, to, symlinks=True, copy_function=os.link if os.stat(top).st_dev == os.stat(work).st_dev else shutil.copy2); lib = to / app.relative_to(top) / "parts/maker" / LIB
    if name == "letter":
        b = lib.read_bytes(); old = b'"maker": "Hojokaiser"'; assert b.count(old) == 1
        lib.unlink(); lib.write_bytes(b.replace(old, b'"maker": "Hojokaisor"'))
    if name == "file": lib.unlink(); lib.write_bytes(NOFILE)
    if name == "part": shutil.rmtree(lib.parent)
    return to


def run(to, *args):
    d = to.parent; env = {**os.environ, "SDL_AUDIODRIVER": "dummy", "SDL_RENDER_DRIVER": "software"}
    for k in ("DISPLAY", "WAYLAND_DISPLAY") if win else (): env.pop(k, None)
    if win: cmd = ["wine", to / EXE, *args]; env |= {"WINEDEBUG": "-all", "WINEPREFIX": os.environ["WINEPREFIX"], "WINEDLLOVERRIDES": "mscoree,mshtml,winemenubuilder.exe=", "ABS_DATA": f"Z:{d}/data"}
    elif IMAGE: cmd = [to / "AppRun", *args]; env |= {"SDL_VIDEO_DRIVER": "offscreen", "XDG_DATA_HOME": f"{d}/data"}
    else: cmd = ["flatpak", "run", "--user", "--no-documents-portal", f"--filesystem={work}", f"--env=XDG_DATA_HOME={d}/data", "--env=SDL_AUDIODRIVER=dummy",
                 "--env=SDL_VIDEO_DRIVER=offscreen", "--env=SDL_RENDER_DRIVER=software", f"--cwd={d}", f"--command={to / EXE}", "org.freedesktop.Platform//26.08", *args]
    p = subprocess.Popen(cmd, cwd=d, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, errors="replace")
    try: out = p.communicate(timeout=50 * int(os.environ.get("ABS_PATIENCE", 1)))[0]; return p.returncode, out
    except subprocess.TimeoutExpired: p.kill(); return None, p.communicate()[0]


def test(name):
    to = copy(name); d = to.parent
    want = "Make an audiobook" if name == "same" else PAGE
    (d / "s.txt").write_text(f"sleep 200\nexpect {want}\nshot shown.bmp\n")
    if name == "part" and win: return name, None, "a Windows message box, which nobody can press here"
    code, out = run(to, "--script", "s.txt")
    ok = code == 0 and "SCRIPT OK" in out and (PAGE in out) == (name != "same")
    if name == "part": ok = code not in (0, None) and PAGE in out
    if (d / "shown.bmp").exists(): subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", d / "shown.bmp", d / "shown.png"])
    return name, ok, out.strip()[-300:]


NOFILE = without_file()
with cf.ThreadPoolExecutor(2) as pool: res = list(pool.map(test, ("same", "letter", "file", "part")))
what = {"same": "unchanged copy starts", "letter": "one changed letter: does not start", "file": "no credit file: does not start", "part": "no credit part: does not start"}
for n, ok, out in res: print({True: "ok   ", False: "FAIL ", None: "skip "}[ok], what[n], "" if ok else "\n      " + out)
sys.exit(any(ok is False for _, ok, _ in res))
