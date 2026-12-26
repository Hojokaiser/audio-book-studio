package model

// Keeps files, books and chapters in one order.

import "core:slice"

// The chapters that have a part leading to them, with their place in the playing order.
used :: proc(p: ^Project) -> map[string]int {
	out := make(map[string]int, allocator = context.temp_allocator)
	for f in p.files do for a in f.parts {
		if a.chapter != "" && a.chapter not_in out do out[a.chapter] = len(out)
	}
	return out
}

// Files of a book stay together, and chapters follow the playing order. Unused chapters stay behind
// their neighbour.
settle :: proc(p: ^Project) {
	if len(p.books) > 0 {
		order := make([dynamic]string, context.temp_allocator)
		last := p.books[0].id
		for &f in p.files {
			if book_at(p, f.book) < 0 do f.book = last
			last = f.book
			if !slice.contains(order[:], last) do append(&order, last)
		}
		sort_files(p, order[:])
		books := make([dynamic]Book, 0, len(order))
		for id in order do append(&books, p.books[book_at(p, id)])
		p.books = books
	}
	rank := used(p)
	Key :: struct {
		at:    int,
		spare: bool,
		c:     Chapter,
	}
	keys := make([]Key, len(p.chapters), context.temp_allocator)
	last := -1
	for c, i in p.chapters {
		at, ok := rank[c.id]
		if ok do last = at
		keys[i] = {last, !ok, c}
	}
	slice.stable_sort_by(keys, proc(a, b: Key) -> bool {
		return a.at != b.at ? a.at < b.at : !a.spare && b.spare
	})
	for k, i in keys do p.chapters[i] = k.c
}

@(private)
sort_files :: proc(p: ^Project, order: []string) {
	out := make([dynamic]File, 0, len(p.files))
	for id in order do for f in p.files do if f.book == id do append(&out, f)
	p.files = out
}

// Drop these chapters if nothing leads to them and nobody named them.
tidy :: proc(p: ^Project, ids: ..string) {
	u := used(p)
	#reverse for c, i in p.chapters {
		if slice.contains(ids, c.id) && c.id not_in u && c.auto do ordered_remove(&p.chapters, i)
	}
}
