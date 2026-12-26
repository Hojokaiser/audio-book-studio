package model

// Chapters for a whole book at once.

import "core:slice"
import "core:strings"

in_scope :: proc(f: File, book: string) -> bool {return book == "" || f.book == book}

files_of :: proc(p: ^Project, book := "", allocator := context.temp_allocator) -> []File {
	out := make([dynamic]File, allocator)
	for f in p.files do if in_scope(f, book) do append(&out, f)
	return out[:]
}

length_of :: proc(p: ^Project, book := "") -> (ms: int) {
	for f in p.files do if in_scope(f, book) do ms += f.duration
	return
}

// The chapters these files lead to, in playing order.
chapters_of :: proc(p: ^Project, book := "", allocator := context.temp_allocator) -> []string {
	out := make([dynamic]string, allocator)
	for f in p.files do if in_scope(f, book) do for a in f.parts {
		if a.chapter != "" && !slice.contains(out[:], a.chapter) do append(&out, a.chapter)
	}
	return out[:]
}

// Replace the chapters of a book by these, with times from the start of its first file. A mark close to the
// start of a file moves there. Returns how many chapters there are now.
place :: proc(p: ^Project, marks: []Mark, book := "", snap := 20000) -> int {
	old := slice.clone(chapters_of(p, book), context.temp_allocator)
	total := length_of(p, book)
	ms := make([dynamic]Mark, context.temp_allocator)
	for m in marks do if m.start < total - 1000 do append(&ms, m)
	slice.stable_sort_by(ms[:], proc(a, b: Mark) -> bool {return a.start < b.start})
	Spot :: struct {
		at: int,
		id: string,
	}
	spots := make([dynamic]Spot, context.temp_allocator)
	made := make([dynamic]Chapter, context.temp_allocator)
	taken :: proc(spots: []Spot, t, near: int) -> bool {
		for s in spots do if abs(s.at - t) < near do return true
		return false
	}
	for m, i in ms {
		t := m.start
		near, pos := 0, 0
		for f in p.files do if in_scope(f, book) {
			if abs(pos - t) < abs(near - t) do near = pos
			pos += f.duration
		}
		n := (i + 1 < len(ms) ? ms[i + 1].start : total) - t
		if i == 0 do t = 0
		else if abs(near - t) <= min(snap, max(n / 3, 1000)) && !taken(spots[:], near, 1) do t = near
		if taken(spots[:], t, 500) do continue
		c := Chapter{new_id(), strings.clone(m.name), false}
		append(&made, c)
		append(&spots, Spot{t, c.id})
	}
	slice.stable_sort_by(spots[:], proc(a, b: Spot) -> bool {return a.at < b.at})
	now, pos, k := "", 0, 0
	for &f in p.files do if in_scope(f, book) {
		f.parts = make([dynamic]Part)
		for k < len(spots) && spots[k].at < pos + f.duration {
			if spots[k].at > pos && len(f.parts) == 0 do append(&f.parts, Part{new_id(), 0, now})
			now = spots[k].id
			append(&f.parts, Part{new_id(), spots[k].at - pos, now})
			k += 1
		}
		if len(f.parts) == 0 do append(&f.parts, Part{new_id(), 0, now})
		pos += f.duration
	}
	u := used(p)
	#reverse for c, i in p.chapters do if slice.contains(old, c.id) && c.id not_in u do ordered_remove(&p.chapters, i)
	append(&p.chapters, ..made[:])
	settle(p)
	return len(made)
}

// One chapter for each file, named after its title or file name.
per_file :: proc(p: ^Project, book := "") -> int {
	files := files_of(p, book)
	titles := make([]string, len(files), context.temp_allocator)
	for f, i in files do titles[i] = f.tags["title"]
	named := len(files) > 1 && distinct_names(titles)
	marks := make([]Mark, len(files), context.temp_allocator)
	pos := 0
	for f, i in files {
		marks[i] = {pos, named ? titles[i] : file_name(f.path)}
		pos += f.duration
	}
	return place(p, marks, book, 0)
}

// Names in playing order. Chapters without one keep theirs.
rename_all :: proc(p: ^Project, names: []string, book := "") {
	for id, i in chapters_of(p, book) do if i < len(names) do rename_chapter(p, id, names[i])
}

// More chapters behind those of a book, for the user to connect.
spare_chapters :: proc(p: ^Project, names: []string, book := "") {
	mine := chapters_of(p, book)
	at := len(p.chapters)
	if len(mine) > 0 do at = chapter_at(p, mine[len(mine) - 1]) + 1
	for n, i in names do inject_at(&p.chapters, at + i, Chapter{new_id(), strings.clone(n), false})
	settle(p)
}
