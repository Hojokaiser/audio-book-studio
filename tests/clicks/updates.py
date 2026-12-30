#!/usr/bin/env python3
"""Updates of the program's own parts, good and bad ones, signed with a key made for this test and from a source on this computer.

  updates.py <folder of an unpacked AppImage> <work folder>      nothing is loaded from the internet
"""
import concurrent.futures as cf, functools, http.server, io, json, os, pathlib, shutil, ssl, subprocess, sys, tarfile, threading
from cryptography.hazmat.primitives import serialization as ser
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

app, work = (pathlib.Path(x).resolve() for x in sys.argv[1:3])
shutil.rmtree(work, ignore_errors=True)
(work / "web").mkdir(parents=True)
SLOW = int(os.environ.get("ABS_PATIENCE", 1))
KEY, OTHER = Ed25519PrivateKey.generate(), Ed25519PrivateKey.generate()
PART = app / "bin/parts/flow-tips"
HAVE = json.loads((PART / "part.json").read_text())
OLD, NEW = HAVE["version"], HAVE["version"] + ".1"
OPEN = "click [Components and updates]\nsleep 200\nwait\n"
DOWN = "move #2 Look\nwheel -4\nsleep 300\nshot y.bmp\n"
FAILED = "click #2 Look\nsleep 200\nwait\nexpect 1 part can be updated\nclick Update\nsleep 200\nwait\nexpect Updating did not finish\nexpect "


def offer(case, key=KEY, version=NEW, uses=None, library=None, damage=False, told=None):
    """One part file and the list that offers it. told: the version the list claims."""
    d, b = work / "web" / case, io.BytesIO()
    d.mkdir()
    info = {**HAVE, "version": version, "uses": {**HAVE["uses"], **(uses or {})}}
    with tarfile.open(fileobj=b, mode="w:gz", format=tarfile.USTAR_FORMAT) as t:
        for name, data in {"part.json": json.dumps(info).encode(), "flow-tips.so": library or (PART / "flow-tips.so").read_bytes()}.items():
            i = tarfile.TarInfo(name)
            i.size, i.mode = len(data), 0o644
            t.addfile(i, io.BytesIO(data))
    data = bytearray(b"ABSPART1" + key.sign(b.getvalue()) + b.getvalue())
    if damage:
        data[len(data) // 2] ^= 1
    (d / "x.abspart").write_bytes(data)
    (d / "index.json").write_text(json.dumps({"parts": [{"id": "flow-tips", "name": HAVE["name"], "version": told or version, "system": "linux",
                                                         "file": "x.abspart", "size": len(data), "notes": "Test"}]}))


class Quiet(http.server.SimpleHTTPRequestHandler):
    def log_message(self, *a): pass


subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=localhost", "-addext", "subjectAltName=DNS:localhost",
                "-keyout", work / "k.pem", "-out", work / "c.pem"], check=True, capture_output=True)
server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=work / "web"))
tls = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
tls.load_cert_chain(work / "c.pem", work / "k.pem")
server.socket = tls.wrap_socket(server.socket, server_side=True)
threading.Thread(target=server.serve_forever, daemon=True).start()
HERE = f"https://localhost:{server.server_address[1]}"


def play(case, script, again=False):
    d = work / "run" / case
    if not again:
        (d / "home").mkdir(parents=True)
        subprocess.run(["cp", "-al", app, d / "app"], check=True)      # same files, not copied
        (d / "app/bin/update.json").unlink()
        (d / "app/bin/update.json").write_text(json.dumps({"index": f"{HERE}/{case}/index.json", "ffmpeg": f"{HERE}/none",
                                                           "key": KEY.public_key().public_bytes(ser.Encoding.Raw, ser.PublicFormat.Raw).hex()}))
    (d / "s.txt").write_text(script)
    env = {"PATH": os.environ["PATH"], "HOME": str(d / "home"), "ABS_DATA": str(d / "data"), "CURL_CA_BUNDLE": str(work / "c.pem"), "LANG": "C.UTF-8",
           "ABS_PATIENCE": str(SLOW), "SDL_AUDIODRIVER": "dummy", "SDL_VIDEO_DRIVER": "offscreen", "SDL_RENDER_DRIVER": "software", "XDG_RUNTIME_DIR": str(d)}
    r = subprocess.run([d / "app/AppRun", "--script", "s.txt"], cwd=d, env=env, capture_output=True, text=True, timeout=60 * SLOW)
    left = sorted(f.name for f in (d / "data/parts").iterdir() if f.name != "off.json") if (d / "data/parts").exists() else []
    return r.returncode == 0, left, (r.stdout + r.stderr)[-600:]


def good():
    offer("good")
    steps = [("look\nsleep 200\nwait\nexpect 1 part can be updated\nclick Show\nsleep 200\nexpect 1 part can be updated\nshot x.bmp\nclick Update\nsleep 200\nwait\nexpect The change is ready\n", 1),
             (OPEN + "click #2 Look\nsleep 200\nwait\nexpect Everything is up to date\n" + DOWN + f"expect {HAVE['name']} {NEW}\nclick Go back\nsleep 200\nshot z.bmp\nexpect The change is ready\n", None),
             (OPEN + DOWN + f"expect {HAVE['name']} {OLD}\nabsent Go back\n", None)]
    for n, (script, count) in enumerate(steps):
        ok, left, log = play("good", script, n > 0)
        if not ok or count and left != [f"flow-tips-{NEW}"]:
            return False, f"start {n + 1}: {left} {log}"
    return True, ""


def refused(case, text, **how):
    offer(case, **how)
    ok, left, log = play(case, OPEN + FAILED + text + "\n")
    return ok and left == [], f"{left} {log}"


def silent(case, **how):
    offer(case, **how)
    ok, left, log = play(case, "look\nsleep 300\nwait\nabsent can be updated\n" + OPEN + "click #2 Look\nsleep 200\nwait\nexpect Everything is up to date\n")
    return ok and left == [], f"{left} {log}"


def unreachable():
    ok, left, log = play("gone", "look\nsleep 300\nwait\nabsent did not finish\n" + OPEN + "click #2 Look\nsleep 200\nwait\nexpect Looking for updates did not finish\n")
    return ok and left == [], f"{left} {log}"


TESTS = {
    "notice at the start, update, start, go back": good,
    "signed with another key": lambda: refused("forged", "This part is damaged or not from the makers", key=OTHER),
    "one changed byte": lambda: refused("damaged", "This part is damaged or not from the makers", damage=True),
    "older part, offered as newer": lambda: refused("replay", "is not newer than what came with", version="0.1", told="99.0"),
    "does not fit the other parts": lambda: refused("unfit", "does not fit with the other parts", uses={"main.push": "0000000000"}),
    "cannot be loaded": lambda: refused("broken", "The new parts do not work", library=b"no library"),
    "same version: silent": lambda: silent("same", version=OLD),
    "source not reachable: silent at the start": unreachable,
}
bad = 0
with cf.ThreadPoolExecutor(int(os.environ.get("JOBS", 3))) as pool:
    for name, job in [(n, pool.submit(f)) for n, f in TESTS.items()]:
        try:
            ok, why = job.result()
        except Exception as e:
            ok, why = False, repr(e)[-600:]
        print(f"ok    {name}" if ok else f"FAIL  {name}\n      {why}", flush=True)
        bad += not ok
sys.exit(bad > 0)
