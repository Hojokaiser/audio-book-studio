package main

// "--script file" plays the user, for the tests: it clicks on what is written on the screen, types, and checks
// what appears. One command per line.

import "core/model"
import "core/parts"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "kit"
import sdl "vendor:sdl3"

@(private = "file")
Step :: struct {
	do_, text: string,
	line:      int,
	move:      kit.Vec,
}
@(private = "file")
steps: [dynamic]Step
@(private = "file")
at: int
@(private = "file")
since: u64
@(private = "file")
shot: string
@(private = "file")
settle: int
@(private = "file")
bad: int

@(private = "file")
script_name: string

script_load :: proc(path: string) -> bool {
	if path == "" do return true
	script_name = path
	d, err := os.read_entire_file(path, context.allocator)
	if err != nil {
		fmt.eprintln("cannot read", path)
		return false
	}
	n := 0
	text := string(d)
	for l in strings.split_lines_iterator(&text) {
		n += 1
		s := strings.trim_space(l)
		if s == "" || s[0] == '#' do continue
		i := strings.index_byte(s, ' ')
		do_, rest := i < 0 ? s : s[:i], i < 0 ? "" : strings.trim_space(s[i:])
		add :: proc(n: int, do_, text: string, move: kit.Vec = {}) {append(&steps, Step{do_, text, n, move})}
		switch do_ {
		case "click", "dclick":
			add(n, "move", rest)
			add(n, do_ == "click" ? "press" : "press2", "")
			add(n, "release", "")
		case "drag": // drag A -> B +10,20
			j := strings.index(rest, " -> ")
			to, off := rest[j + 4:], kit.Vec{}
			if k := strings.last_index(to, " +"); k >= 0 {
				xy := strings.split(to[k + 2:], ",")
				x, _ := strconv.parse_f64(xy[0])
				y, _ := strconv.parse_f64(xy[1])
				off, to = {f32(x), f32(y)}, to[:k]
			}
			add(n, "move", rest[:j])
			add(n, "press", "")
			add(n, "nudge", "")
			add(n, "move", to, off)
			add(n, "idle", "")
			add(n, "release", "")
		case: add(n, do_, rest)
		}
	}
	return true
}

@(private = "file")
fail :: proc(s: Step, why: string) {
	fmt.printfln("FAIL line %d: %s %s: %s", s.line, s.do_, s.text, why)
	bad += 1
	if s.do_ == "expect" || s.do_ == "absent" do return
	shot = strings.concatenate({script_name, "-fail.bmp"})
	steps = {}
}

// Where this text is on the screen. "#2 text" means the second one.
@(private = "file")
look_for :: proc(text: string) -> (r: kit.Rect, ok: bool) {
	want, n := text, 1
	if len(want) > 3 && want[0] == '#' && want[2] == ' ' do want, n = want[3:], int(want[1] - '0')
	for exact in ([]bool{true, false}) {
		k := n
		for s in kit.ui.seen {
			if s.layer != kit.ui.top || s.r.w <= 0 || s.r.h <= 0 do continue
			if exact ? s.text == want : strings.contains(s.text, want) {
				k -= 1
				if k == 0 do return s.r, true
			}
		}
	}
	return
}

// Before the frame: act.
script_step :: proc() {
	u := kit.ui
	if settle > 0 {
		settle -= 1
		return
	}
	if at >= len(steps) {
		if shot == "" {
			fmt.println(bad == 0 ? "SCRIPT OK" : "SCRIPT FAILED")
			if bad == 0 do app.quit = true // closes like for a user
			else {
				player_stop()
				parts.started()
				os.exit(1)
			}
		}
		return
	}
	s := steps[at]
	if since == 0 do since = sdl.GetTicks()
	more, _ := strconv.parse_int(os.get_env("ABS_PATIENCE", context.temp_allocator)) // 3: a busy computer gets three times as long
	waited := (sdl.GetTicks() - since) / u64(max(more, 1))
	late := waited > 40000
	next := true
	switch s.do_ {
	case "move":
		xy := strings.split(s.text, ",", context.temp_allocator)
		x, ok := strconv.parse_f64(xy[0])
		if ok && len(xy) == 2 {
			y, _ := strconv.parse_f64(xy[1])
			u.mouse = {f32(x), f32(y)}
		} else if r, found := look_for(s.text); found do u.mouse = kit.Vec{r.x + min(r.w / 2, 60), r.y + r.h / 2} + s.move
		else if waited > 3000 do fail(s, "not on the screen")
		else do next = false
		if next do settle = 1
	case "nudge": u.mouse += {4, 8}
	case "idle": settle = 2
	case "press": kit.press(1)
	case "press2": kit.press(2)
	case "release":
		u.down, u.released = false, true
		settle = 2
	case "wheel":
		v, _ := strconv.parse_f64(s.text)
		u.wheel = f32(v)
		settle = 2
	case "type":
		strings.write_string(&u.typed, s.text)
		settle = 2
	case "key":
		p: kit.Press
		for w in strings.split(s.text, "+", context.temp_allocator) do switch w {
		case "ctrl": p.ctrl = true
		case "shift": p.shift = true
		case "alt": p.alt = true
		case: p.key = sdl.GetKeyFromName(strings.clone_to_cstring(w, context.temp_allocator))
		}
		append(&u.keys, p)
		settle = 2
	case "wait":
		busy := len(app.jobs) > 0
		if s.text != "" {
			_, found := look_for(s.text)
			busy = !found
		}
		next = !busy
		if busy && late do fail(s, "took too long")
	case "sleep":
		v, _ := strconv.parse_int(s.text)
		next = waited > u64(v)
	case "expect": if _, found := look_for(s.text); !found {
		if waited < 2500 do next = false
		else do fail(s, "not on the screen")
	}
	case "absent": if _, found := look_for(s.text); found do fail(s, "is on the screen")
	case "answer": answer_next(s.text)
	case "close": quit()
	case "look": look_for_updates(true) // as at the start
	case "load": load(strings.split(s.text, "|"))
	case "shot": shot = s.text
	case "size":
		xy := strings.split(s.text, "x", context.temp_allocator)
		w, _ := strconv.parse_int(xy[0])
		h, _ := strconv.parse_int(xy[1])
		_ = sdl.SetWindowSize(u.window, i32(w), i32(h))
		settle = 3
	case "project": _ = os.write_entire_file(s.text, model.to_json(&app.p, true, context.temp_allocator))
	case "echo": fmt.println(s.text)
	case: fail(s, "unknown command")
	}
	if next do at, since = at + 1, 0
}

// After the frame: take the picture.
script_after :: proc() {
	if shot == "" do return
	p := sdl.RenderReadPixels(kit.ui.renderer, nil)
	_ = sdl.SaveBMP(p, strings.clone_to_cstring(shot, context.temp_allocator))
	sdl.DestroySurface(p)
	shot = ""
}
