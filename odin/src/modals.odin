package main

// Windows above the main one, short messages, and work in the background.

import "base:runtime"
import "core/model"
import "core/run"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "core:sync"
import "core:thread"
import "kit"
import sdl "vendor:sdl3"

open_modal :: proc(draw: proc()) {
	append(&app.modals, draw)
	kit.ui.focus = 0
	kit.ui.again = max(kit.ui.again, 2)
}

close_modal :: proc(draw: proc()) {
	#reverse for m, i in app.modals do if m == draw {
		ordered_remove(&app.modals, i)
		kit.ui.focus = 0
		kit.ui.again = max(kit.ui.again, 2)
		return
	}
}

draw_modals :: proc() {
	for i := 0; i < len(app.modals); i += 1 {
		kit.begin_layer(i + 1)
		m := app.modals[i]
		m()
	}
}

// The frame of a window in the middle. Returns the room inside, and whether the user closed it.
window :: proc(title: string, w, h: f32, closable := true, back := false) -> (r: kit.Rect, closed: bool) {
	s := kit.ui.size
	kit.box({0, 0, s.x, s.y}, kit.hex(0x05050c, 0.55))
	w, h := min(w, s.x - 32), min(h, s.y - 32)
	r = {(s.x - w) / 2, (s.y - h) / 2, w, h}
	kit.box({r.x, r.y + 8, w, h}, kit.hex(0, 0.5), 20, 22)
	kit.box(r, kit.PANEL, 14)
	kit.frame(r, kit.hex(0xffffff, 0.12), 14)
	kit.text(title, r.x + 60, r.y + 26, kit.FG, 15, true, w - 120, .Center)
	if closable {
		closed = kit.button({r.x + w - 44, r.y + 10, 32, 32}, "", .Close, .Flat, "Close (Esc)")
		if kit.alive() && kit.key(sdl.K_ESCAPE) do closed = true
	}
	return {r.x + 20, r.y + 54, w - 40, h - 74}, closed
}

// ---------------------------------------------------------------- questions and messages
Ask :: struct {
	title, body: string,
	buttons:     []string, // the last one is the main one, the first one also answers Escape
	danger:      int,
	answer:      proc(choice: int),
}
@(private = "file")
asks: [dynamic]Ask

ask :: proc(a: Ask) {
	b := a
	b.title, b.body = strings.clone(a.title), strings.clone(a.body)
	append(&asks, b)
	open_modal(draw_ask)
}

OK := []string{"OK"}
message :: proc(title, body: string) {ask({title = title, body = body, buttons = OK, danger = -1})}

@(private = "file")
draw_ask :: proc() {
	a := asks[len(asks) - 1]
	body := kit.paragraph(a.body, 0, 0, 420, kit.FG, 13.5, draw = false)
	r, _ := window(a.title, 460, min(body, 420) + 130, false)
	@(static) scroll: kit.Scroll
	v := kit.Rect{r.x, r.y, r.w, r.h - 44}
	y := kit.scroll_begin(&scroll, v)
	kit.paragraph(a.body, r.x, y, 420, kit.FG, 13.5)
	kit.scroll_end(&scroll, y + body)
	pick := -1
	x := r.x + r.w
	#reverse for b, i in a.buttons {
		w := kit.button_width(b)
		x -= w
		if kit.button({x, r.y + r.h - 32, w, 34}, b, style = i == a.danger ? .Danger : i == len(a.buttons) - 1 ? .Main : .Normal) do pick = i
		x -= 8
	}
	if kit.alive() && pick < 0 {
		if kit.key(sdl.K_ESCAPE) do pick = 0
		if kit.key(sdl.K_RETURN) do pick = len(a.buttons) - 1
	}
	if pick < 0 do return
	pop(&asks)
	close_modal(draw_ask)
	scroll = {}
	if a.answer != nil do a.answer(pick)
	delete(a.title)
	delete(a.body)
}

// ---------------------------------------------------------------- short messages at the bottom
Toast :: struct {
	text, label: string,
	act:         proc(),
	until:       u64,
}

toast :: proc(text: string, label := "", act: proc() = nil) {
	if len(app.toasts) > 2 do drop_toast(0)
	append(&app.toasts, Toast{strings.clone(text), label, act, sdl.GetTicks() + (label != "" ? 8000 : 4500)})
}

drop_toast :: proc(i: int) {
	delete(app.toasts[i].text)
	ordered_remove(&app.toasts, i)
}

@(private = "file")
covered: [dynamic]kit.Rect // where messages were drawn last

// Is the mouse on a message? Then nothing behind it may be pressed.
on_toast :: proc() -> bool {
	if len(app.toasts) > 0 do for r in covered do if kit.inside(r, kit.ui.mouse) do return true
	return false
}

draw_toasts :: proc(bottom: f32) {
	now := sdl.GetTicks()
	if on_toast() do for &t in app.toasts do t.until = max(t.until, now + 2000) // not away from under the mouse
	clear(&covered)
	#reverse for t, i in app.toasts do if t.until <= now do drop_toast(i)
	y := bottom - 14
	#reverse for t, i in app.toasts {
		more: f32 = t.label != "" ? kit.button_width(t.label) + 12 : 0
		w := min(kit.width(t.text, 13) + 36 + more, kit.ui.size.x - 40)
		x := (kit.ui.size.x - w) / 2
		y -= 42
		kit.box({x, y + 4, w, 40}, kit.hex(0, 0.4), 20, 10)
		kit.box({x, y, w, 40}, kit.hex(0x3b3b66), 20)
		append(&covered, kit.Rect{x, y, w, 40})
		kit.text(t.text, x + 18, y + 20, kit.FG, 13, w = w - 34 - more)
		if t.label != "" && kit.button({x + w - more - 2, y + 4, more - 8, 32}, t.label, name = t.text) {
			drop_toast(i)
			t.act()
			return
		}
		y -= 8
	}
}

