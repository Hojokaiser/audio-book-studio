#!/usr/bin/env python3
"""Makes the update files that the program offers to users.

  release.py setup <https address>      once: makes your signing key and remembers where the files will be
  release.py tools <system> <folder> <version of FFmpeg>    makes a part out of helper programs (used by package.sh for FFmpeg)
  release.py pack <system>...           update files of the parts in build/, into ../dist/updates/
"""
import gzip, hashlib, io, json, os, pathlib, re, sys, tarfile, time
import memory
from cryptography.hazmat.primitives import serialization as ser
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey

ROOT = pathlib.Path(__file__).resolve().parent.parent
KEY = pathlib.Path(os.environ.get("ABS_KEY", pathlib.Path.home() / ".config/audio-book-studio-release/key.pem"))
CONFIG = pathlib.Path(os.environ.get("ABS_UPDATE_JSON", ROOT / "update.json"))
OUT = pathlib.Path(os.environ.get("ABS_UPDATES", ROOT.parent / "dist/updates"))


def public(key):
    return key.public_key().public_bytes(ser.Encoding.Raw, ser.PublicFormat.Raw).hex()


def setup(address):
    if not address.startswith("https://"):
        sys.exit("error: the address has to start with https://")
    if KEY.exists():
        key = ser.load_pem_private_key(KEY.read_bytes(), None)
    else:
        key = Ed25519PrivateKey.generate()
        KEY.parent.mkdir(parents=True, exist_ok=True, mode=0o700)
        with open(os.open(KEY, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "wb") as f:
            f.write(key.private_bytes(ser.Encoding.PEM, ser.PrivateFormat.PKCS8, ser.NoEncryption()))
        print(f"Your signing key is {KEY}\nKeep a copy in a safe place and never share it: whoever has it can send programs to your users,\n"
              "and without it you cannot make updates for the versions that are out.")
    CONFIG.write_text(json.dumps({"index": address.rstrip("/") + "/index.json", "key": public(key)}) + "\n")
    print("Now make the packages again with ./package.sh: they know the address from then on.")


def tools(system, folder, ffmpeg):
    # 9.1.20261226: the version of FFmpeg and the day it came in, as in src/core/updates/components.odin
    new = ".".join(re.match(r"(\d+)\.(\d+)", ffmpeg).groups()) + time.strftime(".%Y%m%d")
    folder = pathlib.Path(folder)
    h = hashlib.sha256()
    for p in sorted(folder.rglob("*")):
        if p.is_file() and p.name != "part.json":
            h.update(p.relative_to(folder).as_posix().encode() + b"\0" + p.read_bytes())
    with memory.change() as known:
        was = known.get(f"ffmpeg ({system})")
        version = was["version"] if was and was["content"] == h.hexdigest() and was["version"].count(".") == 2 else new
        known[f"ffmpeg ({system})"] = {"version": version, "content": h.hexdigest()}
    (folder / "part.json").write_text(json.dumps({"id": "ffmpeg", "name": "FFmpeg", "about": "Reads, converts and plays sound", "version": version,
                                                  "system": system, "kind": "tools", "gives": {}, "uses": {}}))


def pack(systems):
    if not KEY.exists():
        sys.exit("error: there is no signing key yet: ./release.sh setup https://address-of-the-files")
    key = ser.load_pem_private_key(KEY.read_bytes(), None)
    if json.loads(CONFIG.read_text()).get("key") != public(key):
        sys.exit(f"error: {KEY} is not the key in update.json, so nobody could use these updates")
    OUT.mkdir(parents=True, exist_ok=True)
    known = OUT / "index.json"
    offers = {(x["id"], x["system"]): x for x in json.loads(known.read_text())["parts"]} if known.exists() else {}
    notes, new = os.environ.get("NOTES", ""), []
    for system in systems:
        folders = [d for d in (ROOT / "build" / system / "parts").iterdir()] + [ROOT / "build" / system / "ffmpeg"]
        for d in sorted(x for x in folders if (x / "part.json").exists()):
            p = json.loads((d / "part.json").read_text())
            name = f"{p['id']}-{p['version']}-{system}.abspart"
            was = offers.get((p["id"], system), {})
            if was.get("version") == p["version"] and (OUT / name).exists():
                continue
            b = io.BytesIO()
            with gzip.GzipFile(fileobj=b, mode="wb", compresslevel=9, mtime=0) as g, tarfile.open(fileobj=g, mode="w", format=tarfile.USTAR_FORMAT) as t:
                for f in sorted(d.rglob("*")):
                    if f.is_file():
                        i = tarfile.TarInfo(f.relative_to(d).as_posix())
                        i.size, i.mode = f.stat().st_size, 0o755 if os.access(f, os.X_OK) else 0o644
                        t.addfile(i, io.BytesIO(f.read_bytes()))
            data = b"ABSPART1" + key.sign(b.getvalue()) + b.getvalue()
            (OUT / name).write_bytes(data)
            offers[p["id"], system] = {"id": p["id"], "name": p["name"], "version": p["version"], "system": system, "file": name, "size": len(data), "notes": notes}
            new.append((name, len(data)))
            if was and was["file"] != name:
                (OUT / was["file"]).unlink(missing_ok=True)
    known.write_text(json.dumps({"parts": [offers[k] for k in sorted(offers)]}, indent=1) + "\n")
    print(f"{len(new)} new update files in {OUT}" + "".join(f"\n  {n}  {s // 1024} KB" for n, s in new))
    print("Upload them first and index.json last." if new else "Nothing changed since the last release.")


match sys.argv[1:]:
    case ["setup", address]: setup(address)
    case ["tools", system, folder, ffmpeg]: tools(system, folder, ffmpeg)
    case ["pack", *systems] if systems: pack(systems)
    case _: sys.exit(__doc__)
