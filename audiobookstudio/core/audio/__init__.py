"""Everything about sound. FFmpeg does the work."""
from .common import AudioError, Cancelled, EXT, FF, FORMATS, HOME, NAMES, RATES, last_line, run  # noqa: F401
from .encoding import PIECE, Pieces, encoder, fdk_file  # noqa: F401
from .exporting import export  # noqa: F401
from .frames import Counter, MP3_KBPS, MP3_RATE  # noqa: F401
from .joining import join  # noqa: F401
from .pauses import places, quiet, silences  # noqa: F401
from .planning import check, copyable, plan, signature, summary  # noqa: F401
from .reading import EXTS, cover, describe, find, inspect, keep_cover, probe  # noqa: F401
from .running import concat, decode, exact, pump, watch  # noqa: F401
