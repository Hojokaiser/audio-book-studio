<p align="center"><img src="docs/page/icon.svg" width="112" height="112" alt=""></p>

<h1 align="center">Audio Book Studio</h1>

<p align="center">Joins audio files into one audiobook with chapters, tags and a cover.<br>
The sound is copied untouched wherever that is possible.</p>

<p align="center"><b><a href="https://hojokaiser.github.io/audio-book-studio/#download">Download for Windows and Linux</a></b> &nbsp;·&nbsp; <a href="https://hojokaiser.github.io/audio-book-studio/">Website</a> &nbsp;·&nbsp;
<a href="https://github.com/Hojokaiser/audio-book-studio/issues">Report a problem</a></p>

![Flow: files on the left, connected to chapters on the right. One chapter is made of three pieces that lock together.](docs/page/flow.webp)

| It only converts what it has to |
|---|
| ![The file list: every file shows what it is now and what it becomes](docs/page/files.webp) |

## How it works

Start it from the package you downloaded. There are two editions with the same project files: the newer one in `odin/`
(Odin, own immediate-mode interface) and the first one (Python and GTK), which starts with `./audio-book-studio`.

1. **Add books**: choose a folder. Folders inside it become books of their own; chapters already inside a file are kept.
2. **Files** groups the files by book and shows for each what it is now and what it becomes. "No re-encoding" means the sound is copied
   untouched; otherwise it says why not. Books with files to convert are open, the others closed. The **gear** on a book opens its encoding
   right below: format, encoder and quality. The gear on "All books" is for all of them. **Leads to** shows and changes the chapter of a file.
   You can export right from here.
3. **Search tags** finds title, author, reader, cover and chapters on the internet, see below.
4. **Flow** is where files are joined and divided. Drag a file or a book by its title to move it. Drag a file's dot to a chapter; several files
   can share one. They become puzzle pieces that snap together: drag a piece up or down, onto another chapter, or out for a chapter of its own.
   The plus joins the next file. Double-click a chapter or book to rename it.
5. **Tags** holds title, author, narrator, cover and any other tag, for each book.
6. **Export** shows the progress of every file. Your originals are never changed.

The bin at the end of a row takes all books, one book, a file or a chapter out of the app, never off the disk. **Undo** brings it back.
**Clear** takes away the chapters or the division into books and keeps the files.

## One file per book, or one for all

With several books, choose **File per book** or **One file for all** at the top of Files or Flow. A file per book can have its own format, and usually
converts the least. One file for all needs the same kind of sound everywhere; if that means converting more files, the app says so first. It remembers the choice.

In one file, most players show one flat chapter list, so chapters are written as "Book 1: Chapter 1". Under **Chapters shown as** you can show the
book only on its first chapter, or not at all. MP3 files also store real levels, for players that can show them.

## Without re-encoding

Files with the same codec, sample rate and channels are copied untouched: MP3 to .mp3, AAC to .m4b, Opus to .opus,
FLAC to .mka. If only some files differ, only those are converted. HE-AAC and Apple Lossless are copied when the book is a single file.

## Searching for a book

**Search tags** looks up all books; **Search online** on the Tags page looks up one. No login and no AI is involved. Only the title and author
are sent, never your files.

| Search in | What it has |
|---|---|
| Automatic | Audible and LibriVox together, then MusicBrainz if nothing fits |
| Audible | Most books, with chapters. Choose the country |
| LibriVox | Free recordings of old books |
| MusicBrainz | Open database, mostly CDs |
| Open Library | Printed books: chapter names, but no reader and no lengths |

- **Take over** has four boxes: main tags, more tags, cover, chapters. If the edition does not fit your files, chapters start unticked.
- The table compares your files with the chapters found, by length. Red ones do not fit. Drag a found chapter to another row, or leave it out
  with its cross. **Match again** takes that back. The percentage says how well it all fits.
- **Divide my files like this** is for the same recording in other files, such as one long file: chapters start where the edition has them.
- Found chapters without a file wait in **Flow**. If nothing was found, Flow asks how many chapters the book has and listens for pauses. That is
  a guess, so check the starts.

**Set up chapters** above the files offers the same for one book at any time, and one chapter per file.

Audible's catalogue is not an official service for other apps, so it can change or stop working. Covers and descriptions belong to their publishers.

