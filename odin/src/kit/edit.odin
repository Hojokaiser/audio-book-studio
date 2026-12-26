package kit

// Text boxes with one or many lines.

import "base:runtime"
import "core:fmt"
import "core:strconv"
import "core:strings"
import "core:unicode"
import "core:unicode/utf8"
import sdl "vendor:sdl3"

@(private)
Edit :: struct {
	id:            Id,
	caret, anchor: int,
	x:             f32, // sideways scroll of a single line
	goal:          f32, // column kept while moving up and down
	undo:          [dynamic]string, // used in windows of their own; elsewhere the program undoes
	scroll:        map[Id]Scroll,
}

LOCAL_UNDO := true

focus_text :: proc(i: Id, s: string, all := true) {
	ui.focus, ui.edit.id = i, i
	ui.edit.caret, ui.edit.anchor, ui.edit.x, ui.edit.goal = len(s), all ? 0 : len(s), 0, -1
	for u in ui.edit.undo do delete(u)
	clear(&ui.edit.undo)
}

field :: proc(r: Rect, value: ^string, name := "", start := false, size: f32 = 13.5, loc := #caller_location) -> (changed, entered: bool) {
	return edit_box(id(name, loc), r, value, false, start, size)
}

area :: proc(r: Rect, value: ^string, wrapped: bool, name := "", start := false, loc := #caller_location) -> bool {
	changed, _ := edit_box(id(name, loc), r, value, true, start, 13.5, wrapped)
	return changed
}

number_field :: proc(r: Rect, value: ^f64, low, high: f64, name: string, loc: runtime.Source_Code_Location) {
	i := id(name, loc)
	@(static) typed: string
	@(static) typed_for: Id
	s := fmt.tprintf("%v", value^)
	if typed_for == i && ui.focus == i do s = typed
	changed, _ := edit_box(i, r, &s, false, false, 13.5)
	if changed {
		delete(typed)
		typed, typed_for = strings.clone(s), i
		if v, ok := strconv.parse_f64(s); ok do value^ = clamp(v, low, high)
	}
	if ui.focus != i && typed_for == i do typed_for = 0
}

@(private)
word_at :: proc(r: rune) -> bool {return unicode.is_letter(r) || unicode.is_digit(r) || r == '_' || r == '\''}

@(private)
step :: proc(s: string, at, dir: int, word: bool) -> int {
	i, seen := at, false
	for {
		r: rune
		n: int
		if dir > 0 {
			if i >= len(s) do return i
			r, n = utf8.decode_rune(s[i:])
		} else {
			if i <= 0 do return i
			r, n = utf8.decode_last_rune(s[:i])
		}
		if word {
			if !word_at(r) && seen do return i
			if word_at(r) do seen = true
		}
		i += dir * n
		if !word do return i
	}
}

