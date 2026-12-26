package kit

// Buttons, switches, lists and everything else that reacts.

import "core:math"
import "core:slice"
import "core:strings"
import sdl "vendor:sdl3"

// The look, one place for all colours
BG := hex(0x17172b)
PANEL := hex(0x1f1f38)
CARD := hex(0x2a2a49)
CARD_HOT := hex(0x343459)
FIELD := hex(0x141426)
FG := hex(0xf4f3fa)
DIM := hex(0xf4f3fa, 0.62)
EDGE := hex(0xffffff, 0.09)
ACCENT := hex(0xffb84d)
ACCENT_FG := hex(0x231a05)
GOOD := hex(0x3cc98c)
BAD := hex(0xf0616a)
FOCUS := hex(0x7f8cff)

Style :: enum {
	Normal,
	Main,
	Flat,
	Danger,
}

button_width :: proc(label: string, icon := Icon.None) -> f32 {
	return (label == "" ? 34 : width(label, 13, true) + 26) + (icon != .None && label != "" ? 22 : 0)
}

button :: proc(r: Rect, label := "", icon := Icon.None, style := Style.Normal, tip := "", on := true, name := "", loc := #caller_location) -> bool {
	i := id(name != "" ? name : label, loc)
	focus := on && focusable(i, r)
	hot := on && hovered(r)
	held := hot && ui.down && inside(r, ui.press_at)
	bg, fg := hot ? CARD_HOT : CARD, FG
	switch style {
	case .Normal:
	case .Main: bg, fg = hot ? hex(0xffc874) : ACCENT, ACCENT_FG
	case .Flat: bg = hot ? CARD_HOT : {}
	case .Danger: bg, fg = hot ? hex(0xf0616a, 0.35) : hex(0xf0616a, 0.18), hex(0xffa3a8)
	}
	old := ui.alpha
	if !on do ui.alpha *= 0.38
	box(r, held ? fade(bg, 0.8) : bg, 8)
	if focus do frame(r, FOCUS, 8, 2)
	x, y := r.x + r.w / 2, r.y + r.h / 2
	if label == "" do draw_icon(icon, {x - 8, y - 8, 16, 16}, fg)
	else {
		pad: f32 = icon == .None ? 0 : 22
		w := min(width(label, 13, true), r.w - pad - 12)
		x -= (w + pad) / 2
		if icon != .None do draw_icon(icon, {x, y - 7, 14, 14}, fg)
		text(label, x + pad, y, fg, 13, true, w)
	}
	ui.alpha = old
	if hot do ui.cursor = .POINTER
	if tip != "" {
		if inside(r, ui.mouse) && alive() do ui.tip, ui.tip_at = tip, r
		if ui.record do append(&ui.seen, Seen{strings.concatenate({"[", tip, "]"}), r, ui.layer})
	}
	return on && (clicked(r) || focus && (key(sdl.K_RETURN) || key(sdl.K_SPACE)))
}

toggle :: proc(r: Rect, value: bool, on := true, name := "", loc := #caller_location) -> bool {
	i := id(name, loc)
	focus := on && focusable(i, r)
	t := Rect{r.x + r.w - 44, r.y + r.h / 2 - 11, 40, 22}
	old := ui.alpha
	if !on do ui.alpha *= 0.4
	box(t, value ? GOOD : hex(0xffffff, 0.18), 11)
	dot({value ? t.x + 29 : t.x + 11, t.y + 11}, 8, hex(0xffffff))
	if focus do frame({t.x - 3, t.y - 3, t.w + 6, t.h + 6}, FOCUS, 14, 2)
	ui.alpha = old
	if on && hovered(r) do ui.cursor = .POINTER
	return on && (clicked(r) || focus && (key(sdl.K_RETURN) || key(sdl.K_SPACE)))
}

