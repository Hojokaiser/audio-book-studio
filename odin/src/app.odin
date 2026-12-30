package main

// The state of the program, undo, and keeping everything in line with the project.

import "base:runtime"
import "core/audio"
import "core/encoders"
import "core/model"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "kit"
import sdl "vendor:sdl3"

NAME :: "Audio Book Studio"
APP_ID :: "io.github.hojokaiser.AudioBookStudio"
PROJECT :: ".audiobook"

Page :: enum {
	Files,
	Tags,
	Flow,
	Find, // searching for the books
}

App :: struct {
	p:                       model.Project,
	path, sel:               string, // project file; id of the selected card
	undo, redo:              [dynamic]string,
	dirty, quit, again:      bool, // again: start anew after quitting
	page:                    Page,
	steps:                   bool, // books were just added: files, search, flow
	news:                    [dynamic]string, // the books just added; "" when there is only one
	overview:                bool, // the panel shows the whole project
	reveal:                  string, // a book the list should scroll to
	filter:                  string, // what is looked for in Files and Flow
	shut:                    map[string]bool, // books folded away, in Files and in Flow
	encoding:                string, // whose settings are open in the list: a book, "*" for the shared ones, "" for none
	tag_book:                string, // the book on the Tags page
	typing:                  string, // the box being typed in, so one word is one undo step
	modals:                  [dynamic]proc(),
	toasts:                  [dynamic]Toast,
	jobs:                    [dynamic]^Job,
	now:                     Derived,
	arena:                   virtual.Arena,
	flow_scroll, side_scroll, tags_scroll: kit.Scroll,
	idle_at:                 u64,
	home:                    ^virtual.Arena, // memory of the project
	later:                   [dynamic]Later,
}
@(private = "file")
the_app: App
app: ^App = &the_app

// Everything worked out from the project, made anew after each change.
Derived :: struct {
	plans:        map[string]audio.Plan, // by book; "" when everything becomes one file
	plan:         audio.Plan, // the only one, or that of the first book
	why:          map[string]string, // file id to the reason it is converted, "" when copied
	copied, converted: int,
	now, later:   f64, // bytes
	known:        bool, // whether later can be told
	auto_ext:     string,
	head, detail: string,
	marks:        map[string]model.Marker, // first mark of each chapter
	parts:        map[string][dynamic][2]int, // chapter to its files and parts
	number:       map[string]int, // of the chapter, starting over in each book
	hints:        []string,
	unused:       bool,
	tools:        map[string]string,
	more_aac:     bool, // the user wants the other kinds of AAC, at their own risk
	count:        int, // goes up with every change
}

// Something the frame being drawn may still show. drop runs in the frames after it until it returns true.
Later :: struct {
	data: rawptr,
	drop: proc(data: rawptr) -> bool,
}
later :: proc(data: rawptr, drop: proc(data: rawptr) -> bool) {
	context.allocator = heap() // or the list would live in the memory it is to release
	if data != nil do append(&app.later, Later{data, drop})
}
run_later :: proc() {
	#reverse for x, i in app.later do if x.drop(x.data) do unordered_remove(&app.later, i)
}

new_memory :: proc() -> ^virtual.Arena {return new(virtual.Arena, heap())}
drop_memory :: proc(a: rawptr) -> bool {
	virtual.arena_destroy((^virtual.Arena)(a))
	free(a, heap())
	return true
}

// A project from text, with memory of its own.
read_project :: proc(text: string) -> (p: model.Project, home: ^virtual.Arena, ok: bool) {
	home = new_memory()
	context.allocator = virtual.arena_allocator(home)
	p, ok = model.from_json(text)
	if ok do model.keep(&p)
	else do drop_memory(home)
	return
}

// This is the project now. The one before goes.
use_project :: proc(p: model.Project, home: ^virtual.Arena) {
	later(app.home, drop_memory)
	app.p, app.home = p, home
}

