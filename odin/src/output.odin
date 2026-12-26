package main

// The panel for format, quality and hints.

import "core/model"
import "core:fmt"
import "kit"

// Change a setting of the output.
put :: proc(at: ^string, value: string) {
	push()
	at^ = value
	changed()
}

output_panel :: proc(c: ^kit.Col) {
	p := &app.p
	if len(p.files) == 0 do return
	d := &app.now
	kit.heading(c, "Overview")
	kit.row(c, d.head, d.detail, 0, d.converted > 0 ? .Info : .Check, d.converted > 0 ? kit.ACCENT : kit.GOOD)
	if kit.row_button(c, "Encoding", len(p.books) > 1 ? p.out.apart ? "One file per book" : "One file for all books" : short(d.plan), "Change…") do open_encoding("*")
	kit.gap(c)
	if len(p.books) > 1 && !p.out.apart {
		kit.heading(c, "Books in this file", "Most players show one flat list, so the book can be part of each chapter name. MP3 also stores the levels, for players that show them.")
		names_of_books(c)
	}
	if d.copied > 0 && d.converted > 0 {
		kit.heading(c, "Files that must be converted")
		n := 0
		for f in p.files do if why := d.why[f.id]; why != "" {
			n += 1
			if n <= 12 do kit.row(c, model.base_name(f.path), why)
		}
		if n > 12 do kit.row(c, fmt.tprintf("and %d more", n - 12))
		kit.gap(c)
	}
	if len(app.now.hints) > 0 {
		y := c.y
		kit.heading(c, "Worth a look")
		for x in app.now.hints do kit.row(c, x, "", 0, .Warn, kit.ACCENT)
		w := kit.button_width("Remove unused")
		if app.now.unused && kit.button({c.x + c.w - w, y - 6, w, 28}, "Remove unused", style = .Flat, tip = "Take out the chapters nothing leads to") {
			push()
			#reverse for x, i in p.chapters do if x.id not_in app.now.parts do ordered_remove(&p.chapters, i)
			changed()
			return
		}
		kit.gap(c)
	}
	kit.heading(c, "How the flow works", "Drag a file up or down to change the playing order. Drag its dot to a chapter; several files can lead to the same one. " +
		"Their files become puzzle pieces: drag a piece to change the order, onto another chapter, or out of it for a chapter of its own. The plus joins the next file. " +
		"Drag a book by its title to set which comes first. Drop a dot on empty space to disconnect it. " +
		"Double-click a chapter to rename it, or a file to play it.")
}