// A bar to drag. Returns the new value, and whether the mouse was let go with it.
slider :: proc(r: Rect, value: f32, name := "", loc := #caller_location) -> (v: f32, moving, done: bool) {
	i := id(name, loc)
	focus := focusable(i, r)
	v = value
	if hovered(r) {
		ui.cursor = .POINTER
		if ui.pressed do ui.active = i
	}
	if ui.active == i {
		v = clamp((ui.mouse.x - r.x - 7) / (r.w - 14), 0, 1)
		moving, done = true, ui.released
	}
	y := r.y + r.h / 2
	box({r.x, y - 2.5, r.w, 5}, hex(0xffffff, 0.16), 2.5)
	x := r.x + 7 + v * (r.w - 14)
	box({r.x, y - 2.5, x - r.x, 5}, ACCENT, 2.5)
	dot({x, y}, 7, FG)
	if focus {
		frame({x - 10, y - 10, 20, 20}, FOCUS, 10, 2)
		step: f32 = 0
		if key(sdl.K_LEFT) do step = -0.01
		if key(sdl.K_RIGHT) do step = 0.01
		if step != 0 do return clamp(v + step, 0, 1), true, true
	}
	return
}

@(private)
draw_tip :: proc() {
	now := sdl.GetTicks()
	if ui.tip != ui.tip_last do ui.tip_since, ui.tip_last = now, ui.tip // strings given by the program itself
	if ui.tip == "" || ui.down || now - ui.tip_since < 450 do return
	ui.clip, ui.alpha = {0, 0, ui.size.x, ui.size.y}, 1
	w := min(width(ui.tip, 12) + 20, 320)
	h := paragraph(ui.tip, 0, 0, w - 18, FG, 12, draw = false) + 12
	x := clamp(ui.tip_at.x + ui.tip_at.w / 2 - w / 2, 6, ui.size.x - w - 6)
	y := ui.tip_at.y + ui.tip_at.h + 6
	if y + h > ui.size.y - 4 do y = ui.tip_at.y - h - 6
	box({x, y + 2, w, h}, hex(0, 0.4), 8, 6)
	box({x, y, w, h}, hex(0x0c0c18), 7)
	frame({x, y, w, h}, EDGE, 7)
	paragraph(ui.tip, x + 10, y + 6, w - 18, FG, 12)
}

tip_waiting :: proc() -> bool {return ui.tip != "" && sdl.GetTicks() - ui.tip_since < 460}

// ---------------------------------------------------------------- lists to choose from
Combo :: struct {
	id, chosen: Id, // open now; chosen from in the last frame
	at:         Rect,
	names:      []string,
	current:    int,
	result:     int,
	scroll:     Scroll,
	fresh:      bool,
}

// Shows the current choice. The list itself is drawn above everything at the end of the frame.
combo :: proc(r: Rect, names: []string, current: int, on := true, name := "", loc := #caller_location) -> (choice: int, changed: bool) {
	i := id(name, loc)
	focus := on && focusable(i, r)
	hot := on && hovered(r)
	old := ui.alpha
	if !on do ui.alpha *= 0.45
	box(r, FIELD, 7)
	frame(r, ui.combo.id == i ? ACCENT : focus ? FOCUS : hot ? hex(0xffffff, 0.25) : EDGE, 7, focus ? 2 : 1)
	if current >= 0 && current < len(names) do text(names[current], r.x + 10, r.y + r.h / 2, FG, 13, w = r.w - 34)
	draw_icon(.Down, {r.x + r.w - 22, r.y + r.h / 2 - 6, 12, 12}, DIM)
	ui.alpha = old
	if ui.combo.id == i do ui.combo.names, ui.combo.at = slice.clone(names, context.temp_allocator), r
	else if on && (clicked(r) || focus && (key(sdl.K_RETURN) || key(sdl.K_SPACE) || key(sdl.K_DOWN))) {
		ui.combo = {id = i, at = r, names = slice.clone(names, context.temp_allocator), current = current, fresh = true}
	}
	if hot do ui.cursor = .POINTER
	if ui.combo.chosen == i {
		ui.combo.chosen = 0
		return ui.combo.result, ui.combo.result != current
	}
	return current, false
}

