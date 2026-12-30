package main

// Adding audio, and opening and saving projects.

import "core/audio"
import "core/encoders"
import "core/model"
import "core/run"
import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "kit"

@(private = "file")
as_next: bool
@(private = "file")
to_book: string

// Files or a folder that become books of their own.
add_books :: proc(folder: bool) {
	as_next = len(app.p.files) > 0
	choose(folder ? .Folder : .Many, "Audio", strings.join(audio.EXTS[:], ";", context.temp_allocator), proc(paths: []string) {load(paths, as_next)})
}

// Files for the book that is chosen.
add_files_now :: proc() {
	if len(app.p.files) == 0 {
		add_books(false)
		return
	}
	to_book = strings.clone(scope(""))
	choose(.Many, "Audio", strings.join(audio.EXTS[:], ";", context.temp_allocator), proc(paths: []string) {load(paths, false, to_book)})
}

@(private = "file")
to_open: string

// Add audio, or open a project if that is what came.
load :: proc(paths: []string, as_book := false, into := "") {
	if len(paths) == 1 && strings.has_suffix(paths[0], PROJECT) {
		to_open = model.kept(paths[0])
		guard(proc() {open_path(to_open)})
		return
	}
	start_job({title = "Reading files", paths = paths, flag = as_book, book = into, work = read_files, done = files_read})
}

@(private = "file")
read_files :: proc(j: ^Job) {
	Shared :: struct {
		j:           ^Job,
		files:       []string,
		good, bad:   []string,
		next, count: int,
	}
	s := Shared{j = j, files = audio.find(j.paths)}
	s.good, s.bad = make([]string, len(s.files)), make([]string, len(s.files))
	ts: [4]^thread.Thread
	for &t in ts do t = thread.create_and_start_with_data(&s, proc(d: rawptr) {
		defer run.leave()
		s := (^Shared)(d)
		keep := context.allocator
		for {
			i := sync.atomic_add(&s.next, 1)
			if i >= len(s.files) do return
			if !progress(s.j).tell(s.j, f64(s.count) / f64(len(s.files)), fmt.tprintf("%d of %d", s.count + 1, len(s.files))) do return
			a: virtual.Arena // covers and answers of FFmpeg do not pile up
			context.allocator = virtual.arena_allocator(&a)
			f, err := audio.probe(s.files[i])
			if err != "" do s.bad[i] = fmt.aprintf("%s: %s", model.base_name(s.files[i]), err, allocator = keep)
			else {
				text, e := json.marshal(f, allocator = keep)
				if e == nil do s.good[i] = string(text)
			}
			virtual.arena_destroy(&a)
			free_all(context.temp_allocator)
			sync.atomic_add(&s.count, 1)
		}
	}, run.here())
	for t in ts {
		thread.join(t)
		thread.destroy(t)
	}
	if j.stop do j.err = "\x00cancelled"
	j.good, j.bad = s.good, s.bad
}

@(private = "file")
files_read :: proc(j: ^Job) {
	mine := virtual.arena_allocator(app.home) // what comes in belongs to the project
	files := make([dynamic]model.File, context.temp_allocator)
	for t in j.good do if t != "" {
		f: model.File
		if json.unmarshal_string(t, &f, allocator = mine) == nil do append(&files, f)
	}
	bad := make([dynamic]string, context.temp_allocator)
	for t in j.bad do if t != "" do append(&bad, t)
	if len(files) > 0 {
		first, before := len(app.p.files) == 0, len(app.p.books)
		push()
		context.allocator = mine
		if first do app.p.out.apart = encoders.setting("export_as", "books") != "one"
		if j.book != "" && model.book_at(&app.p, j.book) >= 0 do model.add_to(&app.p, files[:], j.book)
		else do model.add_files(&app.p, files[:], j.flag)
		if model.apart(&app.p) do model.title_books(&app.p)
		model.keep(&app.p)
		context.allocator = heap()
		changed()
		news := make([dynamic]string, context.temp_allocator)
		for b in app.p.books do for f in files {
			if i := model.file_at(&app.p, f.id); i >= 0 && app.p.files[i].book == b.id {
				append(&news, b.id)
				break
			}
		}
		if len(app.p.books) == 0 do append(&news, "")
		if first || len(app.p.books) > before do begin_steps(news[:])
		else do toast(fmt.tprintf("%d file%s added", len(files), plural(len(files))), "Undo", do_undo)
	}
	if len(bad) > 0 {
		b := strings.join(bad[:min(10, len(bad))], "\n", context.temp_allocator)
		if len(bad) > 10 do b = fmt.tprintf("%s\nand %d more", b, len(bad) - 10)
		message(fmt.tprintf("%d file%s could not be read", len(bad), plural(len(bad))), b)
	} else if len(files) == 0 do toast("No audio files found")
}

