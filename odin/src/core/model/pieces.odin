package model

// The files of one chapter, as pieces that fit together. A piece is a part of a file; pieces play in a row.

Piece :: struct {
	file, part: string,
	i, k:       int, // where it is now: file and part
}

pieces :: proc(p: ^Project, chapter: string, without := "", allocator := context.temp_allocator) -> []Piece {
	out := make([dynamic]Piece, allocator)
	for f, i in p.files do for a, k in f.parts do if a.chapter == chapter && a.id != without do append(&out, Piece{f.id, a.id, i, k})
	return out[:]
}

// Fit a part in as piece number `at` of a chapter, counted without the part itself.
// False if that place is inside a file, or if the part belongs to a split file that has to keep its order.
join :: proc(p: ^Project, file, part, chapter: string, at: int) -> bool {
	i := file_at(p, file)
	if i < 0 || chapter_at(p, chapter) < 0 do return false
	k := part_at(&p.files[i], part)
	if k < 0 do return false
	old := p.files[i].parts[k].chapter
	others := pieces(p, chapter, part)
	n := clamp(at, 0, len(others))
	if len(p.files[i].parts) > 1 {
		if old == chapter do return false
		link(p, file, part, chapter)
		return true
	}
	if len(others) > 0 {
		to: int
		if n < len(others) {
			q := others[n]
			if q.k != 0 do return false
			to = q.i
		} else {
			q := others[n - 1]
			if q.k != len(p.files[q.i].parts) - 1 do return false
			to = q.i + 1
		}
		f := p.files[i]
		f.book = p.files[others[0].i].book
		ordered_remove(&p.files, i)
		inject_at(&p.files, to > i ? to - 1 : to, f)
		i = file_at(p, file)
	}
	p.files[i].parts[0].chapter = chapter
	tidy(p, old)
	settle(p)
	return true
}

// Take a piece out into a chapter of its own. The others stay together. Returns the new chapter.
pull_out :: proc(p: ^Project, file, part: string) -> string {
	i := file_at(p, file)
	if i < 0 do return ""
	k := part_at(&p.files[i], part)
	if k < 0 do return ""
	if c := p.files[i].parts[k].chapter; c != "" && len(p.files[i].parts) == 1 {
		others := pieces(p, c, part)
		if len(others) > 0 && others[0].i < i { // behind the rest, unless it was the first
			last := others[len(others) - 1].i
			if last > i {
				f := p.files[i]
				ordered_remove(&p.files, i)
				inject_at(&p.files, last, f)
			}
		}
	}
	link(p, file, part, "new")
	i = file_at(p, file)
	return p.files[i].parts[part_at(&p.files[i], part)].chapter
}

// What plays right after a chapter in the same book: the piece that the plus sign adds.
next_piece :: proc(p: ^Project, chapter: string) -> (q: Piece, ok: bool) {
	mine := pieces(p, chapter)
	if len(mine) == 0 do return
	last := mine[len(mine) - 1]
	f := &p.files[last.i]
	if last.k + 1 < len(f.parts) do return {f.id, f.parts[last.k + 1].id, last.i, last.k + 1}, true
	if last.i + 1 >= len(p.files) || p.files[last.i + 1].book != f.book do return
	g := &p.files[last.i + 1]
	return {g.id, g.parts[0].id, last.i + 1, 0}, true
}
