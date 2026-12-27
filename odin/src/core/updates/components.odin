// Components: programs from other makers. They are loaded straight from their own source, not from the website of this program.
//
// FFmpeg gives out source code only. Its download page (ffmpeg.org) leads to the ready programs that are used here.
// Everything stays in the folder for parts. In the portable version that is Data/parts, next to the program.
package updates

import "../parts"
import "../run"
import "core:archive"
import _ "core:archive/zip"
import "core:crypto/hash"
import "core:encoding/hex"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

FFMPEG :: "https://api.github.com/repos/BtbN/FFmpeg-Builds/releases/tags/latest"
FFMPEG_FROM :: "github.com/BtbN/FFmpeg-Builds"
@(private = "file")
KIND :: "-latest-win64-gpl-shared-" when ODIN_OS == .Windows else "-latest-linux64-gpl-"
@(private = "file")
END :: ".zip" when ODIN_OS == .Windows else ".tar.xz"
@(private = "file")
EXE :: ".exe" when ODIN_OS == .Windows else ""
@(private = "file")
DAYS :: 30 // the same FFmpeg is built again every day; only a much newer build is worth a download

Component :: struct {
	version, url, sum: string, // version: 9.1.20261226, the last number is the day it was built
	size:              int,
}

// Flatpak and the Microsoft Store bring FFmpeg themselves. Without it as a part, the one of the computer is used.
can_load_components :: proc() -> bool {
	w := way()
	return w != .Flatpak && w != .Store && "ffmpeg" in parts.built_in()
}

// "9.1" and the day "2026-12-26" of "9.1.20261226"
version_and_day :: proc(v: string) -> (version, day: string) {
	i := strings.last_index_byte(v, '.')
	if i < 0 || len(v) - i != 9 do return v, ""
	d := v[i + 1:]
	return v[:i], fmt.tprintf("%s-%s-%s", d[:4], d[4:6], d[6:])
}

@(private = "file")
worth_it :: proc(new, have: string) -> bool {
	a, x := version_and_day(new)
	b, y := version_and_day(have)
	if a != b || y == "" do return parts.newer(new, have)
	number :: proc(day: string) -> int {
		n: [3]int
		for &v, i in n do v, _ = strconv.parse_int(i == 0 ? day[:4] : i == 1 ? day[5:7] : day[8:], 10)
		return n[0] * 365 + n[1] * 30 + n[2]
	}
	return number(x) - number(y) >= DAYS
}

@(private = "file")
newest :: proc(dir: string, p: run.Progress, share: f64) -> (c: Component, err: run.Err) {
	f := parts.join(dir, "ffmpeg.json")
	from := config().ffmpeg
	if from == "" do from = FFMPEG
	if err = load(from, f, 8 << 20, p, 0, share, "Asking for the newest FFmpeg"); err != "" do return
	d, e := os.read_entire_file(f, context.allocator)
	list: struct {
		assets: []struct {
			name, digest, updated_at, browser_download_url: string,
			size: int,
		},
	}
	if e != nil || json.unmarshal(d, &list) != nil do return c, "The answer about FFmpeg could not be read."
	for a in list.assets {
		// ffmpeg-n9.1-latest-linux64-gpl-9.1.tar.xz
		if !strings.has_prefix(a.name, "ffmpeg-n") || !strings.has_suffix(a.name, END) || len(a.updated_at) < 10 do continue
		i := strings.index(a.name, KIND)
		if i < 0 do continue
		v := a.name[len("ffmpeg-n"):i]
		if a.name[i + len(KIND):] != strings.concatenate({v, END}, context.temp_allocator) do continue
		day, _ := strings.remove_all(a.updated_at[:10], "-", context.temp_allocator)
		full := strings.concatenate({v, ".", day})
		if !parts.plain_name(full) || !strings.has_prefix(a.browser_download_url, "https://") || !strings.has_prefix(a.digest, "sha256:") do continue
		if a.size <= 0 || a.size > MOST || c.version != "" && !parts.newer(full, c.version) do continue
		c = {full, a.browser_download_url, a.digest[len("sha256:"):], a.size}
	}
	return c, c.version == "" ? "No FFmpeg for this system was found at its source." : ""
}

