package main

// The search: finds each book online, compares its chapters with the files one by one, and takes over what is ticked.

import "core/audio"
import "core/encoders"
import "core/lookup"
import "core/model"
import "core:fmt"
import "core:mem/virtual"
import "core:strings"
import "kit"

@(private = "file")
State :: enum {
	Ready, // not searched yet
	Searching,
	Fits,
	Differs,
	Missing,
}

@(private = "file")
Entry :: struct {
	book, title, author: string,
	typed, seen, list:   bool, // the user changed the title; decided; the list of editions is open
	skip:                bool, // leave this book as it is
	source:              int, // where to look
	state:               State,
	number:              int, // answers to older questions are ignored
	failed:              string,
	results:             [dynamic]lookup.Result,
	pics:                ^Pictures,
	r:                   lookup.Result,
	d:                   lookup.Details,
	cover:               string,
	// what to take over
	tags, more, pic, chapters: bool,
	from:                int, // which list of names
	divide:              bool, // the files are divided where the edition has its chapters
	order:               [dynamic]int, // found chapter for each of mine, then those left over
	count:               int, // of the project, when the order was made
	arena:               virtual.Arena, // for all that was found
}

@(private = "file")
Find :: struct {
	list:   [dynamic]^Entry,
	at:     int,
	store:  int,
	count:  int,
	scroll, books: kit.Scroll,
	alone:  bool, // one book, asked for on another page
	back:   Page,
}
@(private = "file")
find: Find

// Is there something to search for?
finding :: proc() -> bool {return app.steps || find.alone && len(find.list) > 0}

@(private = "file")
settings_of_search :: proc() -> (source: int) {
	key := encoders.setting("store", "com")
	for s, i in lookup.STORES do if s[0] == key do find.store = i
	key = encoders.setting("source", "auto")
	for s, i in lookup.SOURCES do if s[0] == key do source = i
	return
}

@(private = "file")
enter :: proc(id: string) -> ^Entry {
	e := new(Entry)
	e.book, e.source = model.kept(id), settings_of_search()
	e.title, e.author = lookup.guess(model.files_of(&app.p, id))
	append(&find.list, e)
	return e
}

// The step after the files: all books just added.
start_finding :: proc() {
	if find.alone do stop_finding()
	app.page = .Find
	for id in app.news {
		if entry_of(id) != nil || len(model.files_of(&app.p, id)) == 0 do continue
		e := enter(id)
		e.state = strings.trim_space(e.title) == "" ? .Missing : .Ready
	}
}

// Every book there is, or what its tags say by now.
search_books :: proc() {
	if len(app.p.files) == 0 do return
	stop_finding()
	clear(&app.news)
	for b in app.p.books do append(&app.news, model.kept(b.id))
	if len(app.p.books) == 0 do append(&app.news, "")
	app.steps = true
	start_finding()
	for e in find.list do known_tags(e)
}

@(private = "file")
known_tags :: proc(e: ^Entry) {
	t := app.p.tags
	if i := model.book_at(&app.p, e.book); i >= 0 do t = app.p.books[i].tags
	if t["title"] != "" do e.title = strings.clone(t["title"])
	if t["author"] != "" do e.author = strings.clone(t["author"])
	if strings.trim_space(e.title) != "" do e.state = .Ready
}

// One book, asked for on another page, which comes back afterwards.
search_book :: proc(id: string, title := "", author := "") {
	book := scope(id)
	if len(model.files_of(&app.p, book)) == 0 do return
	stop_finding()
	if app.steps do end_steps(app.page)
	find.alone, find.back = true, app.page == .Find ? .Files : app.page
	e := enter(book)
	known_tags(e)
	if title != "" do e.title, e.author = strings.clone(title), strings.clone(author)
	e.state = strings.trim_space(e.title) == "" ? .Missing : .Ready
	app.page = .Find
}

@(private = "file")
stop_finding :: proc() {
	for e in find.list {
		e.number = -1 // answers still under way find nobody
		stop_pictures(&e.pics)
		later(e, proc(d: rawptr) -> bool {
			e := (^Entry)(d)
			virtual.arena_destroy(&e.arena)
			delete(e.order)
			free(e, heap())
			return true
		})
	}
	n, list := find.count, find.list
	clear(&list)
	find = {count = n, list = list}
}

