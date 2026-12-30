package main

// Exporting the finished books, several at once, with the progress of every file.

import "core/audio"
import "core/encoders"
import "core/model"
import "core/run"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "kit"
import sdl "vendor:sdl3"

@(private = "file")
State :: enum {
	Waiting,
	Working,
	Done,
	Failed,
	Stopped,
}

@(private = "file")
Unit :: struct {
	p:     model.Project,
	pl:    audio.Plan,
	title, path: string,
	state: State,
	n:     int, // chapters
	err:   string,
	run:   ^Run,
}

@(private = "file")
Run :: struct {
	units:            []Unit,
	files:            map[string]^f64, // share of every file; made before the threads start
	lock:             sync.Mutex,
	next:             int,
	stop, busy, told: bool,
	at:               u64,
	arena:            virtual.Arena, // all of it
}
@(private = "file")
now: ^Run

exporting :: proc() -> bool {return now != nil && now.busy}
export_shown :: proc() -> bool {return now != nil}

// The result has been seen: back to the files.
close_export :: proc() {
	if exporting() || now == nil do return
	later(now, proc(d: rawptr) -> bool {
		virtual.arena_destroy(&(^Run)(d).arena)
		free(d, heap())
		return true
	})
	now = nil
}

// A file name made of a title.
file_title :: proc(t: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for c in t != "" ? t : "Audiobook" do strings.write_rune(&b, c < 32 || strings.contains_rune("/\\:*?\"<>|", c) ? '-' : c)
	name := strings.trim(strings.to_string(b), " .")
	return name != "" ? name : "Audiobook"
}

@(private = "file")
to_write: [dynamic]string

export :: proc() {
	p := &app.p
	if len(p.files) == 0 || exporting() do return
	all := model.units(p)
	bad := make([dynamic]string, context.temp_allocator)
	for &u in all do for s in audio.check(&u) do append(&bad, s)
	if len(bad) > 0 {
		message("Not ready yet", strings.join(bad[:min(10, len(bad))], "\n", context.temp_allocator))
		return
	}
	if len(all) == 1 {
		ext := audio.ext_of(app.now.plan.format)
		choose(.Save, "Audiobook", strings.clone(ext[1:], context.temp_allocator), proc(p: []string) {
			export_to({with_ext(p[0], audio.ext_of(app.now.plan.format))})
		}, start_name(ext))
		return
	}
	choose(.Folder, "Folder for the books", "", proc(paths: []string) {
		clear(&to_write)
		there := make([dynamic]string, context.temp_allocator)
		used := make(map[string]bool, allocator = context.temp_allocator)
		for &u in model.units(&app.p) {
			ext := strings.clone(audio.ext_of(audio.plan(&u).format), context.temp_allocator)
			title, name := file_title(u.tags["title"]), ""
			for n := 1; name == "" || used[strings.to_lower(name, context.temp_allocator)]; n += 1 {
				name = n == 1 ? fmt.tprintf("%s%s", title, ext) : fmt.tprintf("%s (%d)%s", title, n, ext)
			}
			used[strings.to_lower(name, context.temp_allocator)] = true
			full, _ := os.join_path({paths[0], name}, context.allocator)
			append(&to_write, full)
			if os.exists(full) do append(&there, name)
		}
		for f in app.p.files do for w in to_write { // never over a file the books are made of
			a, e1 := os.stat(f.path, context.temp_allocator)
			b, e2 := os.stat(w, context.temp_allocator)
			if e1 == nil && e2 == nil && os.same_file(a, b) {
				message("Choose another folder", fmt.tprintf("%s is one of the files the books are made of.", model.base_name(w)))
				return
			}
		}
		if len(there) == 0 {
			export_to(to_write[:])
			return
		}
		@(static) b := []string{"Cancel", "Replace"}
		ask({fmt.tprintf("Replace %d file%s?", len(there), plural(len(there))), strings.join(there[:min(10, len(there))], "\n", context.temp_allocator), b, 1, proc(i: int) {
			if i == 1 do export_to(to_write[:])
		}})
	}, model.dir_name(start_name("")))
}

export_to :: proc(paths: []string) {
	close_export()
	r := new(Run, heap())
	context.allocator = virtual.arena_allocator(&r.arena)
	p := copy_project()
	titles := make([]string, len(paths), context.temp_allocator)
	for &t, i in titles do t = model.apart(&app.p) ? book_title(app.p.books[i].id) : book_title("")
	us := model.units(&p, context.allocator)
	r.units, r.busy = make([]Unit, len(us)), true
	r.files = make(map[string]^f64)
	for &u, i in us {
		r.units[i] = {p = u, pl = audio.plan(&u, context.allocator), title = strings.clone(titles[i]), path = strings.clone(paths[i]), run = r}
		for f in u.files do r.files[f.id] = new(f64)
	}
	for _, v in r.files do v^ = -1
	context.allocator = heap()
	now = r
	scroll = {}
	end_steps(.Files)
	start_job({title = "Exporting", quiet = true, data = r, work = work, done = finished})
}