changed :: proc(dirty := true, typing := false) {
	app.dirty = dirty
	if !typing do app.typing = ""
	p := &app.p
	if model.file_at(p, app.sel) < 0 && model.chapter_at(p, app.sel) < 0 && model.book_at(p, app.sel) < 0 do app.sel = ""
	free_all(virtual.arena_allocator(&app.arena))
	context.allocator = virtual.arena_allocator(&app.arena)
	n := app.now.count + 1
	app.now = {count = n}
	d := &app.now
	all := model.units(p, context.allocator)
	d.plans, d.why, d.known = make(map[string]audio.Plan), make(map[string]string), true
	for &u, i in all {
		pl := audio.plan(&u, context.allocator)
		d.plans[model.apart(p) ? p.books[i].id : ""] = pl
		if i == 0 do d.plan = pl
		for k, v in pl.why do d.why[k] = v
		d.copied += pl.copied
		d.converted += pl.converted
		a, b, k := audio.estimate(&u, pl)
		d.now += a
		d.later += b
		if !k do d.known = false
	}
	if len(all) == 1 do d.head, d.detail = audio.summary(&all[0], d.plan, context.allocator)
	else if d.converted == 0 do d.head, d.detail = "No re-encoding", fmt.aprintf("%d books, each as a file of its own. The sound is copied untouched.", len(all))
	else do d.head, d.detail = d.copied == 0 ? "Everything is converted" : fmt.aprintf("%d of %d files copied untouched", d.copied, len(p.files)), fmt.aprintf("%d converted. %d books, each as a file of its own.", d.converted, len(all))
	auto := p^
	auto.out.format = "auto"
	d.auto_ext = strings.clone(audio.ext_of(audio.plan(&auto, context.allocator).format))
	d.marks = make(map[string]model.Marker)
	begin, last := 0, "-"
	for m in model.markers(p, nil, context.allocator) {
		if m.book != last do begin, last = m.start, m.book
		x := m
		if model.apart(p) do x.start, x.end = m.start - begin, m.end - begin // each file starts at zero
		if m.id not_in d.marks do d.marks[m.id] = x
	}
	d.parts = make(map[string][dynamic][2]int)
	for f, i in p.files do for a, k in f.parts do if a.chapter != "" {
		if a.chapter not_in d.parts do d.parts[a.chapter] = make([dynamic][2]int)
		append(&d.parts[a.chapter], [2]int{i, k})
	}
	hints := make([dynamic]string)
	append(&hints, ..audio.check(p, "", context.allocator))
	append(&hints, ..model.notes(p, context.allocator))
	d.hints = hints[:]
	for c in p.chapters do if c.id not_in d.parts do d.unused = true
	d.tools = make(map[string]string)
	d.more_aac = encoders.setting("more_aac") != ""
	for t in encoders.TOOLS do d.tools[t.name] = strings.clone(encoders.path(t.name))
	d.number = make(map[string]int)
	lay_changed()
	title := strings.concatenate({dirty ? "• " : "", app.path != "" ? model.base_name(app.path) : NAME}, context.temp_allocator)
	_ = sdl.SetWindowTitle(kit.ui.window, strings.clone_to_cstring(title, context.temp_allocator))
	kit.ui.again = max(kit.ui.again, 2)
}

// Call before a change.
push :: proc() {
	#reverse for t, i in app.toasts do if t.label == "Undo" do drop_toast(i) // it would undo this change instead
	append(&app.undo, model.to_json(&app.p))
	if len(app.undo) > 60 {
		delete(app.undo[0])
		ordered_remove(&app.undo, 0)
	}
	for s in app.redo do delete(s)
	clear(&app.redo)
}

// The change after push() turned out to be none.
unpush :: proc() {delete(pop(&app.undo))}

swap :: proc(a, b: ^[dynamic]string) {
	if len(a) == 0 do return
	append(b, model.to_json(&app.p))
	s := pop(a)
	if p, home, ok := read_project(s); ok do use_project(p, home)
	delete(s)
	kit.ui.focus = 0
	stop_rename()
	#reverse for t, i in app.toasts do if t.act != nil do drop_toast(i) // their buttons belong to the state before
	changed()
}
do_undo :: proc() {swap(&app.undo, &app.redo)}
do_redo :: proc() {swap(&app.redo, &app.undo)}

// Before text in this box changes: one undo step for all that is typed in one go.
typed :: proc(box: string) {
	if app.typing == box do return
	push()
	app.typing = model.kept(box)
}

select :: proc(id: string) {
	if app.sel != id do app.side_scroll.y = 0
	app.overview = false
	app.sel = id
}

// The plan a book follows.
plan_of :: proc(book: string) -> audio.Plan {
	pl, ok := app.now.plans[book]
	return ok ? pl : app.now.plan
}

// "MP3, 64 kbit/s"
short :: proc(pl: audio.Plan) -> string {
	name := pl.format == "mka" ? "FLAC" : pl.format == "opus" ? "Opus" : strings.to_upper(pl.format, context.temp_allocator)
	return pl.format == "mka" ? name : fmt.tprintf("%s, %d kbit/s", name, pl.kbps)
}

// "Book 2: Its name", or the title when there is only one.
book_title :: proc(id: string) -> string {
	p := &app.p
	i := model.book_at(p, id)
	if i < 0 {
		if t := p.tags["title"]; t != "" do return t
		f := model.base_name(model.place_of(p))
		return f != "" ? f : "This book"
	}
	n, s := fmt.tprintf("Book %d", i + 1), p.books[i].name
	return s == "" || s == n ? n : fmt.tprintf("%s: %s", n, s)
}

copy_project :: proc() -> model.Project {
	p, _ := model.from_json(model.to_json(&app.p, allocator = context.temp_allocator))
	return p
}

plural :: proc(n: int) -> string {return n == 1 ? "" : "s"}

_ :: runtime
