package main

// Letting the user bring their own encoder, notice included.

import "core/encoders"
import "core:fmt"
import "core:strings"
import "kit"
import sdl "vendor:sdl3"

@(private = "file")
tool: encoders.Tool
@(private = "file")
wanted: string // encoder to use once the program is there
@(private = "file")
use_it: proc(key: string)
@(private = "file")
notice: string

// use: puts the encoder into the settings it was chosen for
pick_encoder :: proc(key: string, use: proc(key: string)) {
	t := encoders.choice(key).tool
	use_it = use
	if t != "" && encoders.path(t) == "" do set_up(t, key)
	else do use(key)
}

// The notice first, then the user picks the program file.
set_up :: proc(name, key: string) {
	tool, wanted = encoders.tool(name), key
	notice = encoders.notice(tool)
	open_modal(draw_notice)
}

@(private = "file")
draw_notice :: proc() {
	h := kit.paragraph(notice, 0, 0, 560, kit.FG, 13, draw = false)
	r, closed := window(fmt.tprintf("Use your own %s", tool.name), 600, h + 176)
	@(static) scroll: kit.Scroll
	y := kit.scroll_begin(&scroll, {r.x, r.y, r.w, r.h - 86})
	kit.paragraph(notice, r.x, y, 560, kit.FG, 13)
	kit.scroll_end(&scroll, y + h)
	link_ := fmt.tprintf("About %s and its licence", tool.name)
	b := r.y + r.h
	if kit.button({r.x, b - 76, kit.button_width(link_, .Info), 32}, link_, .Info, .Flat) do _ = sdl.OpenURL(strings.clone_to_cstring(tool.site, context.temp_allocator))
	yes := fmt.tprintf("I agree, choose %s…", ODIN_OS == .Windows ? tool.file : tool.name)
	w := kit.button_width(yes)
	if kit.button({r.x + r.w - w, b - 32, w, 34}, yes, style = .Main) {
		close_modal(draw_notice)
		choose(.One, "Programs", ODIN_OS == .Windows ? "exe" : "", proc(p: []string) {
			v, err := encoders.choose(tool.name, p[0])
			if err != "" {
				message(fmt.tprintf("%s was not set up", tool.name), err)
				return
			}
			toast(fmt.tprintf("%s %s is ready", tool.name, v))
			changed(app.dirty)
			if wanted != "" do use_it(wanted)
		})
		return
	}
	w2 := kit.button_width("Cancel")
	if kit.button({r.x + r.w - w - w2 - 8, b - 32, w2, 34}, "Cancel") || closed do close_modal(draw_notice)
}

// The other kinds of AAC: on only after the user took the risk, off goes back to the built-in AAC-LC.
more_aac :: proc(on: bool, use: proc(key: string)) {
	if on {
		open_modal(draw_risk)
		return
	}
	encoders.keep_setting("more_aac", "")
	use("ffmpeg")
	changed(app.dirty)
}

@(private = "file")
draw_risk :: proc() {
	h := kit.paragraph(encoders.RISK, 0, 0, 560, kit.FG, 13, draw = false)
	r, closed := window("More kinds of AAC", 600, h + 140)
	@(static) scroll: kit.Scroll
	y := kit.scroll_begin(&scroll, {r.x, r.y, r.w, r.h - 50})
	kit.paragraph(encoders.RISK, r.x, y, 560, kit.FG, 13)
	kit.scroll_end(&scroll, y + h)
	b := r.y + r.h
	yes := "I understand, at my own risk"
	w := kit.button_width(yes)
	if kit.button({r.x + r.w - w, b - 32, w, 34}, yes, style = .Main) {
		encoders.keep_setting("more_aac", "yes")
		close_modal(draw_risk)
		changed(app.dirty)
		return
	}
	w2 := kit.button_width("Cancel")
	if kit.button({r.x + r.w - w - w2 - 8, b - 32, w2, 34}, "Cancel") || closed do close_modal(draw_risk)
}

own_encoders :: proc() {open_modal(draw_own)}

@(private = "file")
draw_own :: proc() {
	r, closed := window("Your own encoders", 540, 300)
	c := kit.Col{r.x, r.y, r.w}
	kit.heading(&c, "", "These programs are not part of Audio Book Studio. If you have them, you can use them for M4B books. Everything else is encoded with FFmpeg.")
	kit.gap(&c, 6)
	for t in encoders.TOOLS {
		path := app.now.tools[t.name]
		label := path != "" ? "Change…" : "Choose…"
		w := kit.button_width(label)
		b := kit.row(&c, t.name, path != "" ? path : "Not set up", path != "" ? w + 40 : w)
		if path != "" && kit.button({b.x, b.y, 32, 32}, "", .Trash, .Flat, "Stop using it. The program itself is not deleted.", name = t.name) {
			encoders.forget(t.name)
			changed(app.dirty)
			return
		}
		if kit.button({b.x + b.w - w, b.y, w, 32}, label, name = t.name) {
			close_modal(draw_own)
			set_up(t.name, "")
			return
		}
	}
	if closed do close_modal(draw_own)
}