// ---------------------------------------------------------------- work in the background
Job :: struct {
	title:           string,
	work, done:      proc(j: ^Job), // done runs in the main thread, and only without an error
	quiet:           bool, // no window
	arena:           virtual.Arena, // memory of the work, gone after done
	thread:          ^thread.Thread,
	lock:            sync.Mutex,
	share:           f64,
	text:            string,
	text_out:        string,
	stop, finished:  bool,
	err:             run.Err,
	told:            u64,
	// what goes in and comes out
	p:               model.Project,
	files:           []model.File,
	paths:           []string,
	path, book:      string,
	n, number:       int,
	x:               f64,
	flag:            bool,
	places:          [dynamic]int,
	good, bad:       []string,
	data:            rawptr,
}

// Its texts are copied, so they may be short-lived. What it needs besides is made between new_job and run_job, in job_memory.
start_job :: proc(j: Job) {run_job(new_job(j))}

job_memory :: proc(j: ^Job) -> runtime.Allocator {return virtual.arena_allocator(&j.arena)}

new_job :: proc(j: Job) -> ^Job {
	k := new(Job, heap())
	k^ = j
	context.allocator = job_memory(k)
	k.path, k.book = strings.clone(j.path), strings.clone(j.book)
	k.paths = make([]string, len(j.paths))
	for p, i in j.paths do k.paths[i] = strings.clone(p)
	return k
}

run_job :: proc(k: ^Job) {
	context.allocator = heap()
	k.text = strings.clone("Starting")
	append(&app.jobs, k)
	if !k.quiet do open_modal(draw_job)
	k.thread = thread.create_and_start_with_data(k, proc(d: rawptr) {
		defer run.leave()
		k := (^Job)(d)
		context.allocator = job_memory(k)
		k.work(k)
		k.err = strings.clone(k.err) // it may be short-lived
		sync.atomic_store(&k.finished, true)
		kit.wake()
	}, run.here())
}

progress :: proc(j: ^Job) -> run.Progress {
	return {data = j, tell = proc(d: rawptr, share: f64, text: string) -> bool {
		j := (^Job)(d)
		now := sdl.GetTicks()
		sync.guard(&j.lock)
		if now - j.told > 60 && !j.stop {
			j.told, j.share = now, clamp(share, 0, 1)
			context.allocator = heap()
			delete(j.text)
			j.text = strings.clone(text)
			kit.wake()
		}
		return !j.stop
	}}
}

// Looks for finished work. Called once in every frame.
poll_jobs :: proc() {
	for i := 0; i < len(app.jobs); {
		j := app.jobs[i]
		if !sync.atomic_load(&j.finished) {
			i += 1
			continue
		}
		thread.join(j.thread)
		thread.destroy(j.thread)
		ordered_remove(&app.jobs, i)
		if !j.quiet do close_modal(draw_job)
		context.allocator = heap()
		if j.err != "" && j.err != run.CANCELLED && !j.quiet do message(fmt.tprintf("%s did not finish", j.title), j.err)
		else if j.err == "" || j.quiet do j.done(j)
		virtual.arena_destroy(&j.arena)
		delete(j.text)
		free(j)
	}
}

// The user closes the main window. Returns true if nothing is in the way: only a question waits for its answer.
make_way :: proc() -> bool {
	#reverse for m, i in app.modals do if m != draw_ask && m != draw_job do ordered_remove(&app.modals, i)
	for len(asks) > 0 && raw_data(asks[len(asks) - 1].buttons) == raw_data(OK) {
		a := pop(&asks)
		close_modal(draw_ask)
		delete(a.title)
		delete(a.body)
	}
	return len(app.modals) == 0
}

// Stop the work the user is waiting for. Returns whether there is any.
stop_work :: proc() -> (busy: bool) {
	for j in app.jobs do if !j.quiet do j.stop, busy = true, true
	return
}

// The program ends: all work stops, and tidies up behind itself.
end_jobs :: proc() {
	for j in app.jobs do j.stop = true
	run.end_all()
	for t := sdl.GetTicks(); len(app.jobs) + len(app.later) > 0 && sdl.GetTicks() - t < 5000; {
		#reverse for j, i in app.jobs do if sync.atomic_load(&j.finished) {
			thread.join(j.thread)
			ordered_remove(&app.jobs, i)
		}
		run_later()
		sdl.Delay(10)
	}
}

@(private = "file")
draw_job :: proc() {
	for j in app.jobs do if !j.quiet {
		r, _ := window(j.title, 440, 180, false)
		sync.guard(&j.lock)
		kit.text(j.stop ? "Stopping" : j.text, r.x, r.y + 10, kit.DIM, 13, w = r.w)
		b := kit.Rect{r.x, r.y + 30, r.w, 8}
		kit.box(b, kit.hex(0xffffff, 0.14), 4)
		kit.box({b.x, b.y, max(8, b.w * f32(j.share)), 8}, kit.ACCENT, 4)
		w := kit.button_width("Cancel")
		if kit.button({r.x + r.w - w, r.y + r.h - 32, w, 34}, "Cancel", on = !j.stop) || kit.alive() && kit.key(sdl.K_ESCAPE) do j.stop = true
		return
	}
}
