package main

// Encoding: what the finished books are made of, and what that means for the files. It opens in the list of files.
// Also the steps while books are added.

import "core/audio"
import "core/encoders"
import "core/model"
import "core:fmt"
import "core:slice"
import "core:strings"
import "kit"

BITRATES := []int{0, 32, 48, 64, 96, 128, 192, 256}

@(private = "file")
FORMATS := [?][2]string{{"auto", "Automatic"}, {"mp3", "MP3"}, {"m4b", "M4B audiobook"}, {"opus", "Opus"}, {"mka", "FLAC, lossless"}}

// Quick choices for speech. The bitrate is for the whole sound, not per channel.
@(private = "file")
Quick :: struct {
	title, text: string,
	kbps:        int,
	mono:        bool,
}
@(private = "file")
QUICK := [?]Quick{{"Small", "32 kbit/s, mono", 32, true}, {"Speech", "64 kbit/s, mono", 64, true}, {"High", "128 kbit/s", 128, false}}

// ---------------------------------------------------------------- what each choice would do
@(private = "file")
Guess :: struct {
	count: int, // of the project
	book:  string,
	out:   model.Out,
	n:     [len(FORMATS)][2]int,
}
@(private = "file")
guesses: [2]Guess // for the page and for the window of one book

// Copied and converted files if these were the settings; for one book, or for everything that follows the shared ones.
@(private = "file")
would :: proc(out: model.Out, book: string) -> (copied, converted: int) {
	q := app.p
	q.out = out
	if book != "" {
		one := model.single(&app.p, book)
		one.out = out
		one.out.apart = false
		return audio.tally(&one)
	}
	return audio.tally(&q)
}

@(private = "file")
guessed :: proc(out: model.Out, book: string) -> ^Guess {
	g := &guesses[book != "" ? 1 : 0]
	if g.count == app.now.count && g.book == book && g.out == out do return g
	g^ = {count = app.now.count, book = book, out = out}
	for f, i in FORMATS {
		o := out
		o.format = f[0]
		g.n[i].x, g.n[i].y = would(o, book)
	}
	return g
}

@(private = "file")
effect :: proc(copied, converted: int) -> (string, kit.Color) {
	if converted == 0 do return "nothing converted", kit.GOOD
	return copied == 0 ? "all converted" : fmt.tprintf("%d converted", converted), kit.ACCENT
}

