package audio

// Writes the finished book: sound, chapters, tags and cover.

import "../model"
import "../run"
import "../tags"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

// Bytes needed on the disk while the book is written.
needed :: proc(p: ^model.Project, pl: Plan) -> f64 {
	size, longest: f64
	for f in p.files {
		if pl.copied > 0 || pl.format == "mka" {
			fi, _ := os.stat(f.path, context.temp_allocator)
			size += f64(fi.size)
		} else do size += f64(f.duration) / 1000 * f64(pl.kbps) * 125
		longest = max(longest, f64(f.duration) / 1000 * f64(pl.rate * pl.channels * 2))
	}
	if pl.encoder == "exhale" do size += min(f64(piece_bytes), longest) / 2.1
	return size * (pl.converted > 0 && (pl.format == "mka" || pl.format == "opus") ? 3.2 : 2.1) // these may need a copy of each file
}

enough :: proc(folder: string, bytes: f64) -> Err {
	if free, ok := free_space(folder); ok && f64(free) < bytes do return fmt.aprintf("Not enough free space. About %.1f GB is needed while the book is written.", bytes / 1e9)
	return ""
}

// Our own working folders from more than a day ago: the program or the computer was switched off in the middle.
@(private = "file")
clear_old :: proc(folder: string) {
	list, _ := os.read_directory_by_path(folder, -1, context.allocator)
	for f in list do if f.type == .Directory && len(f.name) == 21 && strings.has_prefix(f.name, ".audiobook-") {
		if strings.trim(f.name[11:], "0123456789abcdef") != "" || time.since(f.modification_time) < 24 * time.Hour do continue
		_ = os.remove_all(f.fullpath)
	}
}

export :: proc(p: ^model.Project, dest: string, pr: run.Progress) -> (count: int, err: Err) {
	if bad := check(p, dest, context.allocator); len(bad) > 0 do return 0, strings.join(bad, "\n")
	pl := plan(p, context.allocator)
	ext := strings.clone(ext_of(pl.format))
	full := dest // may not exist yet, so the system cannot resolve it
	if !os.is_absolute_path(dest) {
		here, _ := os.get_working_directory(context.allocator)
		full = inside(here, dest)
	}
	folder := model.dir_name(full)
	if folder == "" do folder = "/"
	if !strings.has_suffix(strings.to_lower(dest, context.temp_allocator), ext) do return 0, fmt.aprintf("The file name has to end in %s", ext)

	if err = enough(folder, needed(p, pl)); err != "" do return
	clear_old(folder)
	tmp := inside(folder, strings.concatenate({".audiobook-", model.new_id()}))
	if os.make_directory(tmp) != nil do return 0, "This folder cannot be written to. Choose another one."
	defer os.remove_all(tmp)

	sound, lengths := "", map[string]int{}
	sound, lengths, err = join(p, pl, tmp, pr)
	if err != "" do return
	if err = run.report(pr, 0.94, "Writing chapters and tags"); err != "" do return
	marks := model.labelled(p, lengths, context.allocator)
	meta, bare, out := inside(tmp, "meta.txt"), inside(tmp, strings.concatenate({"bare", ext})), inside(tmp, strings.concatenate({"out", ext}))
	list: []tags.Pair
	if pl.format == "mka" do list = tags.pairs(p)
	if pl.format == "opus" do list = tags.opus_pairs(p)
	if os.write_entire_file(meta, tags.ffmeta(list, pl.format == "mp3" ? nil : marks)) != nil do return 0, "Could not write a temporary file."
	c := ff("-i", local(sound), "-f", "ffmetadata", "-i", meta, "-map", "0:a:0", "-map_metadata", "1", "-map_chapters", "1", "-c", "copy")
	switch pl.format {
	case "m4b": append(&c, "-movie_timescale", "1000", "-brand", "M4B ", "-f", "ipod") // from FFmpeg 9.1 on, chapters over 76 seconds break without it
	case "mp3": append(&c, "-id3v2_version", "0")
	case "mka":
		if pic := tags.picture(p); len(pic) > 0 {
			append(&c, "-attach", p.cover, "-metadata:s:t", strings.concatenate({"mimetype=", tags.mime(pic)}),
				"-metadata:s:t", strings.concatenate({"filename=cover.", tags.picture_kind(pic)}))
		}
	}
	append(&c, bare)
	if err = run.watch(c[:], tmp, pr, 0.95, "Writing chapters and tags"); err != "" do return
	switch pl.format {
	case "m4b": err = tags.write_mp4(p, bare, out)
	case "mp3": err = tags.write_mp3(p, bare, out, marks)
	case: out = bare
	}
	if err != "" do return
	d: json.Object
	d, err = inspect(out)
	if err != "" do return
	made, _ := d["chapters"].(json.Array)
	if len(made) != len(marks) do return 0, fmt.aprintf("The book should have %d chapters but has %d.", len(marks), len(made))
	if err = run.report(pr, 0.99, "Finishing"); err != "" do return
	if os.rename(out, full) != nil do return 0, "The finished book could not be put in its place."
	return len(marks), ""
}
