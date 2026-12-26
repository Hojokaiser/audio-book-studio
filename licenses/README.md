# Licences

**Audio Book Studio** is free, open-source software: Copyright (C) 2026 Audio Book Studio contributors.
You can use, copy, change and pass it on without paying anything, under the GNU General Public License, version 3 or (at your
option) any later version (`GPL-3.txt`). If you pass on a changed version, it has to stay open source under the same licence.
It comes with no warranty.

## What is inside

| | Licence | In |
|---|---|---|
| [Odin](https://odin-lang.org) core library | zlib (`Odin.txt`) | all |
| [stb](https://github.com/nothings/stb) image and truetype | MIT or public domain (`stb.txt`) | all |
| [DejaVu fonts](https://dejavu-fonts.github.io) | Bitstream Vera licence (`DejaVu.txt`) | all |
| [SDL3](https://libsdl.org) | zlib (`SDL3.txt`) | all |
| [FFmpeg](https://ffmpeg.org) with x264 and x265 | GPL (`GPL-2.txt`, `GPL-3.txt`) | AppImage, Windows |
| [LAME](https://lame.sourceforge.io), for MP3 | LGPL (`LGPL-2.1.txt`) | AppImage, Windows |
| [curl](https://curl.se) | curl licence | AppImage |
| GNU C library | LGPL 2.1 or later | AppImage |

The Flatpak uses FFmpeg, SDL3 and curl from the Freedesktop runtime. The Windows files come from MSYS2; `PACKAGES.txt` in the
Windows version lists each with version, licence and home page, and MSYS2 offers their source code at
https://repo.msys2.org/mingw/sources/. The AppImage takes them from the Freedesktop runtime 26.08, whose source code is at
https://gitlab.com/freedesktop-sdk/freedesktop-sdk.

The Python edition also uses mutagen (GPL 2 or later), GTK, libadwaita, PyGObject and GStreamer (LGPL).

## Sound formats and patents

An open-source licence covers the software, not patents others may have on a sound format.

- **Opus and FLAC** are made to be free of royalties.
- **MP3**: the known patents have run out. It is written with LAME, as mono or stereo. MP3 Surround is not supported as an output.
- **AAC**: many patents on plain AAC-LC have run out, but HE-AAC and xHE-AAC can still be covered, depending on the country.
- Copying a file without re-encoding does not encode anything.

**fdkaac and exhale are not included.** They have licences of their own, which give no patent rights. Users bring them themselves.

This is information, not legal advice.
