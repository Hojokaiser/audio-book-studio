# Audio Book Studio for Windows

`./package.sh windows` makes the Store package. The portable version is a PortableApps.com `.paf.exe`, made by `odin/package.sh windows`. It needs no Windows PC.

`identity.json` holds the three values from Partner Center (**Product identity** page of the reserved app name). While they
are empty the Store package is only a draft. The Store signs the package; Windows does not install it directly.

| file | |
|---|---|
| `fetch.py` | downloads Python, GTK, GStreamer and FFmpeg from MSYS2, with checksums |
| `collect.py` | picks what the app needs and checks that no DLL is missing |
| `launcher.c` | AudioBookStudio.exe |
| `msix.py`, `AppxManifest.xml`, `assets/` | the Store package |

**Why runFullTrust:** it is a desktop program that starts FFmpeg and writes the finished book where the user wants it.

**Notes for certification:** the user can choose their own `fdkaac.exe` or `exhale.exe` as encoder. The app does not contain,
download or need them, and shows a notice about licences and patents first.
