#!/usr/bin/env python3
"""Component updates that go well and that go wrong, with a small made-up FFmpeg from a source on this computer.

  components.py <folder of an unpacked AppImage> <work folder>      nothing is loaded from the internet
"""
import concurrent.futures as cf, hashlib, http.server, io, json, os, pathlib, shutil, ssl, subprocess, sys, tarfile, threading, time

app, work = (pathlib.Path(x).resolve() for x in sys.argv[1:3])
shutil.rmtree(work, ignore_errors=True)
work.mkdir(parents=True)
SLOW = int(os.environ.get("ABS_PATIENCE", 1))
ENCODERS = " A....D aac  x\n A....D libopus  x\n A....D flac  x\n"
MP3 = " A....D libmp3lame  x\n"


def archive(text=ENCODERS + MP3, code=0, evil=False):
    b = io.BytesIO()
    with tarfile.open(fileobj=b, mode="w:xz") as t:
        def put(name, data, mode=0o755):
            i = tarfile.TarInfo(name)
            i.size, i.mode = len(data), mode
            t.addfile(i, io.BytesIO(data))
        for n in ("ffmpeg", "ffprobe", "ffplay"):
            put(f"ffmpeg-x/bin/{n}", f"#!/bin/sh\ncat <<'X'\nffmpeg version n9.9\n{text}X\nexit {code}\n".encode())
        put("ffmpeg-x/LICENSE.txt", b"licence", 0o644)
        if evil:
            put("ffmpeg-x/../../../../escaped", b"bad")
    return b.getvalue()


GOOD = archive()
FILES = {"good": GOOD, "sum": GOOD, "cut": GOOD, "slow": GOOD * 400, "new": GOOD, "told": GOOD, "evil": archive(evil=True), "broken": archive(code=1),
         "nomp3": archive(ENCODERS), "junk": os.urandom(5000)}


class Source(http.server.BaseHTTPRequestHandler):
    def log_message(self, *a): pass

    def do_GET(self):
        case, _, what = self.path[1:].partition("/")
        if case not in FILES:
            return self.send_error(404)
        data = FILES[case]
        if what == "list":
            v, day = ("8.1", "2026-12-27") if case == "new" else ("9.9", "2026-12-27")
            name = lambda v: f"ffmpeg-n{v}-latest-linux64-gpl-{v}.tar.xz"
            a = [{"name": n, "size": len(data), "digest": "sha256:" + hashlib.sha256(data + (b"x" if case == "sum" else b"")).hexdigest(),
                  "updated_at": day + "T10:00:00Z", "browser_download_url": f"https://localhost:{PORT}/{case}/file"}
                 for n in ("ffmpeg-master-latest-linux64-gpl.tar.xz", name("7.1"), name(v), name(v).replace("gpl", "gpl-shared"))]
            data = json.dumps({"assets": a}).encode()
        self.send_response(200)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        try:
            if what == "file" and case == "cut":
                self.wfile.write(data[:len(data) // 2])
                self.close_connection = True
            elif what == "file" and case == "slow":
                for i in range(0, len(data), 4000):
                    self.wfile.write(data[i:i + 4000])
                    time.sleep(0.2 * SLOW)
            else:
                self.wfile.write(data)
        except OSError:
            pass


subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost",
                "-keyout", work / "k.pem", "-out", work / "c.pem"], check=True, capture_output=True)
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Source)
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(work / "c.pem", work / "k.pem")
server.socket = tls.wrap_socket(server.socket, server_side=True)
PORT = server.server_address[1]
threading.Thread(target=server.serve_forever, daemon=True).start()

OPEN = "click [Components and updates]\nsleep 200\nwait\n"


