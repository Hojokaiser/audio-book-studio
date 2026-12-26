"""The programs the user can bring along, and the notice about them."""
import os
import re
import subprocess
import time

from ...host import QUIET
from .settings import _load, _save

TOOLS = {
    "fdkaac": {"name": "fdkaac", "file": "fdkaac.exe", "ask": ["-h"], "says": r"^fdkaac (\S+)",
               "maker": "the FDK AAC library by Fraunhofer IIS and the fdkaac program by nu774",
               "site": "https://github.com/nu774/fdkaac"},
    "exhale": {"name": "exhale", "file": "exhale.exe", "ask": ["-V"], "says": r"^exhale (\S+)",
               "maker": "exhale by Christian R. Helmrich, project ecodis",
               "site": "https://gitlab.com/ecodis/exhale"},
}

# choice in the project: (label, tool)
CHOICES = {"ffmpeg": ("FFmpeg AAC (built in)", None), "fdk-lc": ("fdkaac, AAC-LC", "fdkaac"),
           "fdk-he": ("fdkaac, HE-AAC", "fdkaac"), "fdk-he2": ("fdkaac, HE-AAC v2 (stereo)", "fdkaac"),
           "exhale": ("exhale, xHE-AAC", "exhale")}

# exhale's presets and their stereo bitrate; the others give a warning or refuse common sample rates
PRESETS = {**{c: 36 + 12 * i for i, c in enumerate("abcdefg") if c != "a"}, **{str(i): 48 + 16 * i for i in range(2, 10)}}

NOTICE = """{name} is separate software made by others: {maker}. It is not included with Audio Book Studio, not \
downloaded by it, and its makers have nothing to do with this app.

By choosing it you confirm that:

• You obtained {name} yourself and may use it under its own licence.
• AAC, HE-AAC and xHE-AAC can be covered by patents. The licence of {name} grants no patent rights. Whether you need \
a patent licence depends on your country and on what you do with the files, and getting one is up to you.
• You only choose a program file you trust. Audio Book Studio runs it on your computer with your rights.
• {name} is used as it is, without any warranty from its makers or from Audio Book Studio.

This is a notice, not legal advice."""


class EncoderError(Exception):
    pass


def notice(tool):
    return NOTICE.format(**TOOLS[tool])


def path(tool):
    """The program the user chose, or None if there is none or it is gone."""
    d = _load().get(tool)
    p = d.get("path") if isinstance(d, dict) and d.get("agreed") else None
    return p if p and os.path.isfile(p) else None


def test(tool, file):
    """Start the program once and return its version. EncoderError if it is something else."""
    t = TOOLS[tool]
    try:
        r = subprocess.run([file] + t["ask"], stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           timeout=10, encoding="utf-8", errors="replace", **QUIET)
    except subprocess.TimeoutExpired:
        raise EncoderError("The program did not answer.") from None
    except OSError as e:
        raise EncoderError(f"The program could not be started: {e.strerror or e}") from None
    m = re.search(t["says"], r.stdout, re.M)
    if not m:
        raise EncoderError(f"This does not seem to be {t['name']}.")
    return m[1]


def choose(tool, file):
    """Remember a program. Call only after the user agreed to the notice."""
    version = test(tool, file)
    d = _load()
    d[tool] = {"path": os.path.abspath(file), "version": version, "agreed": time.strftime("%Y-%m-%d")}
    _save(d)
    return version


def forget(tool):
    d = _load()
    d.pop(tool, None)
    _save(d)