// Settings for these plans in three columns: format, encoder, quality. Returns true when out was changed; the
// caller keeps the undo step.
@(private = "file")
settings :: proc(a, b, c: ^kit.Col, out: ^model.Out, plans: []audio.Plan, book: string, use: proc(key: string)) -> (changed: bool) {
	kit.heading(a, "Format")
	g := guessed(out^, book)
	for f, i in FORMATS {
		title := f[1]
		if i == 0 do title = book == "" && model.apart(&app.p) ? "Automatic, for each book" : "Automatic"
		s, tint := effect(g.n[i].x, g.n[i].y)
		if kit.row_choice(a, title, "", out.format == f[0], s, tint) && out.format != f[0] do out.format, changed = f[0], true
	}
	kit.heading(b, "Encoder")
	keep := out.copy
	if kit.row_switch(b, "Keep original sound", "Never re-encodes a file that already fits", &keep) do out.copy, changed = keep, true

	some, whole: ^audio.Plan // one that converts at all, one that converts everything
	kinds := make([dynamic]string, context.temp_allocator)
	for &pl in plans {
		if pl.converted == 0 do continue
		if some == nil do some = &pl
		if pl.copied == 0 && pl.format != "mka" && whole == nil do whole = &pl
		if !slice.contains(kinds[:], pl.format) do append(&kinds, pl.format)
	}
	kit.heading(c, "Quality")
	if some == nil {
		kit.row(b, "No encoder needed", "Every file is copied untouched.", 0, .Check, kit.GOOD)
		kit.row(c, "As it is", "To change the quality anyway, turn off “Keep original sound”.")
		return
	}
	for k in kinds do switch k {
	case "mp3": kit.row(b, "Encoder: LAME MP3 (built in)", "Plays everywhere. The known patents have run out.")
	case "opus": kit.row(b, "Encoder: Opus (built in)", "Made for speech and music, free of royalties")
	case "mka": kit.row(b, "Encoder: FLAC (built in)", "Nothing of the sound is lost")
	case "m4b":
		more := app.now.more_aac || out.encoder != "ffmpeg"
		if !more do kit.row(b, "Encoder: AAC-LC (built in)", "Plays on practically every device")
		else do encoder_choice(b, out, plans, use)
		if kit.row_switch(b, "More kinds of AAC", "HE-AAC and xHE-AAC with your own encoder, at your own risk", &more) do more_aac(more, use)
	}
	if whole == nil {
		if some.format != "mka" do kit.row(c, "Quality: like the copied files", "So the whole book sounds the same")
		return
	}
	if whole.encoder == "exhale" {
		list := make([]string, len(encoders.PRESETS), context.temp_allocator)
		cur := 0
		for x, i in encoders.PRESETS {
			list[i] = fmt.tprintf("Preset %s, %d kbit/s stereo", x.key, x.kbps)
			if x.key == out.preset do cur = i
		}
		if n, ok := kit.row_combo(c, "Bitrate", list, cur, "Mono needs about half"); ok do out.preset, changed = encoders.PRESETS[n].key, true
	} else {
		third := (c.w - 12) / 3
		for q, i in QUICK {
			on := out.bitrate == q.kbps && out.mono == q.mono
			if kit.choice({c.x + f32(i) * (third + 6), c.y, third, 64}, q.title, q.text, on) && !on do out.bitrate, out.mono, changed = q.kbps, q.mono, true
		}
		c.y += 70
		list := make([]string, len(BITRATES), context.temp_allocator)
		for b, i in BITRATES do list[i] = b == 0 ? "Automatic" : fmt.tprintf("%d kbit/s", b)
		if out.bitrate == 0 do list[0] = fmt.tprintf("Automatic (now %d kbit/s)", whole.kbps)
		cur, _ := slice.linear_search(BITRATES, out.bitrate)
		if n, ok := kit.row_combo(c, "Bitrate", list, max(0, cur)); ok do out.bitrate, changed = BITRATES[n], true
	}
	mono := out.mono
	if kit.row_switch(c, "Mono", "Half the size, fine for one voice", &mono) do out.mono, changed = mono, true
	return
}

@(private = "file")
encoder_choice :: proc(c: ^kit.Col, out: ^model.Out, plans: []audio.Plan, use: proc(key: string)) {
	list := make([]string, len(encoders.CHOICES), context.temp_allocator)
	cur := 0
	for x, i in encoders.CHOICES {
		list[i] = x.label
		if x.key == out.encoder do cur = i
	}
	tool, sub := encoders.CHOICES[cur].tool, ""
	for pl in plans do if pl.format == "m4b" && pl.converted > 0 && out.encoder != "ffmpeg" && pl.encoder == "ffmpeg" do sub = "Can only be used when every file is converted"
	if sub == "" && tool != "" && app.now.tools[tool] == "" do sub = fmt.tprintf("Your %s is not set up yet", tool)
	if n, ok := kit.row_combo(c, "Encoder", list, cur, sub); ok do pick_encoder(encoders.CHOICES[n].key, use)
	if kit.row_button(c, "Your own encoders", "Use fdkaac or exhale from your computer", "Set up…") do own_encoders()
}

// ---------------------------------------------------------------- the panel in the list
BOOK_NAMES := []string{"prefix", "first", "plain"}

// How books show in the one list of chapters most players have.
names_of_books :: proc(c: ^kit.Col) {
	out := &app.p.out
	one := app.p.books[0].name != "" ? app.p.books[0].name : "Book"
	cur, _ := slice.linear_search(BOOK_NAMES, out.names)
	if n, ok := kit.row_combo(c, "Chapters shown as", {fmt.tprintf("%s: Chapter 1", one), "Book on its first chapter", "Chapter name only"}, cur); ok do put(&out.names, BOOK_NAMES[n])
	kit.gap(c, 8)
}

