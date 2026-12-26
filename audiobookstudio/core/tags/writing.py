"""Picks the right format. Opus is short enough to live here."""
import base64

from mutagen.flac import Picture
from mutagen.id3 import PictureType
from mutagen.oggopus import OggOpus

from .common import mime, pairs, picture
from .id3 import write_id3
from .mp4 import write_mp4


def write(p, path, fmt, marks):
    if fmt == "mp3":
        write_id3(p, path, marks)
    elif fmt == "m4b":
        write_mp4(p, path)
    elif fmt == "opus":
        a = OggOpus(path)
        for k, v in pairs(p):
            if all(32 <= ord(c) < 126 and c != "=" for c in k):
                a[k] = a.get(k, []) + [v] if k in a else [v]
        if p["cover"]:
            pic = Picture()
            pic.type, pic.mime, pic.data = PictureType.COVER_FRONT, mime(p["cover"]), picture(p)
            a["METADATA_BLOCK_PICTURE"] = [base64.b64encode(pic.write()).decode()]
        a.save()