@(private = "file")
entry_of :: proc(book: string) -> ^Entry {
	for e in find.list do if e.book == book do return e
	return nil
}

// ---------------------------------------------------------------- searching
@(private = "file")
Answer :: struct {
	results: [dynamic]lookup.Result,
	at:      int,
	r:       lookup.Result,
	d:       lookup.Details,
	cover:   string,
}

@(private = "file")
search :: proc(e: ^Entry) {
	if strings.trim_space(e.title) == "" do return
	find.count += 1
	e.number, e.state, e.failed, e.list, e.skip = find.count, .Searching, "", false, false
	paths: [2]string
	paths[0], paths[1] = lookup.STORES[find.store][0], lookup.SOURCES[e.source][0]
	encoders.keep_setting("store", paths[0])
	encoders.keep_setting("source", paths[1])
	start_job({title = "Searching", quiet = true, number = e.number, path = e.title, book = e.author, paths = paths[:],
		n = model.length_of(&app.p, e.book), work = proc(j: ^Job) {
			a := new(Answer)
			bad: [dynamic]string
			a.results, bad = lookup.search(j.path, j.book, j.paths[0], j.n, j.paths[1])
			a.at = lookup.suggest(a.results[:], j.path, j.n)
			if a.at >= 0 do get(a, a.results[a.at])
			j.data, j.bad = a, bad[:]
		}, done = proc(j: ^Job) {
			e := numbered(j.number)
			if e == nil do return
			a := (^Answer)(j.data)
			free_all(virtual.arena_allocator(&e.arena))
			context.allocator = virtual.arena_allocator(&e.arena)
			e.results, e.r, e.d, e.cover = {}, {}, {}, ""
			keep(a.results, &e.results)
			e.failed = strings.join(j.bad, "\n")
			stop_pictures(&e.pics)
			e.pics = load_pictures(e.results[:])
			if a.at >= 0 do found(e, a)
			else do e.state = .Missing
		}})
}

@(private = "file")
numbered :: proc(n: int) -> ^Entry {
	for e in find.list do if e.number == n do return e
	return nil
}

@(private = "file")
get :: proc(a: ^Answer, r: lookup.Result) {
	a.r = r
	a.d = lookup.details(r)
	if d := lookup.picture(r.cover); d != nil do a.cover = audio.keep_cover(d)
}

// The user chose another edition from the list.
@(private = "file")
take :: proc(e: ^Entry, r: lookup.Result) {
	find.count += 1
	e.number, e.state, e.list = find.count, .Searching, false
	j := new_job({title = "Getting the chapters", quiet = true, number = e.number, work = proc(j: ^Job) {
		a := (^Answer)(j.data)
		get(a, a.r)
	}, done = proc(j: ^Job) {
		if e := numbered(j.number); e != nil do found(e, (^Answer)(j.data))
	}})
	context.allocator = job_memory(j)
	a := new(Answer)
	keep(r, &a.r)
	j.data = a
	run_job(j)
}

@(private = "file")
found :: proc(e: ^Entry, a: ^Answer) {
	p := &app.p
	context.allocator = virtual.arena_allocator(&e.arena)
	e.r, e.d = {}, {}
	keep(a.r, &e.r)
	keep(a.d, &e.d)
	e.cover = strings.clone(a.cover)
	e.from = max(0, lookup.best(e.d.lists[:], len(mine_of(e))))
	pair(e)
	share, known := match(e)
	fits := known && (e.divide ? same_length(e) : share >= 80)
	e.state = fits ? .Fits : .Differs
	e.tags, e.more, e.pic = true, true, e.cover != ""
	e.chapters = fits && len(e.d.lists) > 0
	if len(e.d.lists) == 0 && same_length(e) do e.state = .Fits
	_ = p
}

// ---------------------------------------------------------------- comparing
@(private = "file")
Mine :: struct {
	name:   string,
	length: int,
}

// The chapters a book has now, called after their file if they are just that; without chapters, its files.
@(private = "file")
mine_of :: proc(e: ^Entry) -> []Mine {
	p := &app.p
	out := make([dynamic]Mine, context.temp_allocator)
	for id in model.chapters_of(p, e.book) {
		m := app.now.marks[id]
		x := Mine{app.p.chapters[model.chapter_at(p, id)].name, m.end - m.start}
		if q := app.now.parts[id]; len(q) == 1 && len(p.files[q[0][0]].parts) == 1 do x.name = model.base_name(p.files[q[0][0]].path)
		else if len(q) > 1 do x.name = fmt.tprintf("%s (%d files)", x.name, len(q))
		append(&out, x)
	}
	if len(out) == 0 do for f in model.files_of(p, e.book) do append(&out, Mine{model.base_name(f.path), f.duration})
	return out[:]
}

