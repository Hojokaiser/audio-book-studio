package kit

// The window, input, and the life of a frame.

import "base:runtime"
import "core:c"
import "core:strings"
import sdl "vendor:sdl3"
import tt "vendor:stb/truetype"

Id :: distinct u64

Press :: struct {
	key:              sdl.Keycode,
	ctrl, shift, alt: bool,
}

Seen :: struct { // for the test scripts
	text:  string,
	r:     Rect,
	layer: int,
}

State :: struct {
	window:                   ^sdl.Window,
	renderer:                 ^sdl.Renderer,
	size:                     Vec,
	scale, zoom:              f32, // pixels per unit
	// drawing
	commands:                 [dynamic]Command,
	vertices:                 [dynamic]sdl.Vertex,
	indices:                  [dynamic]c.int,
	clip:                     Rect,
	alpha:                    f32,
	atlas:                    ^sdl.Texture,
	glyphs:                   map[Key]Glyph,
	fonts:                    [dynamic]tt.fontinfo,
	more_loaded, atlas_full:  bool,
	pen:                      [2]int,
	row:                      int,
	// input of this frame
	mouse, press_at:          Vec,
	wheel:                    f32,
	down, pressed, released:  bool,
	clicks:                   int,
	keys:                     [dynamic]Press,
	typed:                    strings.Builder,
	composing:                string,
	shift, ctrl:              bool,
	// widgets
	layer, top, next_top:     int,
	focus, active:            Id, // text or button with the keyboard; what the mouse holds
	focus_taken:              bool,
	order:                    [dynamic]Id,
	tab:                      int,
	reveal:                   Id,
	reveal_at:                Rect,
	typing, was_typing:       bool, // a text box has the focus
	cursor, cursor_now:       sdl.SystemCursor,
	cursors:                  [sdl.SystemCursor]^sdl.Cursor,
	tip:                      string,
	tip_at:                   Rect,
	tip_since:                u64,
	tip_last:                 string,
	edit:                     Edit,
	combo:                    Combo,
	again:                    int, // draw this many more frames
	record:                   bool,
	seen:                     [dynamic]Seen,
	wake:                     u32,
}

@(private = "file")
the_ui: State
ui: ^State = &the_ui

open :: proc(title: cstring, w, h: int, record := false) -> bool {
	ui.record = record
	if !sdl.CreateWindowAndRenderer(title, c.int(w), c.int(h), {.RESIZABLE, .HIGH_PIXEL_DENSITY}, &ui.window, &ui.renderer) do return false
	window_icon()
	_ = sdl.SetRenderVSync(ui.renderer, 1)
	_ = sdl.SetWindowMinimumSize(ui.window, 980, 560)
	ui.wake = sdl.RegisterEvents(1)
	ui.zoom, ui.scale, ui.alpha, ui.mouse = 1, 1, 1, {-99, -99}
	measure()
	font_init()
	return true
}

// Ask for a new frame, from any thread.
wake :: proc "contextless" () {
	e: sdl.Event
	e.type = sdl.EventType(ui.wake)
	_ = sdl.PushEvent(&e)
}

@(private)
measure :: proc() {
	w, h: c.int
	_ = sdl.GetWindowSizeInPixels(ui.window, &w, &h)
	s := sdl.GetWindowDisplayScale(ui.window)
	ui.scale = min((s > 0 ? s : 1) * ui.zoom, max(f32(w) / 980, 0.5), max(f32(h) / 540, 0.5)) // everything has to fit
	ui.size = {f32(w), f32(h)} / ui.scale
}

@(private)
place_mouse :: proc(x, y: f32) {
	d := sdl.GetWindowPixelDensity(ui.window)
	ui.mouse = Vec{x, y} * (d > 0 ? d : 1) / ui.scale
}

feed :: proc(e: ^sdl.Event) {
	#partial switch e.type {
	case .MOUSE_MOTION: place_mouse(e.motion.x, e.motion.y)
	case .WINDOW_MOUSE_LEAVE: if !ui.down do ui.mouse = {-99, -99}
	case .MOUSE_WHEEL: ui.wheel += e.wheel.direction == .FLIPPED ? -e.wheel.y : e.wheel.y
	case .MOUSE_BUTTON_DOWN: if e.button.button == 1 {
		place_mouse(e.button.x, e.button.y)
		press(int(e.button.clicks))
	}
	case .MOUSE_BUTTON_UP: if e.button.button == 1 {
		place_mouse(e.button.x, e.button.y)
		ui.down, ui.released = false, true
	}
	case .KEY_DOWN:
		append(&ui.keys, Press{e.key.key, e.key.mod & sdl.KMOD_CTRL != {}, e.key.mod & sdl.KMOD_SHIFT != {}, e.key.mod & sdl.KMOD_ALT != {}})
	case .TEXT_INPUT:
		strings.write_string(&ui.typed, string(e.text.text))
		ui.composing = ""
	case .TEXT_EDITING:
		delete(ui.composing)
		ui.composing = strings.clone(string(e.edit.text))
	}
}

