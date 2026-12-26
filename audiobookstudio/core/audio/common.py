"""Formats, errors and starting FFmpeg."""
import subprocess

from ...host import QUIET

FORMATS = {"m4b": "M4B audiobook (AAC)", "mp3": "MP3", "opus": "Opus", "mka": "Matroska audio (FLAC, lossless)"}

EXT = {"m4b": ".m4b", "mp3": ".mp3", "opus": ".opus", "mka": ".mka"}

HOME = {"aac": "m4b", "alac": "m4b", "mp3": "mp3", "opus": "opus", "flac": "mka"}

NAMES = {"aac": "AAC", "mp3": "MP3", "opus": "Opus", "flac": "FLAC", "alac": "Apple Lossless", "vorbis": "Vorbis",
         "wmav2": "WMA"}

RATES = [8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000]

FF = ["ffmpeg", "-hide_banner", "-nostdin", "-v", "error"]


class AudioError(Exception):
    pass


class Cancelled(Exception):
    pass


def run(cmd):
    try:
        return subprocess.run(cmd, stdin=subprocess.DEVNULL, capture_output=True, encoding="utf-8", errors="replace",
                              **QUIET)
    except FileNotFoundError:
        raise AudioError(f"{cmd[0]} is not installed.") from None


def last_line(text):
    lines = [x for x in text.strip().splitlines() if x.strip()]
    return lines[-1] if lines else "The encoder stopped without a message."