@(private = "file")
marks_of :: proc(e: ^Entry) -> (marks: []model.Mark, timed: bool) {
	if e.from >= len(e.d.lists) do return
	x := e.d.lists[e.from]
	return x.marks, x.timed
}

@(private = "file")
same_length :: proc(e: ^Entry) -> bool {
	total := model.length_of(&app.p, e.book)
	return lookup.same(e.d.length, total) || lookup.same(e.d.length - e.d.intro, total)
}

@(private = "file")
lengths_of :: proc(e: ^Entry) -> (mine, theirs: []int) {
	l := mine_of(e)
	mine = make([]int, len(l), context.temp_allocator)
	for m, i in l do mine[i] = m.length
	marks, timed := marks_of(e)
	theirs = lookup.lengths(marks, timed ? e.d.length : 0, context.temp_allocator)
	return
}

// Whose chapters go with whose, and whether the files should rather be divided like the edition.
@(private = "file")
pair :: proc(e: ^Entry) {
	context.allocator = heap()
	mine, theirs := lengths_of(e)
	marks, timed := marks_of(e)
	delete(e.order)
	e.order = lookup.arrange(mine, marks, theirs, timed)
	e.count = app.now.count
	e.divide = timed && same_length(e) && len(marks) != len(mine) && lookup.agree(mine, theirs, e.order[:min(len(mine), len(e.order))]) < 80
}

// How well it fits in percent, if that can be told.
@(private = "file")
match :: proc(e: ^Entry) -> (share: int, known: bool) {
	marks, timed := marks_of(e)
	total := model.length_of(&app.p, e.book)
	if len(marks) == 0 || e.divide do return max(lookup.alike_length(e.d.length, total), lookup.alike_length(e.d.length - e.d.intro, total)), e.d.length > 0
	if !timed do return 0, false
	mine, theirs := lengths_of(e)
	return lookup.agree(mine, theirs, e.order[:min(len(mine), len(e.order))]), true
}

// Two books at a time, so the shops are not flooded.
@(private = "file")
keep_searching :: proc() {
	n := 0
	for e in find.list do if e.state == .Searching do n += 1
	for e in find.list do if n < 2 && e.state == .Ready {
		search(e)
		n += 1
	}
}

// ---------------------------------------------------------------- taking it all over
@(private = "file")
finish :: proc() {
	p := &app.p
	alone, back := find.alone, find.back
	push()
	set := 0
	clear_tips()
	for e in find.list {
		files := len(model.files_of(p, e.book))
		if files == 0 || e.skip do continue
		if e.state != .Fits && e.state != .Differs {
			if e.typed && strings.trim_space(e.title) != "" { // the real title, typed by hand
				if e.book != "" do model.name_book(p, e.book, strings.trim_space(e.title))
				if e.book == "" || len(p.books) == 1 do p.tags["title"] = strings.clone(strings.trim_space(e.title))
			}
			if !alone do add_tip(e.book, 0)
			continue
		}
		if !e.tags && !e.more && !e.pic && !e.chapters do continue
		use := lookup.Use{tags = e.tags, more = e.more, chapters = e.chapters, cover = e.pic ? e.cover : "", list = e.from, times = e.divide}
		marks, _ := marks_of(e)
		if e.chapters && !e.divide {
			if len(model.chapters_of(p, e.book)) == 0 do model.per_file(p, e.book)
			n := len(model.chapters_of(p, e.book))
			names, spare := make([]string, n, context.temp_allocator), make([dynamic]string, context.temp_allocator)
			for k, i in e.order do if k >= 0 && k < len(marks) {
				if i < n do names[i] = marks[k].name
				else do append(&spare, marks[k].name)
			}
			use.names, use.spare = names, spare[:]
		}
		_ = lookup.apply(p, e.book, e.r, e.d, use)
		if !alone && len(marks) > 0 do add_tip(e.book, e.chapters ? e.divide ? len(marks) : count_of(e) : len(marks))
		set += 1
	}
	title := len(find.list) == 1 ? find.list[0].r.tags["title"] : ""
	title = strings.clone(title, context.temp_allocator)
	stop_finding()
	if set == 0 && alone do unpush()
	else do changed()
	if alone {
		app.page = back
		if set > 0 do toast(fmt.tprintf("“%s” is set up", title), "Undo", do_undo)
		return
	}
	end_steps(.Flow)
	select("")
	if set > 0 do toast(fmt.tprintf("%d book%s set up. Check the chapters here.", set, plural(set)), "Undo", do_undo)
}

