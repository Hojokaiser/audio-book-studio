"""Joins the files, copying the ones that fit without re-encoding."""
import os
import subprocess

from ...host import QUIET
from .. import encoders
from .common import AudioError, EXT, FF, last_line
from .encoding import Pieces, encoder, fdk_file
from .frames import Counter
from .running import concat, decode, exact, pump, watch


def join(p, pl, tmp, progress):
    """Make one sound file from all files. Returns (its path, exact length of each file)."""
    files, fmt = p["files"], pl["format"]
    total, lengths = sum(f["duration"] for f in files), {}
    if len(files) == 1 and pl["copied"]:
        return files[0]["path"], {}
    form = ["-ar", str(pl["rate"]), "-ac", str(pl["channels"])]

    def label(f):
        return ("Copying " if pl["why"][f["id"]] is None else "Converting ") + os.path.basename(f["path"])

    if pl["copied"] and fmt in ("opus", "mka"):          # these need their container, so join by list
        names = []
        for i, f in enumerate(files):
            src, done = f["path"], sum(lengths.values())
            progress(done / total * 0.9, label(f))
            if pl["why"][f["id"]]:
                src = os.path.join(tmp, f"{i}{EXT[fmt]}")
                watch(FF + ["-i", "file:" + f["path"], "-map", "0:a:0", "-map_metadata", "-1", "-map_chapters", "-1"] +
                      form + encoder(pl) + [src], lambda: progress(done / total * 0.9, label(f)))
            lengths[f["id"]] = exact(src)
            names.append((src, lengths[f["id"]]))
        out = os.path.join(tmp, "book" + EXT[fmt])
        concat(names, out, tmp, lambda: progress(0.92, "Joining"))
        return out, lengths

    if pl["encoder"] == "exhale":
        made, done = [], 0
        for f in files:
            w = Pieces(f, pl, tmp, lambda: progress((done + w.total * 1000 // (w.frame * pl["rate"])) / total * 0.9, label(f)), made)
            before = len(made)
            try:
                pump(decode(f, pl), w, lambda b: None, w.check)
                w.flush()
            except AudioError as e:
                raise AudioError(f"{os.path.basename(f['path'])}: {e}") from None
            finally:
                if w.wav:
                    w.wav.close()
            if not w.total:
                raise AudioError(f"{os.path.basename(f['path'])} has no readable sound.")
            lengths[f["id"]] = sum(ms for _, ms in made[before:])
            done += f["duration"]
        out = os.path.join(tmp, "book.m4a")
        concat(made, out, tmp, lambda: progress(0.92, "Joining"))
        return out, lengths

    raw = {"m4b": "adts", "mp3": "mp3", "opus": "opus", "mka": "matroska"}[fmt]
    out = os.path.join(tmp, "book." + ("aac" if fmt == "m4b" else EXT[fmt][1:]))
    plain = ["-write_xing", "0", "-id3v2_version", "0"] if fmt == "mp3" else []
    own = pl["encoder"].startswith("fdk")
    if own and not pl["copied"]:
        out = os.path.join(tmp, "book.m4a")
    pcm = ("s16le", 2) if pl["bits"] <= 16 or fmt != "mka" else ("s32le", 4)
    enc = None
    if pl["copied"]:
        sink = open(out, "wb")
    else:                       # one encoder for the whole book, so there are no gaps between files
        errs = open(os.path.join(tmp, "encoder.txt"), "w+b")
        enc = subprocess.Popen(encoders.fdkaac(pl["encoder"], pl, out) if own else
                               FF[:2] + FF[3:] + ["-f", pcm[0], "-ar", str(pl["rate"]), "-ac", str(pl["channels"]),
                                                  "-i", "pipe:0"] + encoder(pl) + ["-f", raw, out],
                               stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=errs, **QUIET)
        sink = enc.stdin
    try:
        for f in files:
            done, src = sum(lengths.values()), FF + ["-i", "file:" + f["path"], "-map", "0:a:0",
                                                     "-map_metadata", "-1", "-map_chapters", "-1"]
            if enc:
                state = {"n": 0}
                ms = lambda: state["n"] * 1000 // (pcm[1] * pl["channels"] * pl["rate"])
                feed = lambda b: state.update(n=state["n"] + len(b))
                cmd = src + form + ["-f", pcm[0], "pipe:1"]
            else:
                c = Counter("aac" if fmt == "m4b" else "mp3")
                ms, feed = (lambda: c.samples * 1000 // pl["rate"]), c.feed
                how = ["-c", "copy"] if pl["why"][f["id"]] is None else form + encoder(pl)
                cmd = src + how + plain + ["-f", raw, "pipe:1"]
            try:
                if own and pl["copied"] and pl["why"][f["id"]]:
                    part = os.path.join(tmp, "odd.aac")
                    fdk_file(f, pl, part, lambda: progress(done / total * 0.9, label(f)))
                    with open(part, "rb") as odd:
                        while b := odd.read(1 << 18):
                            feed(b)
                            sink.write(b)
                    os.remove(part)
                else:
                    pump(cmd, sink, feed, lambda: progress((done + ms()) / total * 0.9, label(f)))
            except BrokenPipeError:
                break
            except AudioError as e:
                raise AudioError(f"{os.path.basename(f['path'])}: {e}") from None
            if not ms():
                raise AudioError(f"{os.path.basename(f['path'])} has no readable sound.")
            lengths[f["id"]] = ms()
        try:
            sink.close()
        except BrokenPipeError:
            pass
        if enc and enc.wait():
            errs.seek(0)
            why = last_line(errs.read().decode("utf-8", "replace"))
            if "unsupported profile" in why:
                why = "Your fdkaac was made without HE-AAC. Choose AAC-LC, or use a full version of fdkaac."
            raise AudioError(why)
    except BaseException:
        if enc:
            enc.kill()
            enc.wait()
        raise
    finally:
        try:
            sink.close()
        except OSError:
            pass
        if enc:
            errs.close()
    return out, lengths
