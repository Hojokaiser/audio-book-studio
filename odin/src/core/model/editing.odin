package model

// Changes to single files and chapters.

import "core:fmt"
import "core:strings"

// Lead a part to a chapter: an id, "new", or "" for none. Returns whether the file moved.
link :: proc(p: ^Project, file, part, chapter: string) -> (moved: bool) {
	i := file_at(p, file)
	if i < 0 do return
	k := part_at(&p.files[i], part)
	if k < 0 do return
	single, old, to := len(p.files[i].parts) == 1, p.files[i].parts[k].chapter, chapter
	if to == old do return
	if to == "new" do to = add_chapter(p, single ? file_name(p.files[i].path) : "New chapter")
	else if to != "" && single { // files of one chapter play in a row
		a, b := -1, -1
		for f, n in p.files do for x in f.parts do if x.chapter == to {
			if a < 0 do a = n
			b = n
		}
		if a >= 0 {
			book := p.files[a].book
			if i != a - 1 && i != b + 1 && !(a < i && i < b) {
				f := p.files[i]
				ordered_remove(&p.files, i)
				at := i < a ? a : b + 1 // next to the first, or after the last
				inject_at(&p.files, at, f)
				i = at
				moved = true
			}
			p.files[i].book = book
		}
	}
	p.files[i].parts[k].chapter = to
	tidy(p, old)
	settle(p)
	return
}

// Put a file before the one now at index `to`, into this book if one is given.
move_file :: proc(p: ^Project, id: string, to: int, book := "") {
	i := file_at(p, id)
	if i < 0 do return
	f := p.files[i]
	if book != "" do f.book = book
	ordered_remove(&p.files, i)
	inject_at(&p.files, clamp(to > i ? to - 1 : to, 0, len(p.files)), f)
	settle(p)
}

remove_file :: proc(p: ^Project, id: string) {
	i := file_at(p, id)
	if i < 0 do return
	ids := make([dynamic]string, context.temp_allocator)
	for a in p.files[i].parts do append(&ids, a.chapter)
	ordered_remove(&p.files, i)
	tidy(p, ..ids[:])
	settle(p)
}

// Move a chapter by moving its files. False if a file is shared with another chapter.
move_chapter :: proc(p: ^Project, id: string, to: int) -> bool {
	u := used(p)
	mine, rest := make([dynamic]File), make([dynamic]File)
	for f in p.files {
		has, only := false, true
		for a in f.parts do if a.chapter == id do has = true
		else do only = false
		if has && !only do return false
		append(has ? &mine : &rest, f)
	}
	if len(mine) == 0 do return false
	after := ""
	for c in p.chapters[clamp(to, 0, len(p.chapters)):] do if c.id in u && c.id != id {
		after = c.id
		break
	}
	at := len(rest)
	if after != "" {
		find: for f, i in rest do for a in f.parts do if a.chapter == after {
			at = i
			break find
		}
		if rest[at].parts[0].chapter != after do return false // that place is in the middle of a file
	}
	before, behind := at > 0 ? rest[at - 1].book : "", at < len(rest) ? rest[at].book : ""
	for &f in mine do if len(rest) > 0 && f.book != before && f.book != behind do f.book = at < len(rest) ? behind : before
	out := make([dynamic]File, 0, len(p.files))
	append(&out, ..rest[:at])
	append(&out, ..mine[:])
	append(&out, ..rest[at:])
	p.files = out
	settle(p)
	return true
}

// The audio stays and plays on in the chapter before it.
remove_chapter :: proc(p: ^Project, id: string) {
	for &f in p.files do #reverse for &a, k in f.parts do if a.chapter == id {
		if a.start == 0 do a.chapter = ""
		else do ordered_remove(&f.parts, k)
	}
	if i := chapter_at(p, id); i >= 0 do ordered_remove(&p.chapters, i)
	settle(p)
}

// Start a new chapter inside a file. Returns its id, or "" if there is a mark already.
split :: proc(p: ^Project, file: string, ms: int, name := "") -> string {
	i := file_at(p, file)
	if i < 0 || ms <= 0 || ms >= p.files[i].duration - 500 do return ""
	k := 0
	for a in p.files[i].parts {
		if abs(a.start - ms) < 500 do return ""
		if a.start < ms do k += 1
	}
	c := add_chapter(p, name != "" ? name : fmt.tprintf("Chapter %d", len(p.chapters) + 1))
	inject_at(&p.files[i].parts, k, Part{new_id(), ms, c})
	settle(p)
	return c
}

remove_part :: proc(p: ^Project, file, part: string) {
	i := file_at(p, file)
	if i < 0 do return
	k := part_at(&p.files[i], part)
	if k <= 0 do return
	c := p.files[i].parts[k].chapter
	ordered_remove(&p.files[i].parts, k)
	tidy(p, c)
	settle(p)
}

rename_chapter :: proc(p: ^Project, id, name: string) {
	if i := chapter_at(p, id); i >= 0 {
		p.chapters[i].name = strings.clone(name)
		p.chapters[i].auto = false
	}
}