// The gear: opens the settings of a book in the list, or closes them.
book_encoding :: proc(book: string) {
	p := &app.p
	key := !model.apart(p) || model.book_at(p, book) < 0 ? "*" : book
	if app.page == .Files && app.encoding == key {
		app.encoding = ""
		return
	}
	open_encoding(key)
	if key == "*" && book != "*" && len(p.books) > 1 do toast("In one file, all books have the same encoding.")
}

open_encoding :: proc(key: string) {
	app.page = .Files
	app.encoding = strings.clone(key)
	if len(app.p.books) > 1 do app.reveal = app.encoding
}

@(private = "file")
tall: f32 // of the panel, as it was drawn last

@(private = "file")
use_encoder :: proc(key: string) {
	p := &app.p
	i := model.book_at(p, app.encoding)
	if i < 0 {
		if p.out.encoder != key do put(&p.out.encoder, key)
		return
	}
	push()
	b := &p.books[i]
	if !b.own do b.out = p.out
	b.own, b.out.apart = true, false
	b.out.encoder = strings.clone(key)
	changed()
	show_converted()
}

// The settings of app.encoding in three columns. Returns how much room they took.
encoding_panel :: proc(x, y, w: f32) -> f32 {
	p := &app.p
	i := app.encoding == "*" ? -1 : model.book_at(p, app.encoding)
	book := i >= 0 ? app.encoding : ""
	h := tall > 0 ? tall : 330
	kit.box({x, y, w, h}, kit.PANEL, 10)
	kit.frame({x, y, w, h}, kit.EDGE, 10)

	mid, end := y + 25, x + w - 12
	close := kit.button_width("Done", .Check)
	end -= close
	if kit.button({end, y + 9, close, 32}, "Done", .Check, tip = "Close these settings") {
		app.encoding = ""
		return 0
	}
	some := false
	for b in p.books do if b.own do some = true
	if i >= 0 {
		b := &p.books[i]
		n := kit.button_width("Use for all books")
		end -= n + 8
		if kit.button({end, y + 9, n, 32}, "Use for all books", tip = "Every book gets these settings") {
			push()
			if b.own do p.out = b.out
			p.out.apart = true
			for &q in p.books do q.own, q.out = false, {}
			changed()
			show_converted()
			return h
		}
		n = kit.button_width("Same as all books")
		end -= n + 8
		if kit.button({end, y + 9, n, 32}, "Same as all books", tip = "Take back the settings of its own", on = b.own) {
			push()
			b.own, b.out = false, {}
			changed()
			show_converted()
			return h
		}
	}
	title := i >= 0 ? "Encoding of this book" : len(p.books) > 1 ? "Encoding of all books" : "Encoding"
	kit.text(title, x + 16, mid, kit.FG, 14, true)
	tx := x + 28 + kit.width(title, 14, true)
	sub := i >= 0 ? p.books[i].own ? "It has settings of its own." : "Now the same as all books. A change here is only for this one." : some && model.apart(p) ? "Books with settings of their own keep them." : "The list below follows every change at once."
	kit.text(sub, tx, mid, kit.DIM, 12, w = end - tx - 10)

	third := (w - 32 - 28) / 3
	top := y + 52
	a, b, c := kit.Col{x + 16, top, third}, kit.Col{x + 30 + third, top, third}, kit.Col{x + 44 + 2 * third, top, third}
	plans := make([dynamic]audio.Plan, context.temp_allocator)
	if i >= 0 do append(&plans, plan_of(book))
	else {
		for id, pl in app.now.plans {
			k := model.book_at(p, id)
			if k < 0 || !p.books[k].own do append(&plans, pl)
		}
		slice.sort_by(plans[:], proc(a, b: audio.Plan) -> bool {return a.format < b.format}) // a map has no order of its own
	}
	out := i >= 0 ? model.out_of(p, book) : p.out
	if settings(&a, &b, &c, &out, plans[:], book, use_encoder) {
		push()
		if i >= 0 {
			q := &p.books[i]
			q.own, q.out = true, out
			q.out.apart = false
		} else do p.out = out
		changed()
		show_converted()
	}
	if i < 0 && len(p.books) > 1 && !p.out.apart do names_of_books(&c)
	h2 := max(a.y, b.y, c.y) - y + 8
	if abs(h2 - tall) > 0.5 {
		tall = h2
		kit.ui.again = max(kit.ui.again, 2)
	}
	return h
}