@(private)
draw_combo :: proc() {
	m := &ui.combo
	if m.id == 0 || m.names == nil {
		m.id = 0
		return
	}
	ui.clip, ui.alpha = {0, 0, ui.size.x, ui.size.y}, 1
	H :: 30
	w := m.at.w
	for n in m.names do w = max(w, min(width(n, 13) + 44, 460))
	h := min(f32(len(m.names)) * H + 10, 320)
	r := Rect{min(m.at.x, ui.size.x - w - 6), m.at.y + m.at.h + 4, w, h}
	if r.y + h > ui.size.y - 6 do r.y = max(6, m.at.y - h - 4)
	box({r.x, r.y + 4, w, h}, hex(0, 0.45), 12, 12)
	box(r, hex(0x26264a), 10)
	frame(r, hex(0xffffff, 0.16), 10)
	was := m.id
	m.id = 0 // so the list itself can react
	ui.layer = ui.top
	id_ := was
	if key(sdl.K_UP) do m.current = max(0, m.current - 1)
	if key(sdl.K_DOWN) do m.current = min(len(m.names) - 1, m.current + 1)
	pick := -1
	if key(sdl.K_RETURN) || key(sdl.K_SPACE) do pick = m.current
	closing := key(sdl.K_ESCAPE)
	if m.fresh do m.scroll.y = max(0, f32(m.current) * H - h / 2)
	y := scroll_begin(&m.scroll, shrink(r, 5))
	for n, i in m.names {
		q := Rect{r.x + 5, y + f32(i) * H, w - 10, H}
		hot := hovered(q)
		if hot || i == m.current do box(shrink(q, 1), hot ? hex(0xffffff, 0.14) : hex(0xffffff, 0.07), 6)
		if i == m.current do draw_icon(.Check, {q.x + 8, q.y + 9, 12, 12}, ACCENT)
		text(n, q.x + 28, q.y + H / 2, FG, 13, w = q.w - 36)
		if clicked(q) && !m.fresh do pick = i
	}
	scroll_end(&m.scroll, y + f32(len(m.names)) * H)
	if ui.pressed && !inside(r, ui.mouse) && !m.fresh do closing = true
	if pick >= 0 do m.chosen, m.result = was, pick
	else if !closing do m.id = id_
	if m.id == 0 {
		ui.again = max(ui.again, 2)
		ui.pressed = false
	}
	m.names, m.fresh = nil, false
}

// ---------------------------------------------------------------- scrolling
Scroll :: struct {
	y, tall: f32, // position and height of the content
	r, old:  Rect,
	to:      f32,
	bar:     bool,
}

// Returns the y at which the content starts.
scroll_begin :: proc(s: ^Scroll, r: Rect) -> f32 {
	if hovered(r) && ui.wheel != 0 {
		s.y -= ui.wheel * 60
		ui.wheel = 0
	}
	s.y = clamp(s.y, 0, max(0, s.tall - r.h))
	s.r = r
	s.old = clip(r)
	return r.y - math.round(s.y)
}

// bottom: where the content ended
scroll_end :: proc(s: ^Scroll, bottom: f32) {
	s.tall = bottom - (s.r.y - math.round(s.y))
	if ui.reveal != 0 && ui.reveal_at.w > 0 && ui.reveal_at.x >= s.r.x && ui.reveal_at.x < s.r.x + s.r.w && ui.layer == ui.top {
		a := ui.reveal_at
		if a.y < s.r.y do s.y += a.y - s.r.y - 20
		else if a.y + a.h > s.r.y + s.r.h do s.y += a.y + a.h - s.r.y - s.r.h + 20
		ui.reveal, ui.reveal_at = 0, {}
	}
	if s.tall > s.r.h + 1 {
		h := max(30, s.r.h * s.r.h / s.tall)
		room := s.r.h - h
		q := Rect{s.r.x + s.r.w - 7, s.r.y + room * clamp(s.y / (s.tall - s.r.h), 0, 1), 5, h}
		track := Rect{s.r.x + s.r.w - 11, s.r.y, 11, s.r.h}
		hot := hovered(track)
		if hot && ui.pressed && ui.active == 0 {
			s.bar = true
			ui.active = Id(1)
		}
		if !ui.down do s.bar = false
		if s.bar do s.y = clamp((ui.mouse.y - s.r.y - h / 2) / room, 0, 1) * (s.tall - s.r.h)
		box(q, hex(0xffffff, hot || s.bar ? 0.4 : 0.18), 2.5)
	}
	ui.clip = s.old
}