@(private)
edit_box :: proc(i: Id, r: Rect, value: ^string, many, start: bool, size: f32, wrapped := false) -> (changed, entered: bool) {
	e := &ui.edit
	focus := focusable(i, r)
	if start && ui.focus != i {
		focus_text(i, value^)
		ui.focus_taken, focus = true, true
	}
	if focus && e.id != i do focus_text(i, value^)
	box(r, FIELD, 7)
	frame(r, focus ? ACCENT : hovered(r) ? hex(0xffffff, 0.25) : EDGE, 7, focus ? 1.5 : 1)
	if hovered(r) do ui.cursor = .TEXT
	pad: f32 = 10
	in_ := Rect{r.x + pad, r.y + (many ? 8 : 0), r.w - 2 * pad, r.h - (many ? 16 : 0)}
	line_h := size * LINE
	e.caret, e.anchor = focus ? min(e.caret, len(value)) : e.caret, focus ? min(e.anchor, len(value)) : e.anchor

	scroll: Scroll
	if many do scroll = e.scroll[i]
	old := clip({r.x + 3, r.y + 1, r.w - 6, r.h - 2})
	defer ui.clip = old
	top := in_.y
	if many do top = scroll_begin(&scroll, {r.x + 3, r.y + 4, r.w - 6, r.h - 8}) + 4
	wide := wrapped ? in_.w - 8 : 0
	lines := wrap(value^, wide, size)
	x0 := in_.x - (focus && !many ? e.x : 0)

	at_point :: proc(s: string, lines: []Span, p, origin: Vec, line_h, size: f32) -> int {
		l := lines[clamp(int((p.y - origin.y) / line_h), 0, len(lines) - 1)]
		return at_x(s, l, p.x - origin.x, size)
	}
	at_x :: proc(s: string, l: Span, x, size: f32) -> int {
		pos: f32
		for c, k in s[l.a:l.b] {
			w := width(s[l.a + k:][:utf8.rune_size(c)], size)
			if x < pos + w / 2 do return l.a + k
			pos += w
		}
		if l.b > l.a && s[l.b - 1] == ' ' && l.b < len(s) && s[l.b] != '\n' do return l.b - 1 // a wrapped line ends before its blank
		return l.b
	}
	line_of :: proc(lines: []Span, at: int) -> int {
		for l, k in lines do if at <= l.b && (at < l.b || k + 1 == len(lines) || lines[k + 1].a > at) do return k
		return len(lines) - 1
	}

	if hovered(r) && ui.pressed && ui.active == 0 && !(many && ui.mouse.x > r.x + r.w - 14) {
		if ui.focus != i do focus_text(i, value^, false)
		focus, ui.focus_taken, ui.active = true, true, i
		k := at_point(value^, lines, ui.mouse, {x0, many ? top : r.y - 1e6}, line_h, size)
		if !many do k = at_x(value^, lines[0], ui.mouse.x - x0, size)
		e.caret = k
		if !ui.shift do e.anchor = k
		if ui.clicks == 2 do e.anchor, e.caret = step(value^, step(value^, k, 1, false), -1, true), step(value^, k, 1, true)
		if ui.clicks > 2 do e.anchor, e.caret = lines[line_of(lines, k)].a, lines[line_of(lines, k)].b
		e.goal = -1
	} else if ui.active == i && ui.down && ui.clicks < 2 {
		e.caret = many ? at_point(value^, lines, ui.mouse, {x0, top}, line_h, size) : at_x(value^, lines[0], ui.mouse.x - x0, size)
	} else if hovered(r) && ui.pressed do ui.focus_taken = true

	moved := false
	if focus {
		ui.typing = true
		insert :: proc(value: ^string, e: ^Edit, s: string) {
			a, b := min(e.caret, e.anchor), max(e.caret, e.anchor)
			if a == b && s == "" do return
			append(&e.undo, strings.clone(value^))
			value^ = strings.concatenate({value[:a], s, value[b:]})
			e.caret = a + len(s)
			e.anchor = e.caret
			e.goal = -1
		}
		clean :: proc(s: string, many: bool) -> string {
			t, _ := strings.remove_all(s, "\r", context.temp_allocator)
			if !many do t, _ = strings.replace_all(strings.trim_right(t, "\n"), "\n", " ", context.temp_allocator)
			return t
		}
		if t := strings.to_string(ui.typed); t != "" {
			insert(value, e, t)
			strings.builder_reset(&ui.typed)
			changed = true
		}
		for k := 0; k < len(ui.keys); {
			p := ui.keys[k]
			a, b := min(e.caret, e.anchor), max(e.caret, e.anchor)
			ls := wrap(value^, wide, size)
			used, go := true, -1
			switch p.key {
			case sdl.K_LEFT: go = a != b && !p.shift ? a : step(value^, e.caret, -1, p.ctrl)
			case sdl.K_RIGHT: go = a != b && !p.shift ? b : step(value^, e.caret, 1, p.ctrl)
			case sdl.K_HOME: go = p.ctrl ? 0 : ls[line_of(ls, e.caret)].a
			case sdl.K_END: go = p.ctrl ? len(value) : ls[line_of(ls, e.caret)].b
			case sdl.K_UP, sdl.K_DOWN, sdl.K_PAGEUP, sdl.K_PAGEDOWN:
				if !many || p.alt {
					used = false
					break
				}
				n := line_of(ls, e.caret)
				if e.goal < 0 do e.goal = width(value[ls[n].a:e.caret], size)
				by := p.key == sdl.K_UP || p.key == sdl.K_PAGEUP ? -1 : 1
				if p.key == sdl.K_PAGEUP || p.key == sdl.K_PAGEDOWN do by *= int(r.h / line_h)
				keep := e.goal
				e.caret = n + by < 0 ? 0 : n + by >= len(ls) ? len(value) : at_x(value^, ls[n + by], e.goal, size)
				if !p.shift do e.anchor = e.caret
				e.goal = keep
				moved = true
			case sdl.K_BACKSPACE, sdl.K_DELETE:
				if a == b do e.anchor = step(value^, e.caret, p.key == sdl.K_DELETE ? 1 : -1, p.ctrl)
				if e.anchor != e.caret {
					insert(value, e, "")
					changed = true
				}
			case sdl.K_RETURN, sdl.K_KP_ENTER:
				if many {
					insert(value, e, "\n")
					changed = true
				} else do entered = true
			case sdl.K_A: if p.ctrl do e.anchor, e.caret = 0, len(value)
			case sdl.K_C, sdl.K_X: if p.ctrl && a != b {
				_ = sdl.SetClipboardText(strings.clone_to_cstring(value[a:b], context.temp_allocator))
				if p.key == sdl.K_X {
					insert(value, e, "")
					changed = true
				}
			}
			case sdl.K_V: if p.ctrl {
				t := sdl.GetClipboardText()
				if s := clean(string(cstring(t)), many); s != "" {
					insert(value, e, s)
					changed = true
				}
				sdl.free(t)
			}
			case sdl.K_Z:
				used = p.ctrl && ui.layer > 0
				if used && len(e.undo) > 0 {
					value^ = pop(&e.undo)
					e.caret = len(value)
					e.anchor, changed = e.caret, true
				}
			case: used = false
			}
			if go >= 0 {
				e.caret = go
				if !p.shift do e.anchor = go
				e.goal, moved = -1, true
			}
			plain := !p.ctrl && !p.alt && p.key < 0x4000_0000 && p.key != sdl.K_ESCAPE && p.key != sdl.K_TAB
			if used || plain do ordered_remove(&ui.keys, k) // letters must not reach the shortcuts of the program
			else do k += 1
		}
		if changed do lines = wrap(value^, wide, size)
	}

	base := many ? top : r.y + r.h / 2 - line_h / 2
	n := focus ? line_of(lines, e.caret) : 0
	cx: f32
	if focus {
		cx = width(value[lines[n].a:max(lines[n].a, e.caret)], size)
		if !many {
			if cx - e.x > in_.w do e.x = cx - in_.w
			if cx < e.x do e.x = cx
			x0 = in_.x - e.x
		}
	}
	for l, k in lines {
		y := base + f32(k) * line_h
		if y > r.y + r.h || y + line_h < r.y do continue
		if focus {
			a, b := max(min(e.caret, e.anchor), l.a), min(max(e.caret, e.anchor), l.b)
			if a < b do box({x0 + width(value[l.a:a], size), y, width(value[a:b], size), line_h}, hex(0x5b6cff, 0.55), 2)
		}
		text(value[l.a:l.b], x0, y + line_h / 2, FG, size)
	}
	if focus {
		y := base + f32(n) * line_h
		if ui.composing != "" { // what an input method is still putting together
			w := width(ui.composing, size)
			box({x0 + cx, y, w, line_h}, CARD_HOT)
			text(ui.composing, x0 + cx, y + line_h / 2, ACCENT, size)
			cx += w
		}
		box({x0 + cx - 0.75, y + 1, 1.5, line_h - 2}, ACCENT)
		q := sdl.Rect{i32(x0 + cx), i32(y), 2, i32(line_h)}
		_ = sdl.SetTextInputArea(ui.window, &q, 0)
		if many && (changed || moved) {
			if y < r.y + 6 do scroll.y -= r.y + 6 - y
			if y + line_h > r.y + r.h - 6 do scroll.y += y + line_h - r.y - r.h + 6
			ui.again = max(ui.again, 1)
		}
	}
	if many {
		keep := scroll.y
		scroll_end(&scroll, base + f32(len(lines)) * line_h + 4)
		scroll.y = scroll.bar ? scroll.y : keep
		e.scroll[i] = scroll
	}
	return
}
