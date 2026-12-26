package main

// The panel at the side: one file, one chapter or one book. Without a choice it shows the output.

import "core/audio"
import "core/model"
import "core:fmt"
import "core:strings"
import "kit"

side_panel :: proc(r: kit.Rect) {
	kit.box(r, kit.PANEL)
	kit.box({r.x, r.y, 1, r.h}, kit.EDGE)
	c := kit.Col{r.x + 16, 0, r.w - 32}
	c.y = kit.scroll_begin(&app.side_scroll, {r.x + 1, r.y, r.w - 1, r.h}) + 16
	p := &app.p
	if i := model.file_at(p, app.sel); i >= 0 do file_panel(&c, i)
	else if i := model.chapter_at(p, app.sel); i >= 0 do chapter_panel(&c, i)
	else if i := model.book_at(p, app.sel); i >= 0 do book_panel(&c, i)
	else do output_panel(&c)
	kit.scroll_end(&app.side_scroll, c.y + 16)
	if kit.button({r.x + r.w - 44, r.y + 9, 30, 30}, "", .Close, .Flat, "Close this panel (Esc)") {
		select("")
		app.overview = false
	}
}

@(private = "file")
wide_button :: proc(c: ^kit.Col, label: string, icon := kit.Icon.None, style := kit.Style.Normal, tip := "", loc := #caller_location) -> bool {
	w := kit.button_width(label, icon)
	c.y += 36 + 6
	return kit.button({c.x + (c.w - w) / 2, c.y - 42, w, 34}, label, icon, style, tip, loc = loc)
}

// A text box in a panel that changes the project while typing.
entry :: proc(c: ^kit.Col, title: string, value: ^string, name: string, loc := #caller_location) -> bool {
	s := value^
	changed_, _ := kit.row_field(c, title, &s, name, loc)
	if !changed_ do return false
	typed(name)
	value^ = s
	return true
}

@(private = "file")
file_panel :: proc(c: ^kit.Col, i: int) {
	p := &app.p
	f := p.files[i]
	kit.heading(c, "File", f.path)
	r := kit.row(c, model.clock(f.duration), audio.describe(f), 34)
	if kit.button(r, "", .Play, .Flat, "Play this file") do play(f)
	why := app.now.why[f.id]
	kit.row(c, why != "" ? "Converted" : "Copied without re-encoding", why)
	kit.gap(c)

	kit.heading(c, "Leads to")
	names := make([]string, len(p.chapters) + 2, context.temp_allocator)
	names[0], names[1] = "No chapter mark", "New chapter"
	for x, k in p.chapters do names[k + 2] = x.name != "" ? x.name : "No name"
	for a in f.parts {
		if c.y > kit.ui.clip.y + kit.ui.clip.h + 200 || c.y < kit.ui.clip.y - 200 {
			c.y += 52 // out of sight
			continue
		}
		q := kit.Rect{c.x, c.y, c.w, 46}
		kit.box(q, kit.CARD, 9)
		if kit.button({q.x + 4, q.y + 7, 32, 32}, "", .Play, .Flat, "Play from here", name = a.id) do play(f, a.start)
		kit.text(model.clock(a.start, a.start % 1000 > 0), q.x + 40, q.y + 23, kit.DIM, 12)
		end := q.x + q.w - 8
		if a.start > 0 {
			end -= 34
			if kit.button({end + 2, q.y + 7, 32, 32}, "", .Trash, .Flat, "Remove this mark", name = a.id) {
				push()
				model.remove_part(p, f.id, a.id)
				changed()
				return
			}
		}
		now := model.chapter_at(p, a.chapter)
		if n, ok := kit.combo({q.x + 104, q.y + 8, end - q.x - 104, 30}, names, now < 0 ? 0 : now + 2, name = a.id); ok {
			link(f.id, a.id, n == 0 ? "" : n == 1 ? "new" : p.chapters[n - 2].id)
			return
		}
		c.y += 52
	}
	kit.gap(c)

	kit.heading(c, "Book")
	first := true
	for x in p.files[:i] do if x.book == f.book do first = false
	if len(p.books) > 0 {
		list := make([]string, len(p.books), context.temp_allocator)
		for b, k in p.books do list[k] = b.name != "" ? b.name : "No name"
		if n, ok := kit.row_combo(c, "Belongs to", list, model.book_at(p, f.book)); ok {
			b, last := p.books[n].id, 0
			for x, k in p.files do if x.book == b do last = k
			move(f.id, last + 1, b)
			return
		}
	}
	if kit.row_button(c, "Start a new book here", "This file and the ones after it", "Start", on = !first) {
		push()
		b := model.start_book(p, f.id)
		changed()
		select(b)
		return
	}
	kit.gap(c)

	kit.heading(c, "More chapters in this file", "Play the file and choose “Start chapter here”, type a time, or look for pauses.")
	@(static) at: string
	_, go := kit.row_field(c, "Start a chapter at, like 1:02:30", &at)
	if go {
		if ms, ok := model.parse_clock(at); ok {
			at = ""
			split_at(f.id, ms)
			return
		}
		toast("Write the time like 1:02:30")
	}
	if kit.row_button(c, "Find pauses", "Suggests chapters where the voice rests", "Find…") do find_pauses(f.id)
	kit.gap(c, 8)
	if wide_button(c, "Remove file", .Trash, .Danger) do remove_selected()
}

