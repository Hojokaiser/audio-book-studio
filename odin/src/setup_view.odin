package main

// How many chapters: one per file, a number, or a lookup.

import "core/audio"
import "core/model"
import "core:fmt"
import "kit"

@(private = "file")
book: string
@(private = "file")
amount: f64

// The book meant when several are in the project: the given one, the selected one, or the first.
scope :: proc(id: string) -> string {
	p := &app.p
	if len(p.books) == 0 do return ""
	if model.book_at(p, id) >= 0 do return id
	if model.book_at(p, app.sel) >= 0 do return app.sel
	if i := model.file_at(p, app.sel); i >= 0 do return p.files[i].book
	if u, ok := app.now.parts[app.sel]; ok do return p.files[u[0][0]].book
	return p.books[0].id
}

ask_chapters :: proc(id: string) {
	if len(app.p.files) == 0 do return
	book = scope(id)
	amount = f64(max(1, len(model.chapters_of(&app.p, book))))
	open_modal(draw_setup)
}

@(private = "file")
draw_setup :: proc() {
	p := &app.p
	files, now := len(model.files_of(p, book)), len(model.chapters_of(p, book))
	r, closed := window("How many chapters?", 540, now != files ? 366 : 308)
	c := kit.Col{r.x, r.y, r.w}
	info := fmt.tprintf("%d file%s, %s", files, plural(files), model.clock(model.length_of(p, book)))
	i := model.book_at(p, book)
	kit.heading(&c, i >= 0 ? p.books[i].name : "", info)
	kit.gap(&c, 4)
	if kit.row_link(&c, "Look up the book", "Finds the real chapter names, cover, author and reader online", .Search) {
		close_modal(draw_setup)
		search_book(book)
		return
	}
	if now != files && kit.row_link(&c, fmt.tprintf("Keep the %d chapters it has now", now), "For example the ones stored in the files", .Check) do closed = true
	if kit.row_link(&c, "One chapter per file", fmt.tprintf("%d chapter%s, named after the files", files, plural(files)), .List) {
		close_modal(draw_setup)
		push()
		model.per_file(p, book)
		changed()
		return
	}
	set := kit.row_number(&c, "This many chapters", files < 2 ? "Finds the most likely places by listening for pauses" :
		"Finds the most likely places at the start of files and in pauses", &amount, 1, 999, 1, 62)
	if kit.button(set, "Set", style = .Main) {
		close_modal(draw_setup)
		set_amount(int(amount), book)
		return
	}
	if closed do close_modal(draw_setup)
}

set_amount :: proc(n: int, id: string) {
	files := model.files_of(&app.p, id)
	if n == len(files) {
		push()
		model.per_file(&app.p, id)
		changed()
		return
	}
	j := new_job({title = "Finding chapters", book = id, n = n, work = proc(j: ^Job) {
		j.places, j.err = audio.places(model.files_of(&j.p, j.book, context.allocator), j.n, progress(j))
	}, done = proc(j: ^Job) {
		marks := make([]model.Mark, len(j.places), context.temp_allocator)
		for at, i in j.places do marks[i] = {at, fmt.tprintf("Chapter %d", i + 1)}
		push()
		k := model.place(&app.p, marks, j.book, 0)
		changed()
		toast(k == j.n ? fmt.tprintf("%d chapters set. Play the starts to check them.", k) : fmt.tprintf("Only %d likely places found for %d chapters", k, j.n), "Undo", do_undo)
	}})
	context.allocator = job_memory(j)
	j.p = copy_project()
	run_job(j)
}