open_dialog :: proc() {
	guard(proc() {choose(.One, "Audiobook projects", PROJECT[1:], proc(p: []string) {open_path(p[0])})})
}

open_path :: proc(path: string) {
	data, err := os.read_entire_file(path, context.temp_allocator)
	p, home, ok := read_project(string(data))
	if err != nil || !ok {
		message("Could not open this project", model.base_name(path))
		return
	}
	for &f in p.files do f.path, f.cover = run.moved(f.path), run.moved(f.cover)
	for &b in p.books do b.cover = run.moved(b.cover)
	p.cover = run.moved(p.cover)
	model.settle(&p)
	player_stop()
	stop_rename()
	use_project(p, home)
	app.path, app.sel = model.kept(path), ""
	app.filter = ""
	clear(&app.shut)
	clear_tips()
	app.encoding = ""
	close_export()
	end_steps(.Files)
	for s in app.undo do delete(s)
	for s in app.redo do delete(s)
	clear(&app.undo)
	clear(&app.redo)
	changed(false)
}

@(private = "file")
after_save: proc()

save :: proc(then: proc() = nil) {
	after_save = then
	if app.path != "" {
		save_to(app.path)
		return
	}
	choose(.Save, "Audiobook projects", PROJECT[1:], proc(p: []string) {save_to(with_ext(p[0], PROJECT))}, start_name(PROJECT))
}
save_now :: proc() {save()}

save_to :: proc(path: string) {
	part := strings.concatenate({path, ".tmp"}, context.temp_allocator)
	err := os.write_entire_file(part, model.to_json(&app.p, true, context.temp_allocator))
	if err == nil do err = os.rename(part, path)
	if err != nil {
		message("Could not save", fmt.tprintf("%v", err))
		return
	}
	app.path = model.kept(path)
	changed(false, true)
	toast("Project saved")
	if after_save != nil {
		fn := after_save
		after_save = nil
		fn()
	}
}

with_ext :: proc(path, ext: string) -> string {
	return strings.has_suffix(strings.to_lower(path, context.temp_allocator), ext) ? path : strings.concatenate({path, ext}, context.temp_allocator)
}

// Folder and file name to suggest.
start_name :: proc(ext: string) -> string {
	name := strings.concatenate({file_title(model.units(&app.p)[0].tags["title"]), ext}, context.temp_allocator)
	folder := model.dir_name(app.path != "" ? app.path : len(app.p.files) > 0 ? app.p.files[0].path : "")
	if !os.is_directory(folder) do return name
	s, _ := os.join_path({folder, name}, context.temp_allocator)
	return s
}

@(private = "file")
guarded: proc()

// Run fn, but offer to save unsaved work first.
guard :: proc(fn: proc()) {
	if !app.dirty || len(app.p.files) == 0 {
		fn()
		return
	}
	guarded = fn
	@(static) b := []string{"Cancel", "Discard", "Save"}
	ask({"Save changes?", "Your book has changes that are not saved as a project.", b, 1, proc(i: int) {
		if i == 1 do guarded()
		if i == 2 do save(guarded)
	}})
}

_ :: kit
