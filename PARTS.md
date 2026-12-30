# Parts, and how to fix and release one

Every view and every step of the core is a file of its own. A bug in one is fixed in that file.

The project has two editions with the same parts. This page describes the Python one first; the Odin one is below.

## Odin edition (`odin/`)

People download one program. Inside are a small start program and these parts, each a library of its own with its own version:

| Part | What | Files in `odin/src` |
|---|---|---|
| `window` | Window: Main window, undo and shortcuts | `main`, `app`, `script`, `bridge`, `system_linux`, `system_windows` |
| `flow` | Flow: The files, dots and chapters | `flow`, `actions` |
| `file-list` | Files page: Books, formats now and after export, and chapters | `list_view` |
| `encoder-page` | Encoding: Format, encoder and quality, for all books or one | `encoder_page` |
| `find-books` | Search: Finding books and comparing chapters | `find_view` |
| `panel` | Side panel: Details of a file, chapter or book | `panels` |
| `output` | Overview: The book at a glance, and hints | `output` |
| `tags-page` | Tags page: Title, author, cover and other tags | `tags_view` |
| `flow-tips` | Chapter count: The question above the flow | `tips_view` |
| `chapter-setup` | Chapter setup: How many chapters, names and pauses | `setup_view`, `names_view`, `pauses_view` |
| `lookup-window` | Editions: The list of editions with their covers | `lookup_view` |
| `encoder-window` | Encoder setup: Choosing your own fdkaac or exhale | `encoder_view` |
| `export-window` | Export: Where the books go, and progress of every file | `export` |
| `website` | Website: The buttons and code that lead to the website | `site_view` |
| `player` | Player: Listening to files and chapters | `player` |
| `files` | Files: Adding files, opening and saving projects | `files`, `dialogs` |
| `messages` | Messages: Questions, short messages and background work | `modals` |
| `components` | Components and updates: This list and its updates | `components_view`, `core/parts/*`, `core/updates/*` |
| `look` | Look: Buttons, text, icons and fonts | `kit/*` |
| `project` | Project: Books, chapters and their order | `core/model/*` |
| `sound-reading` | Sound: reading: Reading files and finding pauses | `core/audio/reading`, `core/audio/pauses` |
| `sound-plan` | Sound: planning: What is copied and what is converted | `core/audio/planning` |
| `sound-export` | Sound: export: Joining, converting and chapter marks | `core/audio/exporting`, `core/audio/joining`, `core/audio/converting`, `core/audio/encoding`, `core/audio/frames`, `core/audio/space_linux`, `core/audio/space_windows` |
| `tag-files` | Tag writing: ID3, M4B and other tags | `core/tags/*` |
| `lookup` | Book lookup: Audible, LibriVox, MusicBrainz and Open Library | `core/lookup/*` |
| `encoders` | Own encoders: Running fdkaac and exhale, and settings | `core/encoders/*` |
| `programs` | Helper programs: Starting FFmpeg and others | `core/run/*` |
| `ffmpeg` | FFmpeg, in the AppImage and for Windows | |

### Sending out a fix

Once, before the first release:

1. Choose a web folder for the update files, and run `odin/release.sh setup https://address-of-that-folder`. This makes your signing key,
   `keys/update.pem`, which Git ignores. Keep a copy in a safe place and never share it: whoever has it can send programs to your users.
2. Run `odin/package.sh`. From then on the packages know the address. Versions made before cannot update themselves.

For every fix:

1. Change the source. You do not have to think about parts or versions.
2. Test: `odin/build.sh run`, `ABS_ODIN=$PWD/odin/bin/audio-book-studio tests/run.sh`, and `tests/clicks/run.sh odin/bin/audio-book-studio /tmp/clicks`,
   which clicks through the window by itself. Five of those scripts need the internet.
3. `odin/release.sh "What is new"` finds the parts that changed, gives them the next version, signs them and puts them into `dist/updates/`.
4. `odin/release.sh upload` puts the new files on GitHub, in the release named `parts`, and `index.json` last.

Users see "1 part can be updated" and press Update. A fix inside one part is usually 130 to 550 KB.
Keep `odin/released.json`: it remembers which version had which content.

### Components from other makers

FFmpeg does not go through your website. `core/updates/components` asks its source (`FFMPEG` in that file: the BtbN builds, listed on
ffmpeg.org), compares version and day, loads the file, checks its size and SHA-256 sum against the source's list, unpacks it, and tries it before it is used.
It offers a new version of FFmpeg at once, and a newer build of the same version only after 30 days. If the source moves, change `FFMPEG`,
or put `"ffmpeg": "https://…"` into `update.json`. The checksum comes from the same source, so it shows damage; it is not a signature.

