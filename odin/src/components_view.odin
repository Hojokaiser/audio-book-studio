package main

// "Parts and updates": every part with its version, and newer ones.

import "core/encoders"
import "core/parts"
import "core/run"
import "core/updates"
import "core:encoding/json"
import "core:fmt"
import "core:slice"
import "core:strings"
import "kit"

@(private = "file")
LICENCES :: `Audio Book Studio
Copyright (C) 2026 Audio Book Studio contributors

This program is free software. You can use it, pass it on and change it under the terms of the GNU General Public License, version 3 or any later version, as published by the Free Software Foundation. It costs nothing, and it comes without any warranty. See https://www.gnu.org/licenses/ for the full text.

Made with Odin and SDL3 (zlib licence), stb (MIT) and the DejaVu fonts (Bitstream Vera licence). Sound is read and written by FFmpeg (GPL and LGPL), and MP3 is written with LAME (LGPL). Internet access goes through curl. The full texts are in the folder “licenses” that comes with the program.

Opus and FLAC are free of royalties. The known patents on MP3 have run out. Some kinds of AAC can still be covered by patents, depending on the country.`

@(private = "file")
Row :: struct {
	id, name, about, version, own: string, // own: the version that came with the program, if another one is used
}
@(private = "file")
rows: []Row
@(private = "file")
offers: []updates.Offer
@(private = "file")
note: string
@(private = "file")
ready: bool // new parts wait for the next start
@(private = "file")
way: updates.Way

@(private = "file")
fill :: proc() {
	list := make([dynamic]Row)
	base, mix := parts.built_in(), parts.in_use()
	for id, p in mix do append(&list, Row{id, p.name, p.about, p.version, p.added ? base[id].version : ""})
	slice.sort_by(list[:], proc(a, b: Row) -> bool {return a.name < b.name})
	rows, way = list[:], updates.way()
}

parts_view :: proc() {
	fill()
	open_modal(draw_parts)
}

@(private = "file")
size_text :: proc(n: int) -> string {
	return n >= 1 << 20 ? fmt.tprintf("%.1f MB", f64(n) / (1 << 20)) : fmt.tprintf("%d KB", max(1, n >> 10))
}

// quiet: at the start, without a window, and silent if there is no connection
look_for_updates :: proc(quiet := false) {
	if updates.way() != .Here do return
	start_job({title = "Looking for updates", quiet = quiet, flag = quiet, work = proc(j: ^Job) {
		list: []updates.Offer
		list, j.err = updates.look(progress(j))
		if j.err == "" {
			d, _ := json.marshal(list)
			j.text_out = string(d)
		}
	}, done = proc(j: ^Job) {
		if j.err != "" do return
		offers = nil
		_ = json.unmarshal_string(j.text_out, &offers)
		note = strings.clone(len(offers) == 0 ? "Everything is up to date" : "")
		if j.flag && len(offers) > 0 do toast(fmt.tprintf("%d part%s can be updated", len(offers), plural(len(offers))), "Show", parts_view)
	}})
}

@(private = "file")
installed :: proc(j: ^Job) {
	offers, note, ready = nil, "", true
	fill()
}

@(private = "file")
get_updates :: proc() {
	d, _ := json.marshal(offers)
	start_job({title = "Updating", path = string(d), work = proc(j: ^Job) {
		list: []updates.Offer
		_ = json.unmarshal_string(j.path, &list)
		_, j.err = updates.update(list, progress(j))
	}, done = installed})
}

@(private = "file")
from_file :: proc(paths: []string) {
	list := make([]string, len(paths))
	for p, i in paths do list[i] = strings.clone(p)
	start_job({title = "Adding parts", paths = list, work = proc(j: ^Job) {_, j.err = updates.install(j.paths, progress(j))}, done = installed})
}

@(private = "file")
draw_parts :: proc() {
	r, closed := window("Parts and updates", 620, 660)
	@(static) scroll: kit.Scroll
	v := kit.Rect{r.x, r.y, r.w + 12, r.h}
	c := kit.Col{x = r.x, y = kit.scroll_begin(&scroll, v), w = r.w}
	kit.heading(&c, "Updates", "Only the parts that changed are loaded, and you decide when.")
	switch way {
	case .Flatpak: kit.row(&c, "Updated by your software centre", "It loads only what changed, by itself.", 0, .Info)
	case .Store: kit.row(&c, "Updated by the Microsoft Store", "It loads only what changed, by itself.", 0, .Info)
	case .None: kit.row(&c, "Not set up in this version", "There is no address for updates yet.", 0, .Info)
	case .Here:
		if ready {
			if kit.row_button(&c, "The new parts are ready", "They are used after a new start. Your project opens again.", "Start again", .Check) {
				close_modal(draw_parts)
				guard(proc() {app.again, app.quit = true, true})
				kit.scroll_end(&scroll, c.y)
				return
			}
		} else if len(offers) > 0 {
			total := 0
			for o in offers do total += o.size
			if kit.row_button(&c, fmt.tprintf("%d part%s can be updated", len(offers), plural(len(offers))), size_text(total), "Update", .Info) do get_updates()
			for o in offers do kit.row(&c, fmt.tprintf("%s %s", o.name, o.version), o.notes != "" ? fmt.tprintf("%s, %s", o.notes, size_text(o.size)) : size_text(o.size))
		} else if kit.row_button(&c, "Look for updates", note != "" ? note : "Asks only for the list of versions", "Look") do look_for_updates()
		by_itself := encoders.setting("updates", "yes") == "yes"
		if kit.row_switch(&c, "Look at every start", "Tells you when there is something new", &by_itself) do encoders.keep_setting("updates", by_itself ? "yes" : "no")
		if kit.row_button(&c, "Add a part from a file", "For a computer without internet", "Choose…") do choose(.Many, "Parts", updates.EXT[1:], from_file)
	}
	if menu_possible() {
		listed := menu_has()
		if kit.row_switch(&c, "Show in the app menu", "With its icon, so you can start it like any other app", &listed) {
			if !listed do menu_remove()
			else if !menu_add() do toast("The app menu could not be changed")
		}
	}
	kit.gap(&c)
	kit.heading(&c, "Parts", "Each one can be updated alone.")
	for w in rows {
		label := "Go back"
		bw := kit.button_width(label)
		q := kit.row(&c, fmt.tprintf("%s %s", w.name, w.version), w.own != "" ? fmt.tprintf("%s. Updated, came with %s", w.about, w.own) : w.about, w.own != "" ? bw : 0)
		if w.own != "" && kit.button({q.x + q.w - bw, q.y, bw, 32}, label, .None, .Normal, "Use the version that came with the program", name = strings.concatenate({"Go back ", w.name}, context.temp_allocator)) {
			parts.go_back(w.id)
			ready = true
			fill()
			break
		}
	}
	kit.gap(&c)
	kit.heading(&c, "Licence")
	if kit.row_button(&c, "Free and open source", "GNU General Public License, version 3 or later. No warranty.", "Read") do message("Licences", LICENCES)
	kit.scroll_end(&scroll, c.y)
	if closed do close_modal(draw_parts)
}

_ :: run