@(private = "file")
chapter_panel :: proc(c: ^kit.Col, i: int) {
	p := &app.p
	ch := p.chapters[i]
	kit.heading(c, "Chapter")
	if entry(c, "Name", &p.chapters[i].name, ch.id) {
		p.chapters[i].auto = false
		changed(typing = true)
	}
	kit.gap(c)
	parts := app.now.parts[ch.id]
	kit.heading(c, "Sound", len(parts) > 0 ? "" : "Nothing leads here, so this chapter is left out. Drag a dot to it.")
	for x in parts {
		f := p.files[x[0]]
		if kit.row_button(c, model.base_name(f.path), fmt.tprintf("from %s", model.clock(f.parts[x[1]].start)), "", .Play, "Play") do play(f, f.parts[x[1]].start)
	}
	kit.gap(c, 8)
	if wide_button(c, "Remove chapter", .Trash, .Danger) do remove_selected()
}

@(private = "file")
book_panel :: proc(c: ^kit.Col, i: int) {
	p := &app.p
	b := p.books[i]
	kit.heading(c, fmt.tprintf("Book %d of %d", i + 1, len(p.books)))
	name := b.name
	if entry(c, "Name", &name, b.id) {
		model.name_book(p, b.id, name)
		changed(typing = true)
	}
	r := kit.row(c, "Playing order", "Or drag the book in the flow", 72)
	if kit.button({r.x, r.y, 34, 32}, "", .Up, .Flat, "Earlier", i > 0) {
		move(b.id, i - 1)
		return
	}
	if kit.button({r.x + 38, r.y, 34, 32}, "", .Down, .Flat, "Later", i < len(p.books) - 1) {
		move(b.id, i + 2)
		return
	}
	n := len(model.files_of(p, b.id))
	kit.row(c, model.clock(model.length_of(p, b.id)), fmt.tprintf("%d file%s", n, plural(n)))
	kit.gap(c, 8)
	if wide_button(c, "Set up chapters", .Flow, tip = "Look the book up, or choose how many chapters it has") do ask_chapters(b.id)
	if wide_button(c, i > 0 ? "Join with the book before" : len(p.books) > 1 ? "Join with the next book" : "No separate book") {
		push()
		model.join_book(p, b.id)
		changed()
		return
	}
	if wide_button(c, "Remove book", .Trash, .Danger) do remove_selected()
}

_ :: strings