// Found chapters that are used.
@(private = "file")
count_of :: proc(e: ^Entry) -> (n: int) {
	for k in e.order do if k >= 0 do n += 1
	return
}

// ---------------------------------------------------------------- the page
@(private = "file")
decided :: proc(e: ^Entry) -> bool {return e.seen || e.state == .Fits}

find_view :: proc(r: kit.Rect) {
	p := &app.p
	kit.box(r, kit.BG)
	#reverse for e, i in find.list do if len(model.files_of(p, e.book)) == 0 || e.book == "" && len(p.books) > 0 { // removed in the meantime
		e.number = -1
		stop_pictures(&e.pics)
		ordered_remove(&find.list, i)
	}
	if len(find.list) == 0 {
		alone, back := find.alone, find.back
		stop_finding()
		if alone do app.page = back
		else do end_steps(.Files)
		return
	}
	keep_searching()
	find.at = clamp(find.at, 0, len(find.list) - 1)
	e := find.list[find.at]

	r := r
	f := foot(&r, "Only the title and author are sent, never your files.")
	next := -1
	for x, i in find.list do if i != find.at && !decided(x) && (next < 0 || next < find.at && i > find.at) do next = i
	label := next >= 0 ? "Next book" : find.alone ? "Use this" : "Continue: the flow"
	b := kit.button_width(label, .Right)
	if kit.button({f.x + f.w - b, f.y, b, 34}, label, .Right, .Main, on = e.state != .Searching && e.state != .Ready && !(find.alone && e.state == .Missing)) {
		e.seen = true
		if next >= 0 do find.at = next
		else {
			finish()
			return
		}
		find.scroll = {}
	}
	if find.alone {
		s := kit.button_width("Cancel")
		if kit.button({f.x + f.w - b - s - 8, f.y, s, 34}, "Cancel") {
			app.page = find.back
			stop_finding()
			return
		}
	} else {
		s := kit.button_width("Skip this book")
		if kit.button({f.x + f.w - b - s - 8, f.y, s, 34}, "Skip this book", tip = "Leave this book as it is") {
			find.count += 1
			e.number, e.seen, e.skip = find.count, true, true
			if e.state == .Searching || e.state == .Ready do e.state = .Missing
			if next >= 0 do find.at = next
			else {
				finish()
				return
			}
		}
	}

	// the books at the left
	W :: 372
	c := kit.Col{r.x + 14, 0, W - 14}
	c.y = kit.scroll_begin(&find.books, {r.x, r.y, W + 6, r.h}) + 14
	kit.heading(&c, len(find.list) > 1 ? "Books" : "Book")
	doomed := ""
	for x, i in find.list {
		q := kit.Rect{c.x, c.y, c.w, 72}
		c.y += 78
		on := i == find.at
		hot := kit.hovered(q)
		kit.box(q, on ? kit.mix(kit.CARD, kit.ACCENT, 0.16) : hot ? kit.CARD_HOT : kit.CARD, 9)
		if on do kit.frame(q, kit.ACCENT, 9, 2)
		if hot do kit.ui.cursor = .POINTER
		kit.text(book_title(x.book), q.x + 14, q.y + 17, kit.FG, 13.5, true, q.w - 64)
		kit.text(model.place_of(p, x.book), q.x + 14, q.y + 36, kit.DIM, 11.5, w = q.w - 64)
		word, tint := status(x)
		kit.text(word, q.x + 14, q.y + 55, tint, 12, true, q.w - 64)
		if bin(q.x + q.w - 40, q.y + 22, "Remove this book. Your files stay on disk.", book_title(x.book)) do doomed = x.book != "" ? x.book : "*"
		else if kit.clicked(q) && !kit.inside({q.x + q.w - 44, q.y, 44, q.h}, kit.ui.mouse) {
			find.at = i
			find.scroll = {}
		}
	}
	kit.scroll_end(&find.books, c.y + 8)
	if doomed == "*" do remove_all()
	else if doomed != "" do remove(doomed)
	if doomed != "" do return

	area := kit.Rect{r.x + W + 16, r.y + 14, r.w - W - 30, r.h - 28}
	kit.box(area, kit.PANEL, 12)
	draw_entry(e, {area.x + 22, area.y + 16, area.w - 44, area.h - 24})
}

