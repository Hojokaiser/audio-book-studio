package main

// "Components and updates": the programs of other makers, every part with its version, and newer ones.

import "core/credit"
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
Copyright (C) 2026 Hojokaiser

This program is free software. You can use it, pass it on and change it under the terms of the GNU General Public License, version 3, as published by the Free Software Foundation. It costs nothing, and it comes without any warranty. Whoever passes it on, changed or not, gives the source code too and keeps the credit to its maker, as the file NOTICE says. See https://www.gnu.org/licenses/ for the full text.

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
tool: parts.Part // FFmpeg
@(private = "file")
tool_own, tool_note: string // tool_own: the version that came with the program, if another one is used
@(private = "file")
tool_new: updates.Component // worth an update
@(private = "file")
tool_asked: bool

@(private = "file")
fill :: proc() {
	list := make([dynamic]Row)
	base, mix := parts.built_in(), parts.in_use()
	tool, tool_own = {}, ""
	if p, there := mix["ffmpeg"]; there do tool, tool_own = p, p.added ? base["ffmpeg"].version : ""
	for id, p in mix do if p.kind != "tools" do append(&list, Row{id, p.name, p.about, p.version, p.added ? base[id].version : ""})
	slice.sort_by(list[:], proc(a, b: Row) -> bool {return a.name < b.name})
	rows, way = list[:], updates.way()
}

parts_view :: proc() {
	fill()
	open_modal(draw_parts)
	if !tool_asked && !ready && updates.can_load_components() do look_for_ffmpeg(true)
}

// It asks at the source of FFmpeg. tell: at the start, with a short message if there is a newer one.
@(private = "file")
look_for_ffmpeg :: proc(quiet: bool, tell := false) {
	tool_asked = true
	start_job({title = "Looking for FFmpeg", quiet = quiet, flag = tell, work = proc(j: ^Job) {
		c: updates.Component
		c, j.err = updates.look_ffmpeg(progress(j))
		d, _ := json.marshal(c)
		j.text_out = string(d)
	}, done = proc(j: ^Job) {
		if j.err != "" {
			tool_note = "Its source could not be reached"
			return
		}
		tool_new = {}
		_ = json.unmarshal_string(j.text_out, &tool_new)
		tool_note = "Up to date"
		if j.flag && tool_new.version != "" do toast(fmt.tprintf("FFmpeg %s is ready to load", version_text(tool_new.version)), "Show", parts_view)
	}})
}

@(private = "file")
version_text :: proc(v: string) -> string {
	n, day := updates.version_and_day(v)
	return day == "" ? n : fmt.tprintf("%s, built %s", n, day)
}

@(private = "file")
draw_components :: proc(c: ^kit.Col) {
	kit.heading(c, "Components", "Programs from other makers. Updates come straight from their own source.")
	if tool.id == "" || !updates.can_load_components() {
		kit.row(c, "FFmpeg", way == .Flatpak ? "Reads, converts and plays sound. Comes with the Flatpak runtime, which your software centre updates." : way == .Store ? "Reads, converts and plays sound. Updated by the Microsoft Store." : "Reads, converts and plays sound. The one on this computer is used.")
	} else {
		label, back := tool_new.version != "" ? "Update" : "Look", "Go back"
		w := kit.button_width(label)
		b := tool_own != "" ? kit.button_width(back) + 8 : 0
		say := tool_new.version != "" ? fmt.tprintf("%s is ready to load, %s", version_text(tool_new.version), size_text(tool_new.size)) : tool_note
		if tool_own != "" do say = fmt.tprintf("%s%sCame with %s", say, say != "" ? ". " : "", version_text(tool_own))
		q := kit.row(c, fmt.tprintf("FFmpeg %s", version_text(tool.version)), fmt.tprintf("From %s, as listed on ffmpeg.org\n%s", updates.FFMPEG_FROM, say), w + b)
		if b > 0 && kit.button({q.x + q.w - w - b, q.y, b - 8, 32}, back, .None, .Normal, "Use the FFmpeg that came with the program", !ready, "Go back FFmpeg") {
			parts.go_back("ffmpeg")
			ready, tool_new, tool_asked = true, {}, false
			fill()
		}
		if kit.button({q.x + q.w - w, q.y, w, 32}, label, .None, tool_new.version != "" ? .Main : .Normal, tool_new.version != "" ? "Load it from its source and use it from the next start" : "Ask its source for a newer one", !ready, "FFmpeg") {
			if tool_new.version == "" do look_for_ffmpeg(false)
			else do start_job({title = "Updating FFmpeg", work = proc(j: ^Job) {j.err = updates.update_ffmpeg(progress(j))}, done = proc(j: ^Job) {
				tool_new, tool_note = {}, ""
				installed(j)
			}})
		}
	}
	if kit.row_button(c, "fdkaac and exhale", "Encoders of your own. Their makers only give out source code, so you choose the program yourself.", "Set up") do own_encoders()
}

// New parts wait for a new start.
@(private = "file")
draw_ready :: proc(c: ^kit.Col) -> bool {
	if !kit.row_button(c, "The change is ready", "It is used after a new start. Your project opens again.", "Start again", .Check) do return false
	close_modal(draw_parts)
	guard(proc() {app.again, app.quit = true, true})
	return true
}

@(private = "file")
size_text :: proc(n: int) -> string {
	return n >= 1 << 20 ? fmt.tprintf("%.1f MB", f64(n) / (1 << 20)) : fmt.tprintf("%d KB", max(1, n >> 10))
}

// quiet: at the start, without a window, and silent if there is no connection
look_for_updates :: proc(quiet := false) {
	if quiet && updates.can_load_components() do look_for_ffmpeg(true, true)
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
	start_job({title = "Adding parts", paths = paths, work = proc(j: ^Job) {_, j.err = updates.install(j.paths, progress(j))}, done = installed})
}

@(private = "file")
draw_parts :: proc() {
	r, closed := window("Components and updates", 620, 660)
	@(static) scroll: kit.Scroll
	@(static) was_ready: bool
	if ready && !was_ready do scroll.y = 0 // the button to start again is at the top
	was_ready = ready
	v := kit.Rect{r.x, r.y, r.w + 12, r.h}
	c := kit.Col{x = r.x, y = kit.scroll_begin(&scroll, v), w = r.w}
	if ready && draw_ready(&c) {
		kit.scroll_end(&scroll, c.y)
		return
	}
	draw_components(&c)
	kit.gap(&c)
	kit.heading(&c, "Audio Book Studio", "Only the parts that changed are loaded, and you decide when.")
	switch way {
	case .Flatpak: kit.row(&c, "Updated by your software centre", "It loads only what changed, by itself.", 0, .Info)
	case .Store: kit.row(&c, "Updated by the Microsoft Store", "It loads only what changed, by itself.", 0, .Info)
	case .None: kit.row(&c, "Not set up in this version", "There is no address for updates yet.", 0, .Info)
	case .Here:
		if ready {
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
	by := credit.read()
	kit.heading(&c, "About")
	if kit.row_button(&c, strings.join(by.words, " ", context.temp_allocator), fmt.tprintf("By %s, %s", by.maker, short_url(by.page)), "Website") do visit(by.page)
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
	if kit.row_button(&c, "Free and open source", "GNU General Public License, version 3. No warranty.", "Read") do message("Licences", LICENCES)
	kit.scroll_end(&scroll, c.y)
	if closed do close_modal(draw_parts)
}

_ :: run