@(private = "file")
tell :: proc(u: ^Unit) -> run.Progress {
	return {data = u, tell = proc(d: rawptr, _: f64, _: string) -> bool {
		u := (^Unit)(d)
		wake(u.run)
		return !sync.atomic_load(&u.run.stop)
	}, file = proc(d: rawptr, id: string, share: f64) {
		u := (^Unit)(d)
		if v, ok := u.run.files[id]; ok do sync.atomic_store(v, share)
	}}
}

@(private = "file")
wake :: proc(r: ^Run) {
	t := sdl.GetTicks()
	if t - sync.atomic_load(&r.at) < 80 do return
	sync.atomic_store(&r.at, t)
	kit.wake()
}

@(private = "file")
work :: proc(j: ^Job) {
	r := (^Run)(j.data)
	// several books at once if there is room for all their unfinished files
	most := clamp(os.get_processor_core_count() / 2, 1, 4)
	need: f64
	for &u in r.units do need += audio.needed(&u.p, u.pl)
	if audio.enough(model.dir_name(r.units[0].path), need) != "" do most = 1
	ts := make([]^thread.Thread, min(most, len(r.units)))
	for &t in ts do t = thread.create_and_start_with_data(r, proc(d: rawptr) {
		defer run.leave()
		r := (^Run)(d)
		keep := virtual.arena_allocator(&r.arena)
		for {
			i := sync.atomic_add(&r.next, 1)
			if i >= len(r.units) do return
			u := &r.units[i]
			if sync.atomic_load(&r.stop) {
				u.state = .Stopped
				continue
			}
			u.state = .Working
			kit.wake()
			a: virtual.Arena
			context.allocator = virtual.arena_allocator(&a)
			n, err := audio.export(&u.p, u.path, tell(u))
			u.n, u.err = n, strings.clone(err == run.CANCELLED ? "" : err, keep)
			u.state = err == run.CANCELLED ? .Stopped : err != "" ? .Failed : .Done
			virtual.arena_destroy(&a)
			free_all(context.temp_allocator)
			kit.wake()
		}
	}, run.here())
	for t in ts {
		thread.join(t)
		thread.destroy(t)
	}
}

@(private = "file")
shown: string

@(private = "file")
finished :: proc(j: ^Job) {
	r := (^Run)(j.data)
	r.busy = false
	done, stopped := 0, 0
	bad := make([dynamic]string, context.temp_allocator)
	for u in r.units {
		if u.state == .Done do done += 1
		if u.state == .Stopped do stopped += 1
		if u.state == .Failed do append(&bad, len(r.units) > 1 ? fmt.tprintf("%s: %s", u.title, u.err) : u.err)
	}
	if done > 0 {
		u: Unit
		for x in r.units do if x.state == .Done do u = x
		shown = model.kept(u.path)
		s := done == 1 ? fmt.tprintf("Saved %s with %d chapter%s%s", model.base_name(u.path), u.n, plural(u.n), u.pl.converted == 0 ? ", without re-encoding" : "") : fmt.tprintf("%d books saved", done)
		toast(s, "Show", proc() {reveal(shown)})
	}
	if len(bad) > 0 do message("Exporting did not finish", strings.join(bad[:], "\n\n", context.temp_allocator))
	if done == 0 do close_export() // back to the files
}

stop_export :: proc() {if now != nil do sync.atomic_store(&now.stop, true)}

// ---------------------------------------------------------------- progress
@(private = "file")
scroll: kit.Scroll

@(private = "file")
share_of :: proc(u: ^Unit) -> f64 {
	if u.state == .Done do return 1
	sum, all: f64
	for f in u.p.files {
		all += f64(f.duration)
		sum += max(0, sync.atomic_load(u.run.files[f.id])) * f64(f.duration)
	}
	return all > 0 ? sum / all * 0.97 : 0
}