// ---------------------------------------------------------------- a column of rows, for panels and windows
Col :: struct {
	x, y, w: f32,
}

heading :: proc(c: ^Col, title: string, desc := "") {
	if title != "" {
		text(title, c.x, c.y + 10, FG, 14, true, c.w)
		c.y += 24
	}
	if desc != "" do c.y += paragraph(desc, c.x, c.y, c.w, DIM, 12) + 4
	c.y += 2
}

gap :: proc(c: ^Col, h: f32 = 14) {c.y += h}

// A card with a title and a smaller text, and room for something on the right. Returns that room.
row :: proc(c: ^Col, title: string, sub := "", right: f32 = 0, icon := Icon.None, tint := FG, hot := false) -> Rect {
	x := c.x + 12 + (icon != .None ? 28 : 0)
	w := c.x + c.w - x - 12 - (right > 0 ? right + 8 : 0)
	a := paragraph(title, x, 0, w, FG, 13, draw = false)
	b := paragraph(sub, x, 0, w, DIM, 11.5, draw = false)
	h := max(a + b + (sub != "" ? 18 : 16), right > 0 ? 46 : 0)
	r := Rect{c.x, c.y, c.w, h}
	lit := hot && hovered(r)
	box(r, lit ? CARD_HOT : CARD, 9)
	if lit do ui.cursor = .POINTER
	if icon != .None do draw_icon(icon, {c.x + 13, c.y + h / 2 - 8, 16, 16}, tint)
	y := c.y + (h - a - b) / 2
	paragraph(title, x, y, w, FG, 13)
	paragraph(sub, x, y + a, w, DIM, 11.5)
	c.y += h + 6
	return hot ? r : {c.x + c.w - right - 8, r.y + (h - 32) / 2, right, 32}
}

row_button :: proc(c: ^Col, title, sub, label: string, icon := Icon.None, tip := "", on := true, loc := #caller_location) -> bool {
	w := button_width(label, icon)
	return button(row(c, title, sub, w), label, icon, .Flat if label == "" else .Normal, tip, on, title, loc)
}

// A row that is a button as a whole.
row_link :: proc(c: ^Col, title, sub: string, icon: Icon, loc := #caller_location) -> bool {
	i := id(title, loc)
	r := row(c, title, sub, 0, icon, ACCENT, true)
	focus := focusable(i, r)
	if focus do frame(r, FOCUS, 9, 2)
	return clicked(r) || focus && key(sdl.K_RETURN)
}

row_switch :: proc(c: ^Col, title, sub: string, value: ^bool, on := true, loc := #caller_location) -> bool {
	top := c.y
	row(c, title, sub, 44)
	r := Rect{c.x, top, c.w - 8, c.y - top - 6} // the whole row reacts
	if ui.record do append(&ui.seen, Seen{strings.concatenate({"<", title, value^ ? ":on>" : ":off>"}), r, ui.layer})
	if !toggle(r, value^, on, title, loc) do return false
	value^ = !value^
	return true
}

row_combo :: proc(c: ^Col, title: string, names: []string, current: int, sub := "", on := true, loc := #caller_location) -> (int, bool) {
	a := paragraph(sub, 0, 0, c.w - 24, DIM, 11.5, draw = false)
	r := Rect{c.x, c.y, c.w, 64 + a}
	box(r, CARD, 9)
	text(title, r.x + 12, r.y + 15, DIM, 12, w = r.w - 24)
	paragraph(sub, r.x + 12, r.y + 25, r.w - 24, DIM, 11.5)
	c.y += r.h + 6
	return combo({r.x + 8, r.y + 27 + a, r.w - 16, 30}, names, current, on, title, loc)
}

row_field :: proc(c: ^Col, title: string, value: ^string, name := "", loc := #caller_location) -> (changed, entered: bool) {
	r := Rect{c.x, c.y, c.w, 64}
	box(r, CARD, 9)
	text(title, r.x + 12, r.y + 15, DIM, 12, w = r.w - 24)
	c.y += r.h + 6
	return field({r.x + 8, r.y + 27, r.w - 16, 30}, value, name != "" ? name : title, loc = loc)
}

