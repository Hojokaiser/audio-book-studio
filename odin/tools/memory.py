"""released.json: the version and content of every part that went out. Safe to use from several scripts at once."""
import contextlib, fcntl, json, pathlib

FILE = pathlib.Path(__file__).resolve().parent.parent / "released.json"


def read():
    return json.loads(FILE.read_text()) if FILE.exists() else {}


@contextlib.contextmanager
def change():
    with open(FILE.parent / "build/lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        known = read()
        yield known
        FILE.write_text(json.dumps(known, indent=1, sort_keys=True) + "\n")
