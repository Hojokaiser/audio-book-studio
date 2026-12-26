package model

// The chapter marks of the finished file, and hints.

import "core:fmt"
import "core:strings"

Marker :: struct {
	id, name, book: string,
	start, end:     int,
}

// lengths: exact file lengths by id, once they are known.
markers :: proc(p: ^Project, lengths: map[string]int = nil, allocator := context.temp_allocator) -> []Marker {
	out := make([dynamic]Marker, allocator)
	names := make(map[string]string, allocator = context.temp_allocator)
	for c in p.chapters do names[c.id] = c.name
	any := false
	for f in p.files do for a in f.parts do if a.chapter != "" do any = true
	pos := 0
	for f in p.files {
		n := f.id in lengths ? lengths[f.id] : f.duration
		if any do for a in f.parts {
			fresh := len(out) == 0 || out[len(out) - 1].book != f.book // a book always starts with a mark
			if a.start < n && (fresh || a.chapter != "" && out[len(out) - 1].id != a.chapter) {
				append(&out, Marker{a.chapter, a.chapter in names ? names[a.chapter] : "Beginning", f.book, pos + a.start, 0})
			}
		}
		pos += n
	}
	for &m, i in out do m.end = i + 1 < len(out) ? out[i + 1].start : pos
	return out[:]
}

// markers with the final names. Most players show one flat list, so the book goes into the name.
labelled :: proc(p: ^Project, lengths: map[string]int = nil, allocator := context.temp_allocator) -> []Marker {
	out := markers(p, lengths, allocator)
	last := "-"
	for &m in out {
		first := m.book != last
		last = m.book
		i := book_at(p, m.book)
		if i < 0 || p.out.names == "plain" || p.out.names == "first" && !first do continue
		b := p.books[i].name
		m.name = m.name == "" || m.name == b ? b : fmt.aprintf("%s: %s", b, m.name, allocator = allocator)
	}
	return out
}

// Things worth a look before exporting. None of them stop the export.
notes :: proc(p: ^Project, allocator := context.temp_allocator) -> []string {
	context.allocator = allocator
	out := make([dynamic]string)
	u := used(p)
	loose, spare := 0, 0
	for f in p.files do for a in f.parts do if a.chapter == "" do loose += 1
	if loose > 0 do append(&out, fmt.aprintf("%d not connected. The audio is kept and plays on in the chapter before it.", loose))
	for c in p.chapters do if c.id not_in u do spare += 1
	if spare > 0 do append(&out, fmt.aprintf("%d unused chapter%s will be left out.", spare, spare > 1 ? "s" : ""))
	times := make(map[string]int)
	for m in markers(p) do if m.id != "" do times[m.id] += 1
	for c in p.chapters {
		if times[c.id] > 1 do append(&out, fmt.aprintf("“%s” is not in one piece, so it gets %d marks.", c.name, times[c.id]))
		if strings.trim_space(c.name) == "" do append(&out, "A chapter has no name.")
	}
	if p.tags["title"] == "" && !apart(p) do append(&out, "The book has no title. Add one under Tags.")
	return out[:]
}
