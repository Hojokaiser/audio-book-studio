package main

// All chapter names as text, one per line.

import "core/model"
import "core:fmt"
import "core:strings"
import "kit"

@(private = "file")
text: string
@(private = "file")
fresh: bool

@(private = "file")
From :: enum {
	Now,
	Files,
	Titles,
	Numbers,
}

names_view :: proc() {
	if len(app.p.chapters) == 0 do return
	fill(.Now)
	fresh = true
	open_modal(draw_names)
}

@(private = "file")
fill :: proc(from: From) {
	b := strings.builder_make(context.temp_allocator)
	for c, i in app.p.chapters {
		name := c.name
		u := app.now.parts[c.id]
		alone := len(u) > 0 && len(app.p.files[u[0][0]].parts) == 1
		switch from {
		case .Now:
		case .Files: if alone do name = model.file_name(app.p.files[u[0][0]].path)
		case .Titles: if alone && app.p.files[u[0][0]].tags["title"] != "" do name = app.p.files[u[0][0]].tags["title"]
		case .Numbers: name = fmt.tprintf("Chapter %d", app.now.number[c.id] > 0 ? app.now.number[c.id] : i + 1)
		}
		if i > 0 do strings.write_byte(&b, '\n')
		one, _ := strings.replace_all(name, "\n", " ", context.temp_allocator)
		strings.write_string(&b, one)
	}
	text = strings.clone(strings.to_string(b))
}

@(private = "file")
draw_names :: proc() {
	r, closed := window("Chapter names", 600, 640)
	kit.text("One name per line. Edit them, paste a list, or start from:", r.x, r.y + 8, kit.DIM, 13, w = r.w)
	x := r.x
	for s, i in ([]string{"File names", "Title tags", "Chapter 1, 2, 3"}) {
		w := kit.button_width(s)
		if kit.button({x, r.y + 24, w, 32}, s, name = s) do fill(From(i + 1))
		x += w + 8
	}
	kit.area({r.x, r.y + 66, r.w, r.h - 136}, &text, false, "names", fresh)
	fresh = false
	lines := strings.split(strings.trim_right(text, "\n"), "\n", context.temp_allocator)
	n, all := len(lines), len(app.p.chapters)
	kit.text(fmt.tprintf("%d line%s for %d chapter%s%s", n, plural(n), all, plural(all),
		n < all ? ". Chapters without a line keep their name." : n > all ? ". Extra lines are ignored." : ""), r.x, r.y + r.h - 56, kit.DIM, 12, w = r.w)
	w := kit.button_width("Apply")
	if kit.button({r.x + r.w - w, r.y + r.h - 34, w, 34}, "Apply", style = .Main) {
		push()
		for l, i in lines do if i < all {
			s := strings.trim_space(l)
			if s != "" && s != app.p.chapters[i].name do model.rename_chapter(&app.p, app.p.chapters[i].id, s)
		}
		changed()
		closed = true
	}
	w2 := kit.button_width("Cancel")
	if kit.button({r.x + r.w - w - w2 - 8, r.y + r.h - 34, w2, 34}, "Cancel") do closed = true
	if closed do close_modal(draw_names)
}
