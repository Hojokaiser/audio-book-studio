package main

// What happens in the flow: linking, moving, removing, splitting, and the keys.

import "core/model"
import "core:fmt"
import "core:slice"
import "core:strings"
import "kit"
import sdl "vendor:sdl3"

link :: proc(file, part, chapter: string) {
	push()
	moved := model.link(&app.p, file, part, chapter)
	changed()
	if moved do toast("The file moved next to the others of this chapter", "Undo", do_undo)
}

// Fit a file into a chapter as this piece.
join_piece :: proc(file, part, chapter: string, at: int) {
	p := &app.p
	for q, k in model.pieces(p, chapter) do if q.part == part && k == at do return // back where it was
	push()
	if model.join(p, file, part, chapter, at) do changed()
	else {
		unpush()
		toast("Pieces of a split file keep their order inside that file.")
	}
}

// The plus sign: what plays next becomes the next piece.
add_piece :: proc(chapter: string) {
	p := &app.p
	q, ok := model.next_piece(p, chapter)
	if !ok {
		toast("No file comes after this chapter. Drag the dot of another file here.")
		return
	}
	push()
	name := model.base_name(p.files[q.i].path)
	model.link(p, q.file, q.part, chapter)
	changed()
	toast(fmt.tprintf("%s joined this chapter", name), "Undo", do_undo)
}

pull_out :: proc(file, part: string) {
	push()
	c := model.pull_out(&app.p, file, part)
	changed()
	if i := model.chapter_at(&app.p, c); i >= 0 {
		select(c)
		toast(fmt.tprintf("“%s” is a chapter of its own now", app.p.chapters[i].name), "Undo", do_undo)
	}
}

// Move a file, book or chapter before the one now at this place.
move :: proc(id: string, to: int, book := "") {
	push()
	ok := true
	if model.file_at(&app.p, id) >= 0 do model.move_file(&app.p, id, to, book)
	else if model.book_at(&app.p, id) >= 0 do model.move_book(&app.p, id, to)
	else do ok = model.move_chapter(&app.p, id, to)
	if ok do changed()
	else {
		unpush()
		toast("This chapter shares a file, so it cannot move. Move the file instead.")
	}
}

remove_selected :: proc() {remove(app.sel)}

// Takes a file, a chapter or a book out of the project. Nothing on the disk is touched.
remove :: proc(id: string) {
	p := &app.p
	if id == "" do return
	name := ""
	push()
	if i := model.file_at(p, id); i >= 0 {
		name = fmt.tprintf("%s removed. The file is still on disk.", model.base_name(p.files[i].path))
		model.remove_file(p, id)
	} else if model.book_at(p, id) >= 0 {
		name = fmt.tprintf("%s removed. Your files are still on disk.", book_title(id))
		model.remove_book(p, id)
	} else if i := model.chapter_at(p, id); i >= 0 {
		name = fmt.tprintf("Chapter “%s” removed. Its sound plays on in the chapter before it.", p.chapters[i].name)
		model.remove_chapter(p, id)
	} else {
		unpush()
		return
	}
	player_check()
	changed()
	toast(name, "Undo", do_undo)
}

remove_all :: proc() {
	push()
	p := &app.p
	out := p.out
	use_project(model.empty(), new_memory())
	app.p.out = out
	player_stop()
	changed()
	toast("Everything removed. Your files are still on disk.", "Undo", do_undo)
}

clear_some :: proc(books: bool) {
	push()
	if books do model.clear_books(&app.p)
	else do model.clear_chapters(&app.p)
	changed()
	toast(books ? "The files are one book now" : "All chapters removed. The files stay.", "Undo", do_undo)
}

// The file being played may be gone.
@(private = "file")
player_check :: proc() {if player.file != "" && model.file_at(&app.p, player.file) < 0 do player_stop()}

sort_files :: proc() {
	push()
	slice.stable_sort_by(app.p.files[:], proc(a, b: model.File) -> bool {return model.natural_less(a.path, b.path)})
	model.settle(&app.p)
	changed()
}

@(private = "file")
new_chapter: string

split_at :: proc(file: string, ms: int) {
	if model.file_at(&app.p, file) < 0 do return
	push()
	c := model.split(&app.p, file, ms)
	if c == "" {
		unpush()
		toast("There is already a mark here, or the time is outside the file.")
		return
	}
	changed()
	new_chapter = c
	toast(fmt.tprintf("New chapter at %s", model.clock(ms)), "Name it", proc() {
		app.page = .Flow
		rename(new_chapter)
	})
}

// Keys nobody else took, at the end of a frame.
flow_keys :: proc() {
	p := &app.p
	u := kit.ui
	ids := make([dynamic]string, context.temp_allocator)
	if model.chapter_at(p, app.sel) >= 0 do for c in p.chapters do append(&ids, c.id)
	else if model.book_at(p, app.sel) >= 0 do for b in p.books do append(&ids, b.id)
	else do for f in p.files do append(&ids, f.id)
	k, _ := slice.linear_search(ids[:], app.sel)
	for i := 0; i < len(u.keys); i += 1 {
		e := u.keys[i]
		if e.ctrl do continue
		switch e.key {
		case sdl.K_DELETE: remove_selected()
		case sdl.K_F2: rename(app.sel)
		case sdl.K_SPACE: play_pause()
		case sdl.K_UP, sdl.K_DOWN:
			if len(ids) == 0 do continue
			up := e.key == sdl.K_UP
			if !e.alt {
				select(ids[up ? max(0, k - 1) : min(len(ids) - 1, k + 1)])
			} else if app.sel != "" {
				n := up ? k - 1 : k + 1
				f := model.file_at(p, app.sel)
				if f >= 0 && n >= 0 && n < len(p.files) && p.files[n].book != p.files[f].book do move(app.sel, k, p.files[n].book) // over the edge into the next book
				else if up ? k > 0 : k < len(ids) - 1 do move(app.sel, up ? k - 1 : k + 2)
			}
			show_selected()
		case: continue
		}
		u.again = max(u.again, 2)
		return
	}
}

_ :: strings
