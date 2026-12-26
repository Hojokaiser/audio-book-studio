"""What differs between Linux, Flatpak, AppImage and Windows."""
import os
import subprocess

WINDOWS = os.name == "nt"
ID = "io.github.hojokaiser.AudioBookStudio"
DATA = os.path.join((WINDOWS and os.environ.get("APPDATA")) or os.environ.get("XDG_DATA_HOME") or
                    os.path.expanduser("~/.local/share"), "audio-book-studio")
# keeps FFmpeg from flashing a console window on Windows
QUIET = {"creationflags": subprocess.CREATE_NO_WINDOW} if WINDOWS else {}
