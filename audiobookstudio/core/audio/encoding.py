"""Encoding with FFmpeg, fdkaac and exhale."""
import os
import subprocess
import tempfile
import wave

from ...host import QUIET
from .. import encoders
from .common import AudioError, last_line
from .planning import check
from .running import decode, exact, pump, watch

PIECE = 3_900_000_000        # exhale reads at most 4 GB of sound at once


def encoder(pl):
    """FFmpeg options for the target sound."""
    f, k = pl["format"], f"{pl['kbps']}k"
    return {"m4b": ["-c:a", "aac", "-b:a", k], "mp3": ["-c:a", "libmp3lame", "-b:a", k],
            "opus": ["-c:a", "libopus", "-b:a", k],
            "mka": ["-c:a", "flac", "-sample_fmt", "s16" if pl["bits"] <= 16 else "s32"]}[f]


class Pieces:
    """Takes raw sound of one file and has exhale encode it in pieces small enough to read.

    A piece ends at a chapter where possible, so a seam falls between two sentences."""

    def __init__(self, f, pl, tmp, check, made):
        self.f, self.pl, self.tmp, self.check, self.made = f, pl, tmp, check, made
        self.frame = 2 * pl["channels"]
        self.total = self.size = 0
        self.wav = None
        self.cut = self.next_cut()

    def next_cut(self):
        """Bytes from the start of the file at which the piece starting now has to end."""
        most = self.total + PIECE // self.frame * self.frame
        marks = [a["start"] * self.pl["rate"] // 1000 * self.frame for a in self.f["parts"]]
        return max((m for m in marks if self.total + PIECE // 4 < m <= most), default=most)

    def write(self, data):
        while data:
            if not self.wav:
                self.name = os.path.join(self.tmp, "piece.wav")
                self.wav = wave.open(self.name, "wb")
                self.wav.setparams((self.pl["channels"], 2, self.pl["rate"], 0, "NONE", ""))
            part, data = data[:self.cut - self.total], data[self.cut - self.total:]
            self.wav.writeframesraw(part)
            self.total += len(part)
            if self.total == self.cut:
                self.flush()
                self.cut = self.next_cut()

    def flush(self):
        if self.wav:
            self.wav.close()
            self.wav = None
            out = os.path.join(self.tmp, f"piece{len(self.made)}.m4a")
            watch(encoders.exhale(self.pl["preset"], self.name, out), self.check)
            os.remove(self.name)
            self.made.append((out, exact(out)))


def fdk_file(f, pl, out, check):
    """Encode one file with fdkaac."""
    with tempfile.TemporaryFile() as err:
        with subprocess.Popen(encoders.fdkaac(pl["encoder"], pl, out), stdin=subprocess.PIPE, stdout=subprocess.DEVNULL,
                              stderr=err, **QUIET) as enc:
            try:
                pump(decode(f, pl), enc.stdin, lambda b: None, check)
            except BrokenPipeError:
                pass
            except BaseException:
                enc.kill()
                raise
        if enc.returncode:
            err.seek(0)
            raise AudioError("fdkaac: " + last_line(err.read().decode("utf-8", "replace")))