## Your own encoders

M4B books are encoded as AAC-LC by the built-in FFmpeg, which plays practically everywhere. If you have **fdkaac** or **exhale**, you
can use them instead, at your own risk: open the gear, choose M4B, turn on **More kinds of AAC** and agree to the notice, then
choose the encoder. Turning it off goes back to AAC-LC. The programs are not part of this app. You choose the program file yourself, after a notice about its
licence and about AAC patents. The program has to be the .exe, not a DLL.

On Linux, the Flatpak included, choose the Linux version of the program: an EXE only runs on Windows. The Flatpak runs it with its own
libraries, so it has to be a build that brings its own (a static build). Put it in your home folder.

- fdkaac: AAC-LC, HE-AAC and HE-AAC v2. Some builds only have AAC-LC.
- exhale: xHE-AAC. Not every player can play it. exhale reads at most 4 GB of sound at once, so long files are encoded in
  pieces that start at a chapter where possible.

## Portable on Windows

`AudioBookStudioPortable_…_English.paf.exe` is for the [PortableApps.com](https://portableapps.com/) menu: in its menu choose **Apps** >
**Install a New App (paf.exe)**, or start the file and choose a folder. The folder `AudioBookStudioPortable` holds the same, ready to copy into `PortableApps` on a stick.
Settings stay in its `Data` folder, and an update keeps them.

## Updates

The program is made of 28 parts, and each can be updated alone. When it starts, it looks for newer parts and a newer FFmpeg, and shows a short message
if there is something. You decide when to load it. A fixed part is usually 130 to 300 KB. The **i** button at the top right opens **Components and updates**:

- **Parts of the program** come from this project on GitHub. Only parts signed by the maker are taken, and they are tried before they are used.
- **FFmpeg** comes straight from its source, the BtbN builds that ffmpeg.org links to. It is checked and tried as well.
- **Go back** returns to the version that came with the program.
- **Look at every start** can be switched off. Looking only loads lists of versions, and sends nothing about you or your books.

Everything is kept in the app's own data folder. The Flatpak and Microsoft Store versions have no update buttons, because those systems update programs themselves. The
Flatpak file from the website is not in a repository yet, so for a newer one please look there.

## Licence

Free and open source: GNU General Public License, version 3, see [LICENSE](LICENSE). No warranty. Copyright 2026 Hojokaiser.
The credit to the maker stays in the app and in changed versions: see [NOTICE](NOTICE).
What else is inside, and notes about sound formats and patents: [licenses/README.md](licenses/README.md).

## The sealed credit

`credit/credit.txt` holds the "Made with" words, the app's page with its QR code, and the coffee link. Its first line is a seal (RSA-4096 with
SHA-512) that only the maker's private key can make; `credit/credit.key` is the public half. Both are built into the program, which checks them
when it starts: a copy whose file was changed or is missing only says so. The file comes with the source, so compiling needs no key: leave it
as it is. `credit/seal.py check` tells whether a copy is the maker's own.

## For developers

| | Odin edition | Python edition |
|---|---|---|
| Build | `./build.sh` | not needed |
| Start | `odin/build.sh run` | `./audio-book-studio` |
| Packages | `odin/package.sh` | `./package.sh` |
| Update of single parts | `odin/release.sh` | |
| Tests | `ABS_ODIN=$PWD/odin/bin/audio-book-studio tests/run.sh` | `tests/run.sh` |
| Clicking through the window | `tests/clicks/run.sh odin/bin/audio-book-studio /tmp/clicks` | |
| The same in the Windows version, with Wine | `tests/clicks/windows.sh dist/AudioBookStudioPortable_….paf.exe /tmp/windows` | |
| Needs | Odin and the Freedesktop SDK 26.08 | Python 3, GTK 4, libadwaita, mutagen, GStreamer, FFmpeg |

Both make the Flatpak, the AppImage and the Microsoft Store package. The portable Windows version is a PortableApps.com `.paf.exe`, made by the Odin edition.
How the code is divided, and how to fix and release one part: [PARTS.md](PARTS.md).

## Icon and app menu (AppImage)
At its first start the AppImage offers to add itself to the app menu, which also gives it its icon in the dock. You can change this later under **i** > **Show in the app menu**. If you move the file or use a newer one, start it once and the entry follows. The other packages bring their own entry.
