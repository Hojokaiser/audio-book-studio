package model

// One file for each book: what belongs to a book alone, and the project cut into the files it becomes.

import "core:slice"
import "core:strings"

copy_tags :: proc(t: Tags, allocator := context.allocator) -> Tags {
	out := make(Tags, allocator = allocator)
	for k, v in t do if v != "" do out[strings.clone(k, allocator)] = strings.clone(v, allocator)
	return out
}

// Does every book become a file of its own?
apart :: proc(p: ^Project) -> bool {return p.out.apart && len(p.books) > 0}

// The settings that count for a book.
out_of :: proc(p: ^Project, book: string) -> Out {
	i := book_at(p, book)
	return i >= 0 && p.books[i].own && apart(p) ? p.books[i].out : p.out
}

// One book as a project of its own. Shares its texts with p, so it is only for reading.
single :: proc(p: ^Project, book: string, allocator := context.temp_allocator) -> Project {
	context.allocator = allocator
	i := book_at(p, book)
	if i < 0 do return p^
	b := p.books[i]
	q := Project{v = p.v, tags = copy_tags(b.tags), more = b.more, cover = b.cover, out = out_of(p, book)}
	q.files, q.chapters = make([dynamic]File), make([dynamic]Chapter)
	if q.tags["title"] == "" do q.tags["title"] = b.name
	for f in p.files do if f.book == book {
		append(&q.files, f)
		q.files[len(q.files) - 1].book = ""
	}
	mine := chapters_of(p, book)
	for c in p.chapters do if slice.contains(mine, c.id) do append(&q.chapters, c)
	return q
}

// The files that will be written: the whole project, or one for each book.
units :: proc(p: ^Project, allocator := context.temp_allocator) -> []Project {
	n := apart(p) ? len(p.books) : 1
	out := make([]Project, n, allocator)
	if n == 1 && !apart(p) do out[0] = p^
	else do for b, i in p.books do out[i] = single(p, b.id, allocator)
	return out
}

// Give a book the tags its files bring, where it has none yet.
fill_tags :: proc(p: ^Project, book: string, files: []File) {
	i := book_at(p, book)
	if i < 0 || len(files) == 0 do return
	b := &p.books[i]
	for x in FIELDS do for f in files {
		v := f.tags[x.key == "title" ? "album" : x.key]
		if v == "" && x.key == "title" && len(files) == 1 do v = f.tags["title"]
		if v != "" && b.tags[x.key] == "" do b.tags[x.key] = strings.clone(v)
	}
	for f in files do if b.cover == "" && f.cover != "" do b.cover = strings.clone(f.cover)
}

// Books without a title are called what they are named after.
title_books :: proc(p: ^Project) {
	for &b in p.books do if b.tags["title"] == "" && b.name != "" do b.tags["title"] = strings.clone(b.name)
}

// One file for each book, or one for all.
set_apart :: proc(p: ^Project, on: bool) {
	p.out.apart = on
	if on do for b in p.books do if len(b.tags) == 0 && b.cover == "" do fill_tags(p, b.id, files_of(p, b.id))
	if on do title_books(p)
}

// A new name, which is also the title unless the user gave another one.
name_book :: proc(p: ^Project, book, name: string) {
	i := book_at(p, book)
	if i < 0 do return
	b := &p.books[i]
	if t := b.tags["title"]; t == "" || t == b.name do b.tags["title"] = strings.clone(name)
	b.name = strings.clone(name)
}

// Add files to a book that is there already.
add_to :: proc(p: ^Project, files: []File, book: string) {
	if len(files) == 0 do return
	add_batch(p, files, book)
	settle(p)
}

// Take all chapters away. The files stay.
clear_chapters :: proc(p: ^Project) {
	for &f in p.files {
		f.parts = make([dynamic]Part)
		append(&f.parts, Part{new_id(), 0, ""})
	}
	p.chapters = make([dynamic]Chapter)
}

// Take the division into books away. The files and chapters stay, and the first book lends its tags.
clear_books :: proc(p: ^Project) {
	if len(p.books) == 0 do return
	keep_first(p)
	p.books = make([dynamic]Book)
	for &f in p.files do f.book = ""
}

// Before the last division goes: what the first book has is kept for the whole.
@(private)
keep_first :: proc(p: ^Project) {
	b := p.books[0]
	if p.out.apart { // every book had its own, so nothing of the others may mix in
		p.tags, p.more = make(Tags), {}
	}
	for k, v in b.tags do if v != "" && p.tags[k] == "" do p.tags[strings.clone(k)] = strings.clone(v)
	if p.cover == "" || p.out.apart && b.cover != "" do p.cover = b.cover
	if len(p.more) == 0 do p.more = b.more
	if b.own && p.out.apart {
		p.out = b.out
		p.out.apart = true
	}
}

// The folder a book came from: the deepest one that holds all its files.
place_of :: proc(p: ^Project, book := "") -> string {
	out, first := "", true
	for f in p.files do if in_scope(f, book) {
		d := dir_name(f.path)
		if first do out, first = d, false
		for out != "" && out != d && !(strings.has_prefix(d, out) && (d[len(out)] == '/' || d[len(out)] == '\\')) do out = dir_name(out)
	}
	return out
}
