package model

// New files: their order, their books and their first chapters.

import "core:fmt"
import "core:slice"
import "core:strings"

// By disc and track number if every file has one, else by file name.
in_order :: proc(files: []File) {
	all_numbered := true
	seen := make(map[[2]int]bool, allocator = context.temp_allocator)
	for f in files {
		t, ok := number(f.tags["track"])
		d, _ := number(f.tags["disc"])
		if !ok || seen[{d, t}] do all_numbered = false
		seen[{d, t}] = true
	}
	if all_numbered do slice.stable_sort_by(files, proc(a, b: File) -> bool {
		ta, _ := number(a.tags["track"])
		tb, _ := number(b.tags["track"])
		da, _ := number(a.tags["disc"])
		db, _ := number(b.tags["disc"])
		return da != db ? da < db : ta < tb
	})
	else do slice.stable_sort_by(files, proc(a, b: File) -> bool {return natural_less(a.path, b.path)})
}

// "The Book, CD 2" to "The Book".
without_disc :: proc(s: string) -> string {
	t := strings.trim_right(s, ")]")
	if len(s) - len(t) > 1 do return s
	i := len(t)
	for i > 0 && t[i - 1] >= '0' && t[i - 1] <= '9' do i -= 1
	if i == len(t) do return s
	low := strings.to_lower(strings.trim_right_space(t[:i]), context.temp_allocator)
	for w in ([]string{"cd", "disc", "disk", "part", "side"}) {
		if !strings.has_suffix(low, w) do continue
		n := len(low) - len(w)
		if n > 0 && (low[n - 1] >= 'a' && low[n - 1] <= 'z' || low[n - 1] >= '0' && low[n - 1] <= '9' || low[n - 1] >= 0x80) do continue
		out := s[:n]
		if out != "" && (out[len(out) - 1] == '(' || out[len(out) - 1] == '[') do out = out[:len(out) - 1]
		return strings.trim_right(out, " \t,:_-")
	}
	return s
}

// Name of the folder a file is in, looking past "CD 1" and the like.
folder :: proc(path: string) -> string {
	d := dir_name(path)
	if without_disc(base_name(d)) == "" do d = dir_name(d)
	return without_disc(base_name(d))
}

Group :: struct {
	name:  string,
	files: [dynamic]File,
}

// Split a batch into books. One group means it is a single book.
groups :: proc(files: []File) -> []Group {
	all_albums, whole := true, true
	kinds := make(map[string]bool, allocator = context.temp_allocator)
	for f in files {
		a := without_disc(f.tags["album"])
		if a == "" do all_albums = false
		kinds[a] = true
		if len(f.marks) < 2 do whole = false // finished books have chapters inside
	}
	out := make([dynamic]Group)
	first: string
	for f, i in files {
		name: string
		if all_albums do name = without_disc(f.tags["album"])
		else if whole do name = f.tags["title"] != "" ? f.tags["title"] : file_name(f.path)
		else do name = folder(f.path)
		if i == 0 do first = name
		k := -1
		for g, j in out do if g.name == name do k = j
		if k < 0 {
			append(&out, Group{name = name})
			k = len(out) - 1
		}
		append(&out[k].files, f)
	}
	if len(out) == len(files) && !whole { // single tracks, not books
		one := make([]Group, 1)
		one[0].name = first
		append(&one[0].files, ..files)
		return one
	}
	numbered := true
	seen := make(map[int]bool, allocator = context.temp_allocator)
	for g in out {
		n, ok := number(g.files[0].tags["part"])
		if !ok || seen[n] do numbered = false
		seen[n] = true
	}
	if numbered do slice.stable_sort_by(out[:], proc(a, b: Group) -> bool {
		x, _ := number(a.files[0].tags["part"])
		y, _ := number(b.files[0].tags["part"])
		return x < y
	})
	else do slice.stable_sort_by(out[:], proc(a, b: Group) -> bool {
		first :: proc(g: Group) -> string {
			s := g.files[0].path
			for f in g.files do if natural_less(f.path, s) do s = f.path
			return s
		}
		return natural_less(first(a), first(b))
	})
	return out[:]
}

// Add probed files at the end. Several books at once, or as_book, become books of their own.
add_files :: proc(p: ^Project, files: []File, as_book := false) {
	if len(files) == 0 do return
	gs := groups(files)
	if len(gs) == 1 && !as_book {
		add_batch(p, files, len(p.books) > 0 ? p.books[len(p.books) - 1].id : "")
		settle(p)
		return
	}
	title := p.tags["title"]
	if len(p.files) > 0 && len(p.books) == 0 { // what is here already becomes the first book
		b := Book{id = new_id(), name = strings.clone(title != "" ? title : "Book 1"), tags = copy_tags(p.tags), cover = p.cover}
		append(&b.more, ..p.more[:])
		append(&p.books, b)
		for &f in p.files do f.book = b.id
	}
	for g in gs {
		name := g.name
		if len(gs) == 1 && g.files[0].tags["album"] == "" && len(g.files) == 1 do name = file_name(g.files[0].path)
		if name == "" do name = fmt.tprintf("Book %d", len(p.books) + 1)
		b := Book{id = new_id(), name = strings.clone(name)}
		append(&p.books, b)
		add_batch(p, g.files[:], b.id)
	}
	if len(p.books) > 1 { // the title of one book is not that of all
		t := p.tags["title"]
		of_one := t == ""
		for b in p.books do if b.name == t do of_one = true
		for f in p.files do if f.tags["album"] == t do of_one = true
		if of_one {
			p.tags["title"] = p.tags["series"]
			delete_key(&p.tags, "part")
		}
	}
	settle(p)
}

// One chapter for each file, or for each chapter inside it.
@(private)
add_batch :: proc(p: ^Project, batch: []File, book: string) {
	files := slice.clone(batch)
	in_order(files)
	titles := make([]string, len(files), context.temp_allocator)
	for f, i in files do titles[i] = f.tags["title"]
	named := len(files) > 1 && distinct_names(titles)
	for &f, i in files {
		f.book, f.parts = book, {}
		if len(f.marks) < 2 {
			c := add_chapter(p, named ? titles[i] : file_name(f.path))
			append(&f.parts, Part{new_id(), 0, c})
		} else do for m, k in f.marks {
			c := add_chapter(p, m.name)
			append(&f.parts, Part{new_id(), k == 0 ? 0 : m.start, c})
		}
		f.marks = {}
		append(&p.files, f)
		for x in FIELDS {
			v := f.tags[x.key == "title" ? "album" : x.key]
			if v == "" && x.key == "title" && len(files) == 1 do v = titles[i]
			if v != "" && p.tags[x.key] == "" do p.tags[x.key] = v
		}
		if f.cover != "" && p.cover == "" do p.cover = f.cover
	}
	fill_tags(p, book, files)
}
