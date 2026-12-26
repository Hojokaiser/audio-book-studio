"""Tags: read from FFmpeg's names, written as ID3, MP4 atoms or Vorbis comments."""
from .common import VORBIS, extra, mime, pairs, picture  # noqa: F401
from .id3 import write_id3  # noqa: F401
from .matroska import attach, ffmeta  # noqa: F401
from .mp4 import write_mp4  # noqa: F401
from .reading import READ, read  # noqa: F401
from .writing import write  # noqa: F401