row_number :: proc(c: ^Col, title, sub: string, value: ^f64, low, high, step: f64, extra: f32 = 0, loc := #caller_location) -> Rect {
	r := row(c, title, sub, 124 + extra)
	if button({r.x, r.y, 32, 32}, "", .Minus, name = strings.concatenate({title, "-"}, context.temp_allocator), tip = "Less", loc = loc) do value^ = max(low, value^ - step)
	number_field({r.x + 36, r.y, 52, 32}, value, low, high, title, loc)
	if button({r.x + 92, r.y, 32, 32}, "", .Plus, name = strings.concatenate({title, "+"}, context.temp_allocator), tip = "More", loc = loc) do value^ = min(high, value^ + step)
	return {r.x + 132, r.y, extra - 8, 32}
}

// A small button that opens a list of things to do.
combo_button :: proc(r: Rect, names: []string, tip: string, loc := #caller_location) -> (choice: int, chosen: bool) {
	i := id(tip, loc)
	if ui.combo.id == i do ui.combo.names, ui.combo.at = slice.clone(names, context.temp_allocator), r
	if button(r, "", .Down, .Normal, tip, loc = loc) && ui.combo.id == 0 do ui.combo = {id = i, at = r, names = slice.clone(names, context.temp_allocator), current = -1, fresh = true}
	if ui.combo.chosen == i {
		ui.combo.chosen = 0
		return ui.combo.result, true
	}
	return
}

// A button with a label that opens a list of things to do.
menu_button :: proc(r: Rect, label: string, icon: Icon, names: []string, on := true, loc := #caller_location) -> (choice: int, chosen: bool) {
	i := id(label, loc)
	wide := r // the list is as wide as its longest line
	for n in names do wide.w = max(wide.w, width(n, 13.5) + 64)
	if ui.combo.id == i do ui.combo.names, ui.combo.at = slice.clone(names, context.temp_allocator), wide
	if button(r, label, icon, on = on, loc = loc) && ui.combo.id == 0 do ui.combo = {id = i, at = wide, names = slice.clone(names, context.temp_allocator), current = -1, fresh = true}
	if ui.combo.chosen == i {
		ui.combo.chosen = 0
		return ui.combo.result, true
	}
	return
}

// A card that is chosen or not, with a word at the right if wanted.
choice :: proc(r: Rect, title, sub: string, on: bool, right := "", tint := DIM, loc := #caller_location) -> bool {
	hot := hovered(r)
	k := id(title, loc)
	focus := focusable(k, r)
	box(r, on ? mix(CARD, ACCENT, 0.16) : hot ? CARD_HOT : CARD, 9)
	if on || focus do frame(r, on ? ACCENT : FOCUS, 9, 2)
	if hot do ui.cursor = .POINTER
	more := right != "" ? width(right, 12, true) + 12 : 0
	h := paragraph(sub, 0, 0, r.w - 28 - more, DIM, 12, draw = false)
	y := r.y + (r.h - h - 20) / 2
	text(title, r.x + 14, y + 9 + (h == 0 ? 1 : 0), FG, 13.5, true, r.w - 28 - more)
	paragraph(sub, r.x + 14, y + 20, r.w - 28 - more, DIM, 12)
	if right != "" do text(right, r.x + r.w - more - 2, r.y + r.h / 2, tint, 12, true, more - 12, .Right)
	return clicked(r) || focus && (key(sdl.K_RETURN) || key(sdl.K_SPACE))
}

row_choice :: proc(c: ^Col, title, sub: string, on: bool, right := "", tint := DIM, loc := #caller_location) -> bool {
	more := right != "" ? width(right, 12, true) + 12 : 0
	h := paragraph(sub, 0, 0, c.w - 28 - more, DIM, 12, draw = false) + (sub != "" ? 36 : 38)
	c.y += h + 6
	return choice({c.x, c.y - h - 6, c.w, h}, title, sub, on, right, tint, loc)
}

// Progress from 0 to 1.
bar :: proc(r: Rect, share: f32, col := ACCENT) {
	box(r, hex(0xffffff, 0.14), r.h / 2)
	if share > 0 do box({r.x, r.y, max(r.h, r.w * clamp(share, 0, 1)), r.h}, col, r.h / 2)
}