draw_export :: proc(r: kit.Rect) {
	e := now
	x, w := r.x + 14, r.w - 28
	sum, all: f64
	odd := 0
	for &u in e.units {
		n := f64(model.length_of(&u.p))
		sum += share_of(&u) * n
		all += n
		odd += u.pl.converted
	}
	stopping := sync.atomic_load(&e.stop)
	kit.box({x, r.y + 8, w, 80}, kit.mix(kit.BG, e.busy ? kit.ACCENT : kit.GOOD, 0.13), 10)
	n := len(e.units)
	kit.text(stopping && e.busy ? "Stopping…" : e.busy ? fmt.tprintf("Exporting %s", n == 1 ? e.units[0].title : fmt.tprintf("%d books", n)) : "Export finished", x + 16, r.y + 28, kit.FG, 14, true, w - 140)
	label := e.busy ? "Cancel" : "Back to the files"
	b := kit.button_width(label)
	if kit.button({x + w - b - 12, r.y + 14, b, 32}, label, style = e.busy ? .Danger : .Normal, on = !(e.busy && stopping)) {
		if e.busy do stop_export()
		else {
			close_export()
			return
		}
	}
	kit.bar({x + 16, r.y + 52, w - 32, 7}, f32(all > 0 ? sum / all : 0), e.busy ? kit.ACCENT : kit.GOOD)
	kit.text(odd == 0 ? "Every file is copied untouched, which takes only moments." : odd == 1 ? "Untouched files are copied in moments. 1 file is converted." : fmt.tprintf("Untouched files are copied in moments. %d files are converted.", odd),
		x + 16, r.y + 73, kit.DIM, 12, w = w - 32)

	area := kit.Rect{r.x, r.y + 96, r.w, r.h - 96}
	y := kit.scroll_begin(&scroll, area)
	c_now, c_new, c_state := x + w * 0.3, x + w * 0.52, x + w * 0.77
	for &u, k in e.units {
		q := kit.Rect{x, y, w, 46}
		kit.box(q, kit.mix(kit.BG, COLOR[.Book], 0.26), 9)
		kit.text(model.base_name(u.path), x + 14, y + 15, kit.FG, 13.5, true, c_state - x - 30)
		kit.text(fmt.tprintf("%s, %d file%s", u.title, len(u.p.files), plural(len(u.p.files))), x + 14, y + 33, kit.DIM, 11.5, w = c_state - x - 30)
		sw := x + w - c_state - 14
		switch u.state {
		case .Waiting: kit.text("Waiting", c_state, y + 23, kit.DIM, 12.5)
		case .Stopped: kit.text("Stopped", c_state, y + 23, kit.DIM, 12.5)
		case .Failed: kit.text("Did not finish", c_state, y + 23, kit.BAD, 12.5, true, sw)
		case .Working:
			s := share_of(&u)
			kit.text(s > 0.96 ? "Writing chapters and tags" : fmt.tprintf("%d%%", int(s * 100)), c_state, y + 16, kit.ACCENT, 12.5, true, sw)
			kit.bar({c_state, y + 29, sw, 6}, f32(s))
		case .Done:
			kit.draw_icon(.Check, {c_state, y + 16, 13, 13}, kit.GOOD)
			kit.text("Finished", c_state + 20, y + 23, kit.GOOD, 12.5, true)
			bw := kit.button_width("Show")
			if kit.button({x + w - bw - 10, y + 7, bw, 32}, "Show", tip = "Show it in its folder", name = fmt.tprintf("show %d", k)) do reveal(u.path)
		}
		y += 50
		for f in u.p.files {
			f := f
			z := kit.Rect{x + 20, y, w - 20, 40}
			y += 44
			if z.y > area.y + area.h || z.y + z.h < area.y do continue
			kit.box(z, kit.CARD, 8)
			mid := z.y + 20
			kit.text(model.base_name(f.path), z.x + 14, mid, kit.FG, 13, true, c_now - z.x - 26)
			kit.text(audio.describe(f), c_now, mid, kit.fade(kit.FG, 0.8), 12, w = c_new - c_now - 12)
			why := u.pl.why[f.id]
			kit.text(why == "" ? "No re-encoding" : audio.target(u.pl), c_new, mid, why == "" ? kit.GOOD : kit.ACCENT, 12.5, true, c_state - c_new - 12)
			s := u.state == .Done ? 1 : sync.atomic_load(e.files[f.id])
			switch {
			case s >= 1:
				kit.draw_icon(.Check, {c_state, mid - 7, 13, 13}, kit.GOOD)
				kit.text(why == "" ? "Copied" : "Converted", c_state + 20, mid, kit.GOOD, 12.5, true, sw - 20)
			case s < 0 || u.state != .Working: kit.text(u.state == .Working || u.state == .Waiting ? "Waiting" : "Not finished", c_state, mid, kit.DIM, 12)
			case why == "": kit.text("Copying", c_state, mid, kit.ACCENT, 12.5, true)
			case:
				kit.text(fmt.tprintf("Converting %d%%", int(s * 100)), c_state, mid - 7, kit.ACCENT, 12.5, true, sw)
				kit.bar({c_state, mid + 6, sw, 6}, f32(s))
			}
		}
		y += 8
	}
	kit.scroll_end(&scroll, y + 10)
}

// Show a file in the file manager.
reveal :: proc(path: string) {
	when ODIN_OS == .Windows {
		_, _ = os.process_start({command = {"explorer.exe", strings.concatenate({"/select,", path}, context.temp_allocator)}})
	} else {
		b := strings.builder_make(context.temp_allocator)
		strings.write_string(&b, "file://")
		for c in transmute([]u8)model.dir_name(path) {
			switch c {
			case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '/', '-', '_', '.', '~': strings.write_byte(&b, c)
			case: fmt.sbprintf(&b, "%%%02X", c)
			}
		}
		if !sdl.OpenURL(strings.clone_to_cstring(strings.to_string(b), context.temp_allocator)) do toast("The file manager could not be opened")
	}
}

_ :: encoders