// ---------------------------------------------------------------- the steps while adding books
STEPS_H :: 40

steps_bar :: proc(r: kit.Rect) {
	kit.box(r, kit.BG)
	kit.box({r.x, r.y + r.h - 1, r.w, 1}, kit.EDGE)
	now := app.page == .Files ? 1 : app.page == .Find ? 2 : 0
	x, mid := r.x + 16, r.y + r.h / 2
	for s, i in ([]string{"Read files", "Files and encoding", "Search tags", "Flow"}) {
		if i > 0 {
			kit.text("›", x, mid, kit.DIM, 13)
			x += 16
		}
		done := i == 0 || i < now
		label := done ? s : fmt.tprintf("%d. %s", i, s)
		w := kit.width(label, 13, true)
		q := kit.Rect{x - 4, r.y + 4, w + 30, r.h - 8}
		if done do kit.draw_icon(.Check, {x, mid - 6, 12, 12}, kit.GOOD)
		else do w -= 18
		kit.text(label, done ? x + 18 : x, mid, i == now && now > 0 ? kit.ACCENT : done ? kit.GOOD : kit.DIM, 13, i == now || done)
		if i == 1 && now != 1 && kit.clicked(q) do app.page = .Files
		x += w + 34
	}
	b := kit.button_width("Skip these steps", .Close)
	if kit.button({r.x + r.w - b - 12, r.y + 4, b, 32}, "Skip these steps", .Close, .Flat, "Your files are already in the list") do end_steps(.Files)
}

// The bar at the bottom of a step. Returns the room for buttons, and takes the bar off the page.
foot :: proc(r: ^kit.Rect, note: string) -> kit.Rect {
	H :: 54
	r.h -= H
	q := kit.Rect{r.x, r.y + r.h, r.w, H}
	kit.box(q, kit.PANEL)
	kit.box({q.x, q.y, q.w, 1}, kit.EDGE)
	kit.text(note, q.x + 16, q.y + H / 2, kit.DIM, 12, w = q.w * 0.55)
	return {q.x + 14, q.y + 10, q.w - 28, 34}
}

// Under the list, while books are being added.
files_foot :: proc(r: ^kit.Rect) {
	n := app.now.converted
	f := foot(r, n == 0 ? "Nothing is re-encoded. Go on, or export right away." :
		fmt.tprintf("%d file%s re-encoded. The gear of a book changes that.", n, n == 1 ? " is" : "s are"))
	b := kit.button_width("Continue: search the tags", .Right)
	if kit.button({f.x + f.w - b, f.y, b, 34}, "Continue: search the tags", .Right, .Main) do start_finding()
}

begin_steps :: proc(news: []string) {
	close_export()
	if !app.steps do clear(&app.news)
	for n in news do append(&app.news, strings.clone(n))
	app.steps, app.page = true, .Files
	if len(app.p.books) > 1 do for n in news { // only what needs a look is open
		if converted_in(n) == 0 do app.shut[strings.clone(n)] = true
		else do delete_key(&app.shut, n)
	}
	if len(news) > 0 && len(news) < len(app.p.books) do app.reveal = strings.clone(news[0])
}

end_steps :: proc(to: Page) {
	app.steps, app.page = false, to
	clear(&app.news)
}
