"""Decides what is copied and what must be converted."""
import os

from .. import encoders
from .common import EXT, HOME, RATES
from .reading import describe


def signature(f):
    """Files with the same signature can be joined as they are."""
    c = f["codec"]
    if c == "opus":
        return c, 48000, f["channels"]
    return (c, f["rate"], f["channels"]) + ((f["bits"],) if c == "flac" else ())


def copyable(f, alone):
    c = f["codec"]
    return c in ("mp3", "opus", "flac") or c == "aac" and (alone or f["profile"] == "LC") or c == "alac" and alone


def plan(p):
    """What the export will do: format, target sound, and for each file None (copied) or why it is converted."""
    out, files = p["out"], p["files"]
    alone, fmt = len(files) == 1, out["format"]
    weight = {}
    if out["copy"]:
        for f in files:
            if copyable(f, alone) and fmt in ("auto", HOME[f["codec"]]):
                weight[signature(f)] = weight.get(signature(f), 0) + f["duration"]
    why, enc = {}, "ffmpeg"
    if weight:
        best = max(weight, key=weight.get)
        like = [f for f in files if copyable(f, alone) and signature(f) == best]
        fmt = HOME[best[0]]
        for f in files:
            why[f["id"]] = None if f in like else f"{describe(f)}, but the rest is {describe(like[0])}" \
                if signature(f) != best else f"{f['profile']} sound cannot be joined as it is"
        rate, channels, bits = best[1], best[2], like[0]["bits"]
        if fmt == "m4b" and out["encoder"].startswith("fdk") and best[0] == "aac" and not alone:
            enc = "fdk-lc"                      # only AAC-LC can be joined with copied AAC-LC
        kbps = max(32, round(sum(f["bitrate"] * f["duration"] for f in like) /
                             sum(f["duration"] for f in like) / 1000)) if best[0] != "flac" else 0
    else:
        fmt = "m4b" if fmt == "auto" else fmt
        reason = "You chose to convert everything" if not out["copy"] else f"This sound cannot go into {EXT[fmt]} as it is"
        why = {f["id"]: reason for f in files}
        top = max((f["rate"] for f in files), default=44100)
        rate = top if fmt == "mka" else 48000 if fmt == "opus" else next((r for r in RATES if r >= top), 48000)
        channels = 1 if out["mono"] or all(f["channels"] == 1 for f in files) else 2
        bits = max((f["bits"] for f in files), default=16)
        kbps = out["bitrate"] or (48 if fmt == "opus" else 64) * channels
        if fmt == "m4b":
            enc = out["encoder"]
        if enc == "fdk-he2" and channels == 1:
            enc = "fdk-he"                      # version 2 only adds something to stereo
        if enc.startswith("fdk-he"):
            rate = max(rate, 32000)
            kbps = min(out["bitrate"] or 32 * (channels if enc == "fdk-he" else 1), 64 if channels == 1 or enc == "fdk-he2" else 128)
        elif enc == "exhale":
            rate = 48000 if rate == 48000 else 44100
            kbps = round(encoders.PRESETS[out["preset"]] * (0.6 if channels == 1 else 1))
    return {"format": fmt, "why": why, "rate": rate, "channels": channels, "bits": bits, "kbps": min(kbps, 320),
            "encoder": enc, "preset": out["preset"],
            "copied": sum(v is None for v in why.values()), "converted": sum(v is not None for v in why.values())}


def summary(p):
    """(headline, detail) for the plan."""
    pl, n = plan(p), len(p["files"])
    if not n:
        return "", ""
    if not pl["converted"]:
        f = p["files"][0]
        return "No re-encoding", f"{'All ' + str(n) + ' files are' if n > 1 else 'The file is'} {describe(f)}. The sound is copied untouched."
    to = f"{EXT[pl['format']]}, {pl['rate'] / 1000:g} kHz, {'mono' if pl['channels'] == 1 else 'stereo' if pl['channels'] == 2 else str(pl['channels']) + ' channels'}"
    if pl["format"] != "mka":
        to += f", {'about ' if pl['encoder'] == 'exhale' else ''}{pl['kbps']} kbit/s"
    if pl["encoder"] != "ffmpeg":
        to += f", with {encoders.CHOICES[pl['encoder']][0]}"
    if pl["copied"]:
        return f"{pl['copied']} of {n} files copied untouched", f"{pl['converted']} converted to match: {to}"
    return "Everything is converted", to


def check(p, dest=None):
    """Reasons the export cannot run."""
    if not p["files"]:
        return ["Add at least one audio file."]
    out = [f"File not found: {f['path']}" for f in p["files"] if not os.path.exists(f["path"])]
    if p["cover"] and not os.path.exists(p["cover"]):
        out.append(f"Cover picture not found: {p['cover']}")
    pl = plan(p)
    tool = encoders.CHOICES[pl["encoder"]][1]
    if pl["converted"] and tool and not encoders.path(tool):
        out.append(f"Choose your {tool} program under Output, or another encoder.")
    if dest and os.path.exists(dest) and any(os.path.exists(f["path"]) and os.path.samefile(dest, f["path"])
                                             for f in p["files"]):
        out.append("The book cannot replace one of its own files. Choose another name.")
    return out
