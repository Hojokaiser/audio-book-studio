"""Runs FFmpeg with progress and cancel."""
import os
import subprocess
import tempfile

from ...host import QUIET
from .common import AudioError, FF, last_line, run
from .planning import check


def pump(cmd, sink, feed, check):
    """Run a command and pass its output on, chunk by chunk."""
    with tempfile.TemporaryFile() as err:
        with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=err, **QUIET) as pr:
            try:
                while chunk := pr.stdout.read(1 << 18):
                    feed(chunk)
                    sink.write(chunk)
                    check()
            except BaseException:
                pr.kill()
                raise
        if pr.returncode:
            err.seek(0)
            raise AudioError(last_line(err.read().decode("utf-8", "replace")))


def watch(cmd, check):
    """Run a command to its end while still allowing Cancel."""
    with tempfile.TemporaryFile() as err:
        with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=err, **QUIET) as pr:
            try:
                while True:
                    try:
                        pr.wait(0.2)
                        break
                    except subprocess.TimeoutExpired:
                        check()
            except BaseException:
                pr.kill()
                raise
        if pr.returncode:
            err.seek(0)
            raise AudioError(last_line(err.read().decode("utf-8", "replace")))


def concat(names, out, tmp, check):
    """Join files that need their container: [(path, exact ms)]."""
    lst = os.path.join(tmp, "list.txt")
    with open(lst, "w", encoding="utf-8") as f:
        f.write("ffconcat version 1.0\n")
        for src, ms in names:
            if "\n" in src:
                raise AudioError(f"Rename this file first, its name has a line break: {src!r}")
            f.write("file '{}'\nduration {:.3f}\n".format(("file:" + src).replace("'", "'\\''"), ms / 1000))
    watch(FF + ["-f", "concat", "-safe", "0", "-i", lst, "-map", "0:a:0", "-map_metadata", "-1", "-map_chapters", "-1",
                "-c", "copy", out], check)


def decode(f, pl):
    """Command that turns a file into raw 16-bit sound."""
    return FF + ["-i", "file:" + f["path"], "-map", "0:a:0", "-ar", str(pl["rate"]), "-ac", str(pl["channels"]),
                 "-f", "s16le", "pipe:1"]


def exact(path):
    """Length in ms from the packets themselves, not from what the header claims."""
    r = run(["ffprobe", "-v", "error", "-select_streams", "a:0", "-show_entries", "packet=duration_time",
             "-of", "csv=p=0", "file:" + path])
    return round(sum(float(x.strip(",")) for x in r.stdout.split() if x.strip(",") not in ("", "N/A")) * 1000)
