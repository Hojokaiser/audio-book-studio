"""Finding pauses, and with them the likely starts of chapters."""
import os
import re
import subprocess
import threading
from concurrent.futures import ThreadPoolExecutor

from ...host import QUIET
from .common import AudioError


def quiet(path, duration, pause, progress):
    """Every pause of at least `pause` seconds: (start, end) in ms."""
    cmd = ["ffmpeg", "-hide_banner", "-nostdin", "-nostats", "-i", "file:" + path, "-map", "0:a:0", "-af",
           f"silencedetect=n=-38dB:d={pause}", "-f", "null", "-progress", "pipe:2", "-"]
    out, start = [], None
    with subprocess.Popen(cmd, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
                          encoding="utf-8", errors="replace", **QUIET) as pr:
        try:
            for line in pr.stderr:
                m = re.search(r"silence_(start|end): (-?[\d.]+)", line)
                if m and m[1] == "start":
                    start = max(0, round(float(m[2]) * 1000))
                elif m and start is not None:
                    out.append((start, round(float(m[2]) * 1000)))
                    start = None
                m = re.match(r"out_time_us=(\d+)", line)
                if m:
                    progress(int(m[1]) / 1000 / duration, "Listening for pauses")
        except BaseException:
            pr.kill()
            raise
    if pr.returncode:
        raise AudioError("FFmpeg could not read this file.")
    if start is not None:
        out.append((start, duration))
    return out


def silences(path, duration, pause, apart, progress):
    """Starts of speech after a pause of `pause` seconds, at least `apart` ms from each other."""
    out, last = [], 0
    for _, end in quiet(path, duration, pause, progress):
        ms = max(0, end - 400)
        if ms - last >= apart and duration - ms >= 5000:
            out.append(ms)
            last = ms
    return out


def places(files, count, progress):
    """Where `count` chapters most likely start, counted from the beginning of the first file.

    With enough files, chapters start with a file. Otherwise the longest pauses decide."""
    share, lock, total = [0] * len(files), threading.Lock(), sum(f["duration"] for f in files)

    def listen(i):
        def tell(x, text):
            with lock:
                share[i] = min(1, x) * files[i]["duration"]
                progress(sum(share) / total, text)
        return quiet(files[i]["path"], files[i]["duration"], 0.7, tell)
    with ThreadPoolExecutor(min(4, os.cpu_count() or 1)) as pool:
        jobs = [pool.submit(listen, i) for i in range(len(files))]
        try:
            pauses = [j.result() for j in jobs]
        except BaseException:
            pool.shutdown(cancel_futures=True)
            raise
    found, pos, tail = [], 0, 0                 # (length of the pause, place)
    for f, ps in zip(files, pauses):
        head = next((b for a, b in ps if a < 100), 0)
        if pos:
            found.append((tail + head + (0 if count <= len(files) else 1000), pos))
        if count > len(files):
            found += [(b - a, pos + b - 400) for a, b in ps if a >= 100 and b < f["duration"] - 5000]
        tail = next((b - a for a, b in ps if b > f["duration"] - 200 and a >= 100), 0)
        pos += f["duration"]
    out, apart = [0], total / count / 3
    for _, at in sorted(found, key=lambda x: (-x[0], x[1])):
        if len(out) == count:
            break
        if all(abs(at - x) >= apart for x in out) and total - at >= min(apart, 30000):
            out.append(at)
    return sorted(out)