// The FFmpeg that is worth an update. An empty version: there is none.
look_ffmpeg :: proc(p: run.Progress) -> (c: Component, err: run.Err) {
	dir: string
	if dir, err = work_folder(); err != "" do return
	defer os.remove_all(dir)
	if c, err = newest(dir, p, 1); err != "" do return
	if !worth_it(c.version, parts.in_use()["ffmpeg"].version) do c = {}
	return
}

// Load the newest FFmpeg, check it and put it in place. It is used from the next start.
update_ffmpeg :: proc(p: run.Progress) -> (err: run.Err) {
	dir: string
	if dir, err = work_folder(); err != "" do return
	defer os.remove_all(dir)
	c: Component
	if c, err = newest(dir, p, 0.02); err != "" do return
	file := parts.join(dir, strings.concatenate({"ffmpeg", END}))
	if err = load(c.url, file, c.size, p, 0.02, 0.68, "Loading FFmpeg"); err != "" do return
	if err = run.report(p, 0.71, "Checking"); err != "" do return
	d, e := os.read_entire_file(file, context.allocator)
	defer delete(d)
	if e != nil || len(d) != c.size || string(hex.encode(hash.hash_bytes(.SHA256, d, context.temp_allocator), context.temp_allocator)) != c.sum {
		return "FFmpeg arrived damaged, or was replaced at its source just now. Nothing was changed. Please try again."
	}
	if err = run.report(p, 0.74, "Unpacking"); err != "" do return
	raw, new := parts.join(dir, "raw"), parts.join(dir, "ffmpeg")
	if err = unpack(d, raw, new); err != "" do return
	if err = run.report(p, 0.9, "Trying the new FFmpeg"); err != "" do return
	out, _, code, bad := run.capture({parts.join(new, "bin", "ffmpeg" + EXE), "-hide_banner", "-encoders"})
	if bad != "" || code != 0 do return "The new FFmpeg does not work on this computer. Nothing was changed."
	for x in ([]string{" aac ", " libmp3lame ", " libopus ", " flac "}) do if !strings.contains(out, x) {
		return fmt.aprintf("The new FFmpeg cannot write%sfiles. Nothing was changed.", x)
	}
	text := fmt.aprintf(`{{"id": "ffmpeg", "name": "FFmpeg", "about": "Reads, converts and plays sound", "version": "%s", "system": "%s", "kind": "tools", "gives": {{}}, "uses": {{}}}}`, c.version, parts.SYSTEM)
	if os.write_entire_file(parts.join(new, "part.json"), text) != nil do return "The part could not be written."
	x, ok := parts.read(new)
	if !ok do return "The part could not be read."
	x.added = true
	list := []parts.Part{x}
	return place(list, dir, p)
}

// Only the programs and their libraries are kept, and the licence.
@(private = "file")
unpack :: proc(d: []u8, raw, new: string) -> run.Err {
	BAD :: "FFmpeg could not be unpacked. Is there enough space? Nothing was changed."
	a, bad := archive.open(d)
	if bad != nil do return BAD
	defer archive.close(&a)
	if os.make_directory_all(raw) != nil || os.make_directory_all(new) != nil do return BAD
	if archive.extract_all(&a, raw, {max_total_size = 2 << 30}) != nil do return BAD
	tops, _ := os.read_directory_by_path(raw, -1, context.allocator)
	if len(tops) != 1 do return BAD
	top := parts.join(raw, tops[0].name)
	_ = os.remove(parts.join(top, "bin", "ffplay" + EXE))
	if os.rename(parts.join(top, "bin"), parts.join(new, "bin")) != nil do return BAD
	_ = os.rename(parts.join(top, "LICENSE.txt"), parts.join(new, "LICENSE.txt"))
	_ = os.remove_all(raw)
	may_run(new)
	return ""
}
