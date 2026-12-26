"""Finding audio files and reading what is in them."""
import hashlib
import json
import os
import subprocess

from ...host import DATA, QUIET
from .. import model, tags
from .common import AudioError, FF, NAMES, last_line, run

EXTS = ["mp3", "m4a", "m4b", "mp4", "aac", "flac", "ogg", "oga", "opus", "wav", "wma", "mka", "aif", "aiff", "ape", "wv", "ac3"]


def find(paths):
    """Audio files among these paths, looking inside folders."""
    out = []
    for path in paths:
        if os.path.isdir(path):
            for d, dirs, names in os.walk(path):
                dirs[:] = [x for x in dirs if not x.startswith(".")]
                out += [os.path.join(d, n) for n in names
                        if not n.startswith(".") and os.path.splitext(n)[1][1:].lower() in EXTS]
        else:
            out.append(path)
    return out


def inspect(path):
    r = run(["ffprobe", "-v", "error", "-of", "json", "-show_format", "-show_streams", "-show_chapters", "file:" + path])
    if r.returncode:
        raise AudioError(last_line(r.stderr))
    return json.loads(r.stdout)


def probe(path):
    path = os.path.abspath(path)
    d = inspect(path)
    s = next((x for x in d["streams"] if x["codec_type"] == "audio"), None)
    if not s:
        raise AudioError("There is no sound in this file.")
    if s.get("codec_tag_string") in ("aavd", "drms") or path.lower().endswith((".aax", ".aa")):
        raise AudioError("This file is copy-protected and cannot be read.")
    fmt = d["format"]
    dur = float(s.get("duration") or fmt.get("duration") or 0)
    if dur <= 0:
        raise AudioError("The length of this file is unknown. It may be damaged.")
    t = tags.read({**(s.get("tags") or {}), **(fmt.get("tags") or {})})
    f = {"id": model.new_id(), "path": path, "duration": round(dur * 1000), "codec": s.get("codec_name", "unknown"),
         "profile": s.get("profile", ""), "rate": int(s["sample_rate"]), "channels": int(s["channels"]),
         "bits": int(s.get("bits_per_raw_sample") or 0) or 16,
         "bitrate": int(s.get("bit_rate") or fmt.get("bit_rate") or 0), "tags": t, "marks": []}
    for i, c in enumerate(sorted(d.get("chapters") or [], key=lambda c: float(c["start_time"])), 1):
        start = round(float(c["start_time"]) * 1000)
        if start < f["duration"] and not (f["marks"] and start <= f["marks"][-1]["start"]):
            f["marks"].append({"start": start, "name": (c.get("tags") or {}).get("title") or f"Chapter {i}"})
    pic = next((x for x in d["streams"] if x["codec_type"] == "video" and x["disposition"].get("attached_pic")), None)
    if pic:
        f["cover"] = cover(path, pic["index"], pic["codec_name"])
    return f


def cover(path, index, codec):
    """Save the picture inside a file once, and return where."""
    ext = {"mjpeg": ".jpg", "png": ".png"}.get(codec)
    if not ext:
        return None
    r = subprocess.run(FF + ["-i", "file:" + path, "-map", f"0:{index}", "-c", "copy", "-frames:v", "1",
                             "-f", "image2pipe", "pipe:1"], stdin=subprocess.DEVNULL, capture_output=True, **QUIET)
    if r.returncode or not r.stdout:
        return None
    return keep_cover(r.stdout, ext)


def keep_cover(data, ext):
    out = os.path.join(DATA, "covers", hashlib.sha256(data).hexdigest()[:24] + ext)
    if not os.path.exists(out):
        os.makedirs(os.path.dirname(out), exist_ok=True)
        part = f"{out}.{model.new_id()}"        # several files with the same picture load at once
        with open(part, "wb") as f:
            f.write(data)
        os.replace(part, out)
    return out


def describe(f):
    ch = {1: "mono", 2: "stereo"}.get(f["channels"], f"{f['channels']} channels")
    name = "PCM" if f["codec"].startswith("pcm_") else NAMES.get(f["codec"], f["codec"].upper())
    if f["codec"] == "aac" and f["profile"] not in ("LC", ""):
        name = f["profile"]
    return f"{name}, {f['rate'] / 1000:g} kHz, {ch}"