Everything is kept in the data folder under `parts`. In the PortableApps.com version that is `Data\parts`, so nothing is written elsewhere
on the computer. Flatpak and Store versions get FFmpeg with their own updates. fdkaac and exhale have no ready programs at their source.

`tests/clicks/components.py <folder of an unpacked AppImage> <work folder>` plays good, damaged and cancelled updates without internet.
`tests/clicks/run.sh <AppRun> <work folder> components` loads the real one.
`tests/clicks/updates.py`, with the same two folders, does the same for the parts of the program itself.

### How it works

- `tools/split.py` gives every part its own files in full, and of all others only the form of what it uses. So if a fix changes only what
  a procedure does, one part changes. If it changes the form of something shared, all parts that use it change too and go out together.
- `start/start.odin` picks the newest parts that fit together, loads and connects them.
- `src/core/updates` takes only parts signed with your key, and tries them in a separate process before they are used.
- If the program crashes within 3 seconds of starting with updated parts, the next start goes back to the parts it came with.
  Users can also go back part by part under "Components and updates", or start with `--built-in`.
- The start program, SDL3 and curl are not parts. A change there needs a new full version.
- Flatpak and Microsoft Store versions do not update themselves this way. Those systems already load only changed files or blocks.

Rules for the source: `core` never uses the views or the kit. A variable that several parts share has to be a pointer (`app`, `kit.ui`,
`player`). A new file has to be named in `parts.json`; the build says so if it is not. Threads are started with `run.here()`.

`audio-book-studio --script file` plays a user: see `src/script.odin` for the commands.

## Python edition: where things are

`core/` is the engine. It works without a window.

| Part | Folder | Files |
|---|---|---|
| Project | `core/model` | `adding`, `editing`, `books`, `chapters`, `order`, `marks` |
| Sound | `core/audio` | `reading`, `pauses`, `planning`, `joining`, `encoding`, `frames`, `running`, `exporting` |
| Tags | `core/tags` | `reading`, `id3`, `mp4`, `matroska`, `writing` |
| Lookup | `core/lookup` | `audible`, `librivox`, `openlibrary`, `searching`, `names`, `web` |
| Own encoders | `core/encoders` | `programs`, `commands`, `settings` |

`ui/` is the window: `flow_view` (with the drawing in `flow`), `panels`, `output_panel`, `tags_view`, `chapter_setup`,
`lookup_view`, `names_view`, `pauses_view`, `files_view`, `export_view`, `encoder_setup`, `player`, `layout`, `shell`.
`window.py` puts them together.

| Problem | Look in |
|---|---|
| Export fails or a mark is off | `core/audio/exporting`, `joining`, `frames` |
| A tag is wrong in MP3 / M4B | `core/tags/id3` / `mp4` |
| Audible changed its answers | `core/lookup/audible` |
| Chapters are matched wrongly (Odin) | `core/lookup/matching` |
| A button or window | the view of that name in `ui/` |

## Rules

`tests/test_parts.py` checks these, so the parts stay apart:

1. `core` never uses `ui`.
2. Views do not import each other. They only call each other through the window (`self`).
3. No file grows past 450 lines, and no name is used that is not there.

## Fixing one part

1. Write a test that shows the bug, then fix the file.
2. Run `tests/run.sh`. All tests run, because another part may rely on what changed.
3. Run `./package.sh`, which makes a new version of all packages.

## What users download

| Package | Update |
|---|---|
| Flatpak from a repository | only the changed files, by itself |
| Microsoft Store | only the changed blocks, by itself |
| AppImage, portable Windows version | the whole file again |

So for Flatpak and the Store, a fix in export is already a small download.

The Python edition has no updates of single parts for the AppImage. The Odin edition does, for the AppImage and the PortableApps.com version.

## Website

The pages are in `docs/`; GitHub shows them at https://hojokaiser.github.io/audio-book-studio/ after every push. `packaging/site.py version <version>` sets the
download links after a release, `packaging/site.py coffee <address>` shows the coffee section. The app takes the
address of the website, the QR code and the coffee link only from the sealed `credit/credit.txt` (`core/credit`). To change them, edit that file, run
`packaging/qr.py` if the page changed, and seal it again with the maker's key. Such a change needs a new version of the app.

## Staying small, and closing properly

- A thread starts with `defer run.leave()`: every part then gives back the memory it used for that thread.
- Other programs are started and awaited through `core/run` only, so that closing the app ends them too.
- A project has memory of its own (`read_project`, `use_project`), and its texts are kept once each (`model.keep`).
- What a frame may still be drawing is freed with `later()`.
- `tests/closing.py` adds books again and again, and closes the app in the middle of an export.
