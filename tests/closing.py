#!/usr/bin/env python3
"""Does the program stay small, and does nothing stay behind when it ends?   closing.py <program> <work folder>

<program> is odin/bin/audio-book-studio or the AppRun of an unpacked AppImage. Linux only, off the screen.
Adds the same books again and again and watches the memory, then ends the program in the middle of an export:
from outside, and by closing its window."""
import concurrent.futures as cf, os, pathlib, re, shutil, signal, subprocess, sys, time

EXE, WORK = os.path.realpath(sys.argv[1]), pathlib.Path(sys.argv[2]).resolve()
ROOT = pathlib.Path(__file__).resolve().parent.parent
QUIET = {"SDL_AUDIODRIVER": "dummy", "SDL_VIDEO_DRIVER": "offscreen", "SDL_RENDER_DRIVER": "software"}
SLOW = int(os.environ.get("ABS_PATIENCE", 1))
LONG = WORK / "long/Long Book"


def start(name, script):
    d = WORK / name
    shutil.rmtree(d, ignore_errors=True)
    (d / "out").mkdir(parents=True)
    (d / "s.txt").write_text(script.replace("@OUT@", str(d / "out")))
    env = {**QUIET, "ABS_PATIENCE": str(SLOW), "XDG_DATA_HOME": str(d / "data")}
    cmd = [EXE, "--script", "s.txt"]
    if not EXE.endswith("AppRun"):
        cmd = ["flatpak", "run", "--user", "--no-documents-portal", f"--filesystem={ROOT}", f"--filesystem={WORK}", *[f"--env={k}={v}" for k, v in env.items()],
               f"--cwd={d}", f"--command={EXE}", "org.freedesktop.Platform//26.08", *cmd[1:]]
        env = {}  # Flatpak itself must not look in there
    return d, subprocess.Popen(cmd, cwd=d, env={**os.environ, **env}, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)


def running(d):
    """The programs that work in this folder, by name."""
    out = {}
    for p in filter(str.isdigit, os.listdir("/proc")):
        try:
            if os.readlink(f"/proc/{p}/cwd") == str(d) and pathlib.Path(f"/proc/{p}/stat").read_text().rsplit(")", 1)[1].split()[0] != "Z":
                name, words = pathlib.Path(f"/proc/{p}/comm").read_text().strip(), pathlib.Path(f"/proc/{p}/cmdline").read_text().split("\0")
                if name.startswith("ld-linux"):  # in the AppImage every program is started by its loader
                    name = next((os.path.basename(w) for w in words[1:] if os.path.basename(w) in ("audio-book-studio", "ffmpeg", "ffprobe", "curl")), name)
                out[int(p)] = name
        except OSError:
            pass
    return {p: n for p, n in out.items() if n not in ("bwrap", "flatpak")}


def said(p, word):
    """Wait until the program says this word. If it ends before, show what it said last."""
    last = ""
    for line in p.stdout:
        if line.strip() == word:
            return True
        last = line.strip()
    if last != "SCRIPT OK":
        print("      it said:", last, "- exit", p.wait(), flush=True)
    return False


def memory():
    books = "".join(f"load {WORK}/books/shelf\nwait\necho round\nsleep 250\n" for _ in range(14))
    d, p = start("memory", books)
    seen = []
    while said(p, "round"):
        app = [q for q, n in running(d).items() if n.startswith("audio-book")]
        t = pathlib.Path(f"/proc/{app[-1]}/status").read_text()
        seen.append([int(re.search(rf"{k}:\s+(\d+)", t)[1]) // 1024 for k in ("VmRSS", "VmData")])
    if p.wait() or len(seen) != 14:
        return False, f"it ended after {len(seen)} of 14 rounds"
    a, b = seen[4], seen[-1]
    return b[0] - a[0] < 25 and b[1] - a[1] < 90, f"{a[0]} MB in use after 5 rounds, {b[0]} after 14; {a[1]} and {b[1]} reserved"


EXPORT = f"load {LONG}\nwait\nclick Skip these steps\nsleep 200\nclick (gear\nsleep 200\nclick Opus\nsleep 200\nclick Done\nanswer @OUT@/x\nclick Export book\nsleep 1500\necho READY\n"


def ending(name, more, sig=None):
    d, p = start(name, EXPORT + more + "\nsleep 60000\n")
    if not said(p, "READY"):
        return False, "the export did not start"
    busy, t = [n for n in running(d).values() if n.startswith("ff")], time.time()
    if sig:
        os.kill([q for q, n in running(d).items() if n.startswith("audio-book")][-1], sig)
    try:
        code = p.wait(12 * SLOW)
    except subprocess.TimeoutExpired:
        code = "still open"
    took = time.time() - t
    time.sleep(0.5)
    left, files = running(d), os.listdir(d / "out")
    for q in left:
        os.kill(q, signal.SIGKILL)
    return bool(busy) and code == 0 and not left and not files, f"{len(busy)} helpers at work, ended with {code} after {took:.1f} s, left: {list(left.values())} {files}"


subprocess.run(["bash", ROOT / "tests/clicks/books.sh", WORK / "books"], check=True) if not (WORK / "books/old.audiobook").exists() else None
if not (LONG / "03.mp3").exists():
    LONG.mkdir(parents=True, exist_ok=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "anoisesrc=d=60:c=pink:a=0.3", "-ac", "1", "-b:a", "64k", WORK / "n.mp3"], check=True)
    for i in 1, 2, 3:
        subprocess.run(["ffmpeg", "-v", "error", "-y", "-stream_loop", "400", "-i", WORK / "n.mp3", "-c", "copy", LONG / f"0{i}.mp3"], check=True)
with cf.ThreadPoolExecutor(3) as pool:
    jobs = {"memory stays the same": pool.submit(memory), "ended from outside": pool.submit(ending, "outside", "", signal.SIGTERM),
            "window closed": pool.submit(ending, "window", "close\nclick Stop and quit\nclick Discard")}
    good = True
    for name, j in jobs.items():
        ok, text = j.result()
        good &= ok
        print("ok   " if ok else "FAIL ", f"{name}: {text}", flush=True)
sys.exit(not good)