@(private = "file")
status :: proc(e: ^Entry) -> (string, kit.Color) {
	if e.skip do return "Skipped", kit.DIM
	switch e.state {
	case .Ready: return "Waiting", kit.DIM
	case .Searching: return "Searching…", kit.ACCENT
	case .Fits, .Differs:
		share, known := match(e)
		s := known ? fmt.tprintf(", match %d%%", share) : ""
		if e.state == .Differs && !e.seen do return fmt.tprintf("Found, please check%s", s), kit.ACCENT
		return fmt.tprintf("%s%s", e.chapters ? "Found with chapters" : "Found", s), kit.GOOD
	case .Missing: return "Not found", kit.ACCENT
	}
	return "", kit.DIM
}

@(private = "file")
draw_entry :: proc(e: ^Entry, r: kit.Rect) {
	p := &app.p
	total := model.length_of(p, e.book)
	if e.count != app.now.count && (e.state == .Fits || e.state == .Differs) do pair(e) // the files changed in the meantime
	c := kit.Col{r.x, r.y, r.w}
	title := "Searching…"
	#partial switch e.state {
	case .Fits: title = "Found, and it fits your files"
	case .Differs:
		_, known := match(e)
		title = known ? "Found, but it does not fit your files" : "Found, but its lengths are not known"
	case .Missing: title = e.failed != "" && len(e.results) == 0 ? "The search did not work" : "Not found"
	}
	kit.text(title, c.x, c.y + 10, kit.FG, 17, true, c.w)
	c.y += 34

	// what to search for, and where
	b := kit.button_width("Search again", .Search)
	w := (c.w - b - 16) / 2
	x1, go1 := kit.field({c.x, c.y, w, 34}, &e.title, "find title")
	_, go2 := kit.field({c.x + w + 8, c.y, w, 34}, &e.author, "find author")
	if x1 do e.typed = true
	if e.title == "" do kit.text("Title", c.x + 11, c.y + 17, kit.fade(kit.FG, 0.35), 13)
	if e.author == "" do kit.text("Author", c.x + w + 19, c.y + 17, kit.fade(kit.FG, 0.35), 13)
	go := kit.button({c.x + c.w - b, c.y, b, 34}, "Search again", .Search, on = e.state != .Searching && strings.trim_space(e.title) != "") || go1 || go2
	c.y += 42
	kit.text("Search in", c.x, c.y + 16, kit.DIM, 12.5)
	places := make([]string, len(lookup.SOURCES), context.temp_allocator)
	for s, i in lookup.SOURCES do places[i] = s[1]
	if n, ok := kit.combo({c.x + 70, c.y, 170, 32}, places, e.source, name = "source"); ok do e.source, go = n, true
	key := lookup.SOURCES[e.source][0]
	x := c.x + 252
	if key == "auto" || key == "audible" {
		names := make([]string, len(lookup.STORES), context.temp_allocator)
		for s, i in lookup.STORES do names[i] = s[1]
		if n, ok := kit.combo({x, c.y, 150, 32}, names, find.store, name = "store"); ok do find.store, go = n, true
		x += 162
	}
	about := ""
	switch key {
	case "auto": about = "Audible and LibriVox first, then MusicBrainz"
	case "audible": about = "Most books, with chapters"
	case "librivox": about = "Free recordings of old books"
	case "musicbrainz": about = "Open database, mostly CDs"
	case "openlibrary": about = "Printed books: names, but no reader or lengths"
	}
	kit.text(about, x, c.y + 16, kit.DIM, 12, w = c.x + c.w - x)
	if go && e.state != .Searching {
		e.seen = false
		search(e)
	}
	c.y += 46

	v := kit.Rect{r.x - 4, c.y, r.w + 16, r.y + r.h - c.y}
	c.y = kit.scroll_begin(&find.scroll, v)
	c.x += 2
	c.w -= 6
	defer kit.scroll_end(&find.scroll, c.y + 8)
	switch e.state {
	case .Ready, .Searching:
		kit.text(key == "auto" ? "Looking in Audible, LibriVox and MusicBrainz" : fmt.tprintf("Looking in %s", places[e.source]), c.x, c.y + 60, kit.DIM, 14, w = c.w, align = .Center)
		c.y += 120
	case .Fits, .Differs:
		if e.list do draw_results(e, &c, total)
		else do draw_found(e, &c, total)
	case .Missing:
		if e.failed != "" do c.y += kit.paragraph(e.failed, c.x, c.y, c.w, kit.ACCENT, 12.5) + 8
		c.y += kit.paragraph("Correct the title, or search in another place.", c.x, c.y, c.w, kit.FG, 13) + 6
		if !find.alone do c.y += kit.paragraph("You can also go on. Flow then asks how many chapters this book has.", c.x, c.y, c.w, kit.DIM, 12.5) + 10
		if len(e.results) > 0 {
			kit.gap(&c, 8)
			kit.heading(&c, "Similar titles", "If one of these is your book, choose it.")
			draw_results(e, &c, total, false)
		}
	}
}