press :: proc(clicks: int) {
	ui.down, ui.pressed, ui.press_at, ui.clicks = true, true, ui.mouse, clicks
}

// Take a key press if it is there.
key :: proc(k: sdl.Keycode, ctrl := false, shift := false) -> bool {
	for p, i in ui.keys do if p.key == k && p.ctrl == ctrl && p.shift == shift && !p.alt {
		ordered_remove(&ui.keys, i)
		return true
	}
	return false
}

begin :: proc() {
	measure()
	if ui.atlas_full {
		atlas_clear()
		ui.atlas_full = false
	}
	m := sdl.GetModState()
	ui.shift, ui.ctrl = m & sdl.KMOD_SHIFT != {}, m & sdl.KMOD_CTRL != {}
	ui.clip = {0, 0, ui.size.x, ui.size.y}
	ui.layer, ui.next_top, ui.focus_taken, ui.cursor, ui.tip, ui.typing = 0, 0, false, .DEFAULT, "", false
	clear(&ui.order)
	ui.tab = 0
	if ui.record {
		for s in ui.seen do delete(s.text)
		clear(&ui.seen)
	}
}

end :: proc() {
	draw_combo()
	draw_tip()
	if ui.atlas_full do ui.again = max(ui.again, 1)
	flush()
	if ui.pressed && !ui.focus_taken do ui.focus = 0
	if key(sdl.K_TAB) do ui.tab = 1
	if key(sdl.K_TAB, shift = true) do ui.tab = -1
	if ui.tab != 0 && len(ui.order) > 0 {
		at := ui.tab > 0 ? -1 : len(ui.order)
		for x, i in ui.order do if x == ui.focus do at = i
		ui.focus = ui.order[(at + ui.tab + len(ui.order)) % len(ui.order)]
		ui.reveal = ui.focus
		ui.again = max(ui.again, 2)
	}
	if ui.next_top != ui.top do ui.again = max(ui.again, 1)
	ui.top = ui.next_top
	if !ui.down do ui.active = 0
	if ui.typing != ui.was_typing {
		if ui.typing do _ = sdl.StartTextInput(ui.window)
		else do _ = sdl.StopTextInput(ui.window)
		ui.was_typing = ui.typing
	}
	if ui.cursor != ui.cursor_now {
		if ui.cursors[ui.cursor] == nil do ui.cursors[ui.cursor] = sdl.CreateSystemCursor(ui.cursor)
		_ = sdl.SetCursor(ui.cursors[ui.cursor])
		ui.cursor_now = ui.cursor
	}
	ui.pressed, ui.released, ui.wheel = false, false, 0
	clear(&ui.keys)
	strings.builder_reset(&ui.typed)
}

show :: proc() {_ = sdl.RenderPresent(ui.renderer)}

// Everything after this lies above what came before, which no longer reacts.
begin_layer :: proc(n: int) {
	ui.layer = n
	ui.next_top = max(ui.next_top, n)
}

// Can widgets of the current layer react?
alive :: proc() -> bool {return ui.layer == ui.top && ui.combo.id == 0}

hovered :: proc(r: Rect) -> bool {
	return alive() && inside(r, ui.mouse) && inside(ui.clip, ui.mouse)
}

// Pressed and let go on the same thing.
clicked :: proc(r: Rect) -> bool {
	return ui.released && hovered(r) && inside(r, ui.press_at)
}

id :: proc(name: string, loc: runtime.Source_Code_Location) -> Id {
	h: u64 = 14695981039346656037
	add :: proc(h: ^u64, s: string) {for b in transmute([]u8)s do h^ = (h^ ~ u64(b)) * 1099511628211}
	add(&h, loc.file_path)
	h = (h ~ u64(loc.line) << 12 ~ u64(loc.column)) * 1099511628211
	add(&h, name)
	return Id(h | 1)
}

// Puts a widget in the Tab order. True if it has the keyboard.
focusable :: proc(i: Id, r: Rect) -> bool {
	if alive() do append(&ui.order, i)
	if ui.reveal == i do ui.reveal_at = r
	return ui.focus == i && ui.layer == ui.top
}
