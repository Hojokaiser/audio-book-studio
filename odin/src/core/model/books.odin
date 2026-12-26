package model

// Changes to whole books.

import "core:fmt"
import "core:strings"

// Put a book with all its files before the one now at index `to`.
move_book :: proc(p: ^Project, id: string, to: int) {
	i := book_at(p, id)
	if i < 0 do return
	b := p.books[i]
	ordered_remove(&p.books, i)
	inject_at(&p.books, clamp(to > i ? to - 1 : to, 0, len(p.books)), b)
	order := make([dynamic]string, context.temp_allocator)
	for x in p.books do append(&order, x.id)
	sort_files(p, order[:])
	settle(p)
}

// Start a new book at this file, with the files after it in the same book.
start_book :: proc(p: ^Project, file: string, name := "") -> string {
	i := file_at(p, file)
	if i < 0 do return ""
	if len(p.books) == 0 {
		b := Book{id = new_id(), name = strings.clone("Book 1"), tags = copy_tags(p.tags), cover = p.cover}
		append(&p.books, b)
		for &f in p.files do f.book = b.id
	}
	b := Book{id = new_id(), name = name != "" ? strings.clone(name) : fmt.aprintf("Book %d", len(p.books) + 1)}
	append(&p.books, b)
	old := p.files[i].book
	for &f in p.files[i:] do if f.book == old do f.book = b.id
	settle(p)
	return b.id
}

// Undo a division: the files go to the book before it. The last book left means no books.
join_book :: proc(p: ^Project, id: string) {
	i := book_at(p, id)
	if i < 0 do return
	to := len(p.books) > 1 ? p.books[i > 0 ? i - 1 : 1].id : ""
	for &f in p.files do if f.book == id do f.book = to
	ordered_remove(&p.books, i)
	if len(p.books) <= 1 {
		if len(p.books) == 1 do keep_first(p)
		clear(&p.books)
		for &f in p.files do f.book = ""
	}
	settle(p)
}

remove_book :: proc(p: ^Project, id: string) {
	ids := make([dynamic]string, context.temp_allocator)
	for f in p.files do if f.book == id do append(&ids, f.id)
	for x in ids do remove_file(p, x)
}