@(private = "file")
draw_results :: proc(e: ^Entry, c: ^kit.Col, total: int, back := true) {
	if back {
		b := kit.button_width("Back", .Left)
		if kit.button({c.x, c.y, b, 32}, "Back", .Left) do e.list = false
		kit.text(fmt.tprintf("Your files are %s long. Choose the edition you have.", hours(total)), c.x + b + 14, c.y + 16, kit.DIM, 12.5, w = c.w - b - 20)
		c.y += 42
	}
	for x, i in e.results {
		if edition_row({c.x, c.y, c.w, 84}, x, thumb(e.pics, i), total) {
			take(e, x)
			return
		}
		c.y += 90
	}
}

// A box to tick, as wide as its label. Returns whether it was changed.
@(private = "file")
tick :: proc(x: ^f32, y: f32, label, tip: string, value: ^bool, on := true) -> bool {
	w := kit.button_width(label, .Check)
	x^ += w + 8
	if kit.ui.record do append(&kit.ui.seen, kit.Seen{fmt.aprintf("<%s:%s>", label, value^ && on ? "on" : "off"), kit.overlap({x^ - w - 8, y, w, 32}, kit.ui.clip), kit.ui.layer})
	if !kit.button({x^ - w - 8, y, w, 32}, label, value^ && on ? .Check : .Close, value^ && on ? .Main : .Normal, tip, on, label) do return false
	value^ = !value^
	return true
}