def play(case, script, again=False):
    d = work / case
    if not again:
        (d / "home").mkdir(parents=True)
        subprocess.run(["cp", "-al", app, d / "app"], check=True)      # same files, not copied
        (d / "app/bin/update.json").unlink()
        (d / "app/bin/update.json").write_text(json.dumps({"index": "", "key": "", "ffmpeg": f"https://localhost:{PORT}/{case}/list"}))
        p = d / "app/bin/parts/ffmpeg/part.json"
        x = json.loads(p.read_text()) | {"version": "8.1.20261226"}
        p.unlink()
        p.write_text(json.dumps(x))
    (d / "s.txt").write_text(script)
    env = {"PATH": os.environ["PATH"], "HOME": str(d / "home"), "ABS_DATA": str(d / "data"), "CURL_CA_BUNDLE": str(work / "c.pem"), "LANG": "C.UTF-8", "ABS_PATIENCE": str(SLOW),
           "SDL_AUDIODRIVER": "dummy", "SDL_VIDEO_DRIVER": "offscreen", "SDL_RENDER_DRIVER": "software", "XDG_RUNTIME_DIR": str(d)}
    r = subprocess.run([d / "app/AppRun", "--script", "s.txt"], cwd=d, env=env, capture_output=True, text=True, timeout=60 * SLOW)
    left = sorted(f.name for f in (d / "data/parts").iterdir() if f.name != "off.json") if (d / "data/parts").exists() else []
    return r.returncode == 0, left, (r.stdout + r.stderr)[-600:]


def refused(case, text):
    ok, left, log = play(case, OPEN + f"click Update\nsleep 200\nwait\nexpect Updating FFmpeg did not finish\nexpect {text}\nshot x.bmp\n")
    return ok and left == [] and not list(work.rglob("escaped")), f"{left} {log}"


def good():
    ok, left, log = play("good", OPEN + "click Update\nsleep 200\nwait\nexpect The change is ready\n")
    if not ok or left != ["ffmpeg-9.9.20261227"]:
        return False, f"update: {left} {log}"
    bin_ = work / "good/data/parts" / left[0] / "bin"
    if sorted(x.name for x in bin_.iterdir()) != ["ffmpeg", "ffprobe"]:
        return False, "wrong files"
    ok, left, log = play("good", OPEN + "expect FFmpeg 9.9, built 2026-12-27\nabsent is ready to load\nclick Go back\nsleep 200\nexpect The change is ready\n", True)
    if not ok:
        return False, f"second start: {left} {log}"
    ok, left, log = play("good", OPEN + "expect FFmpeg 8.1, built 2026-12-26\nabsent Go back\nexpect is ready to load\nclick Update\nsleep 200\nwait\nexpect The change is ready\n", True)
    if not ok or left != ["ffmpeg-9.9.20261227"]:
        return False, f"third start, the same again: {left} {log}"
    ok, left, log = play("good", OPEN + "expect FFmpeg 9.9, built 2026-12-27\n", True)
    return ok, f"fourth start: {left} {log}"


def simple(case, script, first=OPEN):
    ok, left, log = play(case, first + script)
    return ok and left == [], f"{left} {log}"


TESTS = {
    "update, start, go back, update again": good,
    "wrong checksum": lambda: refused("sum", "FFmpeg arrived damaged"),
    "download cut off": lambda: refused("cut", "Could not load"),
    "not an archive": lambda: refused("junk", "FFmpeg could not be unpacked"),
    "archive that writes elsewhere": lambda: refused("evil", "FFmpeg could not be unpacked"),
    "program that does not run": lambda: refused("broken", "The new FFmpeg does not work"),
    "program without MP3": lambda: refused("nomp3", "The new FFmpeg cannot write libmp3lame"),
    "cancelled": lambda: simple("slow", "click Update\nsleep 1500\nclick Cancel\nsleep 300\nwait\nexpect is ready to load\nabsent The change is ready\n"),
    "notice at the start": lambda: simple("told", "look\nsleep 200\nwait\nexpect FFmpeg 9.9, built 2026-12-27 is ready to load\nclick Show\nsleep 200\nexpect Update\n", ""),
    "built a day later: no update": lambda: simple("new", "absent is ready to load\nexpect Look\n"),
    "source not reachable": lambda: simple("gone", "absent is ready to load\nclick Look\nsleep 200\nwait\nexpect Looking for FFmpeg did not finish\n"),
}
bad = 0
with cf.ThreadPoolExecutor(int(os.environ.get("JOBS", 3))) as pool:
    for name, job in [(n, pool.submit(f)) for n, f in TESTS.items()]:
        try:
            ok, why = job.result()
        except Exception as e:
            ok, why = False, repr(e)[-600:]
        print(f"ok    {name}" if ok else f"FAIL  {name}\n      {why}")
        bad += not ok
sys.exit(bad > 0)