@(private = "file")
draw_found :: proc(e: ^Entry, c: ^kit.Col, total: int) {
	t := e.r.tags
	H :: 132
	kit.box({c.x, c.y, c.w, H}, kit.BG, 10)
	cover: kit.Picture
	if e.cover != "" do cover = kit.picture_of(e.cover)
	kit.picture(cover, {c.x + 12, c.y + 12, H - 24, H - 24})
	x, w := c.x + H + 4, c.w - H - 20
	more := len(e.results) - 1
	bw: f32 = 0
	if more > 0 {
		s := fmt.tprintf("Other editions (%d)", more)
		bw = kit.button_width(s)
		if kit.button({c.x + c.w - bw - 12, c.y + 12, bw, 32}, s, name = "Other editions") do e.list, find.scroll = true, {}
	}
	kit.text(t["title"], x, c.y + 24, kit.FG, 15, true, w - bw - 10)
	by := t["author"]
	if t["narrator"] != "" do by = fmt.tprintf("%s, read by %s", by, t["narrator"])
	kit.text(by, x, c.y + 45, kit.DIM, 12.5, w = w - bw - 10)
	kit.text(strings.trim(fmt.tprintf("%s, %s", t["publisher"], t["year"]), ", "), x, c.y + 63, kit.DIM, 12, w = w - bw - 10)
	good := same_length(e)
	kit.text(fmt.tprintf("From %s. %s", e.r.source, e.d.length > 0 ? fmt.tprintf("%s long, your files %s", hours(e.d.length), hours(total)) : "Length not known"),
		x, c.y + 84, good ? kit.GOOD : kit.ACCENT, 12.5, w = w)
	share, known := match(e)
	kit.text(known ? fmt.tprintf("Match %d%%", share) : "Match not known", x, c.y + 109, known && share >= 80 ? kit.GOOD : kit.ACCENT, 15, true)
	c.y += H + 14

	kit.text("Take over", c.x, c.y + 16, kit.FG, 13, true)
	tx := c.x + 78
	tick(&tx, c.y, "Main tags", "Title, author, reader and series", &e.tags)
	tick(&tx, c.y, "More tags", "Year, publisher, language and description", &e.more)
	tick(&tx, c.y, "Cover", e.cover != "" ? "The picture of this edition" : "This edition has no picture", &e.pic, e.cover != "")
	marks, timed := marks_of(e)
	tick(&tx, c.y, "Chapters", len(marks) > 0 ? "The names, or the places where chapters start" : "No source has the chapters of this edition", &e.chapters, len(marks) > 0)
	c.y += 46
	if len(marks) == 0 {
		kit.paragraph("No source has the chapters of this edition. Yours stay as they are.", c.x, c.y, c.w, kit.DIM, 12.5)
		c.y += 24
		return
	}
	mine := mine_of(e)
	half := (c.w - 8) / 2
	if timed {
		if kit.choice({c.x, c.y, half, 58}, "Compare with my chapters", fmt.tprintf("%d of mine, %d found. The names go to mine.", len(mine), len(marks)), !e.divide) && e.divide do e.divide = false
		if kit.choice({c.x + half + 8, c.y, half, 58}, "Divide my files like this", good ? fmt.tprintf("Chapters start where they do here: %d", len(marks)) : "Only if the recording is the same", e.divide) && !e.divide do e.divide = true
		c.y += 68
	}
	if len(e.d.lists) > 1 {
		names := make([]string, len(e.d.lists), context.temp_allocator)
		for s, i in e.d.lists do names[i] = s.label
		kit.text("Names from", c.x, c.y + 16, kit.DIM, 12.5)
		if n, ok := kit.combo({c.x + 82, c.y, min(330, half), 32}, names, e.from, name = "names from"); ok {
			e.from = n
			pair(e)
			return
		}
	}
	if !e.divide {
		bw := kit.button_width("Match again")
		if kit.button({c.x + c.w - bw, c.y, bw, 32}, "Match again", tip = "Compare the lengths anew, and take back what you moved") {
			pair(e)
			e.divide = false
		}
	}
	if !e.divide || len(e.d.lists) > 1 do c.y += 44
	old := kit.ui.alpha
	if !e.chapters do kit.ui.alpha *= 0.5
	if e.divide do draw_starts(e, c, marks)
	else do draw_pairs(e, c, mine, marks, timed)
	kit.ui.alpha = old
}

@(private = "file")
LINE :: 34

// Where each found chapter would start.
@(private = "file")
draw_starts :: proc(e: ^Entry, c: ^kit.Col, marks: []model.Mark) {
	cf := c.x + c.w * 0.6
	total := model.length_of(&app.p, e.book)
	cut := abs(e.d.length - e.d.intro - total) < abs(e.d.length - total) ? e.d.intro : 0
	kit.text("START", c.x + 44, c.y + 8, kit.DIM, 11, true)
	kit.text("CHAPTER", c.x + 120, c.y + 8, kit.DIM, 11, true)
	kit.text("IN YOUR FILE", cf, c.y + 8, kit.DIM, 11, true)
	c.y += 22
	files := model.files_of(&app.p, e.book)
	for m, i in marks {
		q := kit.Rect{c.x, c.y, c.w, LINE - 4}
		c.y += LINE
		if q.y > kit.ui.clip.y + kit.ui.clip.h || c.y < kit.ui.clip.y do continue
		at := max(0, m.start - cut)
		kit.box(q, kit.CARD, 6)
		mid := q.y + q.h / 2
		kit.text(fmt.tprint(i + 1), c.x + 6, mid, kit.DIM, 12, w = 28, align = .Right)
		kit.text(model.clock(at), c.x + 44, mid, kit.DIM, 12.5)
		kit.text(m.name, c.x + 120, mid, kit.FG, 13, w = cf - c.x - 132)
		pos, name := 0, "After the end of your files"
		for f in files {
			if at < pos + f.duration {
				name = fmt.tprintf("%s, %s", model.base_name(f.path), model.clock(at - pos))
				break
			}
			pos += f.duration
		}
		kit.text(name, cf, mid, kit.DIM, 12, w = c.x + c.w - cf - 10)
	}
}

@(private = "file")
Held :: struct {
	at:   int,
	from: kit.Vec,
	live: bool,
}
@(private = "file")
held := Held{at = -1}

// My chapters at the left, the found ones at the right. Those can be dragged to another row or taken out.
@(private = "file")
draw_pairs :: proc(e: ^Entry, c: ^kit.Col, mine: []Mine, marks: []model.Mark, timed: bool) {
	u := kit.ui
	_, theirs := lengths_of(e)
	half := c.w * 0.41
	right := c.x + half + 26
	kit.text("YOURS", c.x + 40, c.y + 8, kit.DIM, 11, true)
	kit.text("FOUND", right + 12, c.y + 8, kit.DIM, 11, true)
	c.y += 22
	top := c.y
	n := max(len(mine), len(e.order))
	gone, to := -1, -1
	for i in 0 ..< n {
		y := c.y
		c.y += LINE
		if y > u.clip.y + u.clip.h || c.y < u.clip.y do continue
		mid := y + (LINE - 4) / 2
		k := i < len(e.order) ? e.order[i] : -1
		has := k >= 0 && k < len(marks)
		kit.text(fmt.tprint(i + 1), c.x, mid, kit.DIM, 12, w = 28, align = .Right)
		if i < len(mine) {
			q := kit.Rect{c.x + 34, y, half - 34, LINE - 4}
			kit.box(q, kit.CARD, 6)
			kit.text(mine[i].name, q.x + 8, mid, kit.FG, 12.5, w = q.w - 84)
			kit.text(model.clock(mine[i].length), q.x + q.w - 70, mid, kit.DIM, 12, w = 62, align = .Right)
		}
		fits := has && i < len(mine) && lookup.near(mine[i].length, theirs[k])
		q := kit.Rect{right, y, c.x + c.w - right, LINE - 4}
		hot := has && kit.hovered(q)
		tint := !has || i >= len(mine) || !timed ? kit.CARD : fits ? kit.mix(kit.CARD, kit.GOOD, 0.14) : kit.mix(kit.CARD, kit.BAD, 0.3)
		if has && i < len(mine) && timed do kit.draw_icon(fits ? .Check : .Warn, {right - 19, mid - 6, 12, 12}, fits ? kit.GOOD : kit.BAD)
		old := u.alpha
		if held.live && held.at == i do u.alpha *= 0.35
		kit.box(q, hot && !held.live ? kit.mix(tint, kit.FG, 0.08) : tint, 6)
		if has {
			kit.text(marks[k].name, q.x + 12, mid, kit.FG, 12.5, w = q.w - 178)
			note := i >= len(mine) ? "waits in Flow" : timed ? model.clock(theirs[k]) : "length not known"
			kit.text(note, q.x + q.w - 160, mid, kit.DIM, 12, w = 122, align = .Right)
			if kit.button({q.x + q.w - 31, y + 1, 28, 28}, "", .Close, .Flat, "Leave this one out. The next ones move up.", name = fmt.tprintf("leave out %d", i + 1)) do gone = i
			else if hot && u.mouse.x < q.x + q.w - 34 {
				u.cursor = .MOVE
				if u.pressed && u.active == 0 do held = {i, u.mouse, false}
			}
		} else do kit.text("Keeps its name", q.x + 12, mid, kit.fade(kit.FG, 0.4), 12)
		u.alpha = old
	}
	if gone >= 0 {
		ordered_remove(&e.order, gone)
		return
	}
	if held.at < 0 do return
	if d := u.mouse - held.from; u.down && abs(d.x) + abs(d.y) > 6 do held.live = true
	if held.live {
		to = clamp(int((u.mouse.y - top) / LINE), 0, len(e.order) - 1)
		y := top + f32(to) * LINE
		kit.frame({right, y, c.x + c.w - right, LINE - 4}, kit.ACCENT, 6, 2)
		u.cursor = .MOVE
	}
	if u.released || !u.down {
		h := held
		held = {at = -1}
		if h.live && u.released && h.at < len(e.order) && to != h.at {
			k := e.order[h.at]
			ordered_remove(&e.order, h.at)
			inject_at(&e.order, to, k)
		}
	}
}

// A row is being dragged.
find_dragging :: proc() -> bool {return held.live}
