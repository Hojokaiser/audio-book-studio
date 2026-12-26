package main

// The Files page: books with their files, what each file is now, what becomes of it, and where it leads.
// The gear of a book opens its encoding right under its row.

import "core/audio"
import "core/encoders"
import "core/model"
import "core:fmt"
import "core:slice"
import "core:strings"
import "kit"

@(private = "file")
LINE :: 48
@(private = "file")
BOOK :: 50
@(private = "file")
TITLES :: 30

@(private = "file")
Held :: struct {
	id:   string,
	grab: f32,
	from: kit.Vec,
	live: bool,
}
@(private = "file")
held: Held
@(private = "file")
scroll: kit.Scroll
@(private = "file")
shown: string // the selection the list last scrolled to

// The red button at the end of a row.
bin :: proc(x, y: f32, tip, name: string) -> bool {
	if kit.ui.record do append(&kit.ui.seen, kit.Seen{fmt.aprintf("(bin %s)", name), kit.overlap({x, y, 28, 28}, kit.ui.clip), kit.ui.layer})
	return kit.button({x, y, 28, 28}, "", .Trash, .Danger, tip, name = name)
}

// book "*": the settings all books share
gear :: proc(x, y: f32, book: string) {
	all := book == "*"
	if kit.ui.record do append(&kit.ui.seen, kit.Seen{fmt.aprintf("(gear %s)", all ? "all books" : book_title(book)), kit.overlap({x, y, 28, 28}, kit.ui.clip), kit.ui.layer})
	if kit.button({x, y, 28, 28}, "", .Cog, app.encoding != "" && (app.encoding == book || book == "" && app.encoding == "*") ? .Main : .Normal, all ? "Encoding of all books" : "Encoding of this book", name = book) do book_encoding(book)
}

// Does the file match what is looked for: its name, folder, book or chapters?
matches :: proc(f: model.File) -> bool {
	if app.filter == "" do return true
	want := strings.to_lower(app.filter, context.temp_allocator)
	has :: proc(s, want: string) -> bool {return strings.contains(strings.to_lower(s, context.temp_allocator), want)}
	if has(f.path, want) || has(book_title(f.book), want) do return true
	for a in f.parts do if i := model.chapter_at(&app.p, a.chapter); i >= 0 && has(app.p.chapters[i].name, want) do return true
	return false
}

matches_chapter :: proc(c: model.Chapter) -> bool {
	if app.filter == "" do return true
	if strings.contains(strings.to_lower(c.name, context.temp_allocator), strings.to_lower(app.filter, context.temp_allocator)) do return true
	for q in app.now.parts[c.id] do if matches(app.p.files[q[0]]) do return true
	return false
}

// Buttons above Files and Flow.
tool_bar :: proc(r: kit.Rect) {
	kit.box(r, kit.BG)
	kit.box({r.x, r.y + r.h - 1, r.w, 1}, kit.EDGE)
	p := &app.p
	x := r.x + 14
	tool :: proc(x: ^f32, y: f32, label: string, i: kit.Icon, tip: string, on := true) -> bool {
		w := kit.button_width(label, i)
		x^ += w + 6
		return kit.button({x^ - w - 6, y + 8, w, 32}, label, i, .Normal, tip, on, label)
	}
	if tool(&x, r.y, len(p.books) > 0 ? "Add file to book" : "Add file", .Plus, "Add audio files to the chosen book") do add_files_now()
	names := []string{"Clear chapters, the files stay", "Clear books, the files stay"}
	w := kit.button_width("Clear", .Down)
	if n, ok := kit.menu_button({x, r.y + 8, w, 32}, "Clear", .Down, names[:len(p.books) > 0 ? 2 : 1]); ok do clear_some(n == 1)
	x += w + 6
	if tool(&x, r.y, "Search tags", .Search, "Look all books up: tags, cover and chapters") do search_books()
	if tool(&x, r.y, "Set up chapters", .Flow, "Choose how many chapters a book has") do ask_chapters("")
	if tool(&x, r.y, "Names", .List, "Change all chapter names at once", len(p.chapters) > 0) do names_view()
	if tool(&x, r.y, "Sort", .Sort, "Sort files by name") do sort_files()
	if tool(&x, r.y, "Overview", .Info, "The whole project, and hints") {
		on := !app.overview
		select("")
		app.overview = on
	}
	fw := min(300, r.x + r.w - 14 - x - 8)
	if fw < 110 do return
	q := kit.Rect{r.x + r.w - 14 - fw, r.y + 8, fw, 32}
	_, go := kit.field(q, &app.filter, "find")
	if app.filter == "" do kit.text("Find a file, folder or chapter", q.x + 11, q.y + 16, kit.fade(kit.FG, 0.4), 12.5, w = q.w - 20)
	else if kit.button({q.x + q.w - 30, q.y + 2, 28, 28}, "", .Close, .Flat, "Show everything", name = "clear find") do app.filter = ""
	if go do next_match()
}

// Enter in the search box: on to the next file that matches.
@(private = "file")
next_match :: proc() {
	p := &app.p
	n, from := len(p.files), model.file_at(p, app.sel)
	for k in 1 ..= n do if f := p.files[(from + k + n) % n]; matches(f) {
		select(f.id)
		if app.page == .Flow do show_selected()
		return
	}
	toast("Nothing matches")
}

// One file for each book, or one for all. Asks first if joining them costs quality.
@(private = "file")
join_as :: proc(apart: bool) {
	p := &app.p
	if p.out.apart == apart do return
	@(static) want: bool
	want = apart
	use :: proc() {
		push()
		model.set_apart(&app.p, want)
		encoders.keep_setting("export_as", want ? "books" : "one")
		changed()
		show_converted()
	}
	q := p^
	q.out.apart = apart
	_, n := audio.tally(&q)
	more := n - app.now.converted
	if more <= 0 {
		use()
		return
	}
	@(static) b := []string{"Cancel", "Convert them"}
	ask({apart ? "Convert more files?" : "Join all books into one file?", fmt.tprintf("%d more file%s must be converted for this%s. %d of %d files stay untouched.", more, plural(more),
		apart ? "" : ", because everything in one file needs the same encoding", len(p.files) - n, len(p.files)), b, 1, proc(i: int) {if i == 1 do use()}})
}

// Everything in one row: how the books are written, the shared encoding, and the button that removes it all.
all_row :: proc(r: kit.Rect) {
	p, d := &app.p, &app.now
	kit.box(r, kit.PANEL, 9)
	kit.frame(r, kit.EDGE, 9)
	mid := r.y + r.h / 2
	kit.text("All books", r.x + 14, mid, kit.FG, 13.5, true)
	a, b := kit.button_width("File per book"), kit.button_width("One file for all")
	x := r.x + 100
	kit.box({x, mid - 16, a + b + 6, 32}, kit.FIELD, 8)
	if kit.button({x + 3, mid - 13, a, 26}, "File per book", style = p.out.apart ? .Main : .Flat, tip = "Every book becomes a file of its own") do join_as(true)
	if kit.button({x + 3 + a, mid - 13, b, 26}, "One file for all", style = p.out.apart ? .Flat : .Main, tip = "All books in one file, one after the other") do join_as(false)
	x += a + b + 20
	end := r.x + r.w - 40
	s := fmt.tprintf("%d books, %d files, %s%s", len(p.books), len(p.files), model.clock(model.length_of(p)), d.known ? fmt.tprintf(", about %s", bytes(d.later)) : "")
	kit.text(s, x, mid - 8, kit.DIM, 12, w = end - 54 - x, align = .Right)
	kit.text(d.converted == 0 ? "No re-encoding" : fmt.tprintf("%d untouched, %d re-encoded", d.copied, d.converted), x, mid + 8, d.converted == 0 ? kit.GOOD : kit.ACCENT, 12, true, end - 54 - x, .Right)
	gear(end - 40, mid - 14, "*")
	if bin(end, mid - 14, "Remove everything. Your files stay on disk.", "all books") do remove_all()
}

// How many files of a book are converted, and what they are now: "MP3" or "MP3/AAC".
@(private = "file")
state_of :: proc(book: string) -> (n, all: int, kinds: string) {
	seen := make([dynamic]string, context.temp_allocator)
	for f in app.p.files do if f.book == book {
		all += 1
		if app.now.why[f.id] != "" do n += 1
		k := audio.describe(f)
		if i := strings.index_byte(k, ','); i >= 0 do k = k[:i]
		if !slice.contains(seen[:], k) do append(&seen, k)
	}
	kinds = len(seen) > 2 ? "Mixed" : strings.join(seen[:], "/", context.temp_allocator)
	return
}

converted_in :: proc(book: string) -> int {
	n, _, _ := state_of(book)
	return n
}

// Books with files to convert open by themselves, so everyone sees which and why.
show_converted :: proc() {for b in app.p.books do if converted_in(b.id) > 0 do delete_key(&app.shut, b.id)}

// The title row of a book: folder, encoding, gear and bin. Returns whether its place outside the buttons was pressed.
book_row :: proc(r: kit.Rect, id: string, fold: bool) -> (pressed: bool) {
	p, u := &app.p, kit.ui
	mid := r.y + r.h / 2
	kit.box(r, kit.mix(kit.BG, COLOR[.Book], 0.26), 9)
	if app.sel == id && id != "" do kit.frame(r, COLOR[.Book], 9, 2)
	x := r.x + 14
	if fold {
		shut := folded(id, false)
		if kit.ui.record do append(&kit.ui.seen, kit.Seen{fmt.aprintf("(fold %s)", book_title(id)), kit.overlap({r.x + 6, mid - 14, 28, 28}, kit.ui.clip), kit.ui.layer})
		if kit.button({r.x + 6, mid - 14, 28, 28}, "", shut ? .Right : .Down, .Flat, shut ? "Show its files" : "Hide its files", name = fmt.tprintf("fold %s", id)) do fold_book(id)
		x = r.x + 42
	}
	end := r.x + r.w - 40
	doomed := bin(end, mid - 14, "Remove this book. Your files stay on disk.", book_title(id))
	gear(end - 40, mid - 14, id)
	n, all, kinds := state_of(id)
	W :: 230
	i := model.book_at(p, id)
	own := i >= 0 && p.books[i].own && model.apart(p)
	kit.text(fmt.tprintf("%s → %s%s", kinds, short(plan_of(id)), own ? " (own)" : ""), end - 54 - W, mid - 8, kit.FG, 12.5, w = W, align = .Right)
	kit.text(n == 0 ? "No re-encoding" : fmt.tprintf("%d of %d re-encoded", n, all), end - 54 - W, mid + 9, n == 0 ? kit.GOOD : kit.ACCENT, 12, true, W, .Right)
	room := end - 68 - W - x
	kit.text(book_title(id), x, mid - 8, kit.FG, 13.5, true, room)
	kit.text(fmt.tprintf("%d file%s, %s   %s", all, plural(all), model.clock(model.length_of(p, id)), model.place_of(p, id)), x, mid + 10, kit.DIM, 11.5, w = room)
	pressed = kit.hovered({x, r.y, end - 50 - x, r.h}) && u.pressed && u.active == 0
	if doomed {
		if id == "" do remove_all()
		else do remove(id)
	}
	return
}

bytes :: proc(n: f64) -> string {
	return n >= 1e9 ? fmt.tprintf("%.2f GB", n / 1e9) : n >= 1e7 ? fmt.tprintf("%.0f MB", n / 1e6) : fmt.tprintf("%.1f MB", n / 1e6)
}

// leads: with the column of chapters
list_view :: proc(r: kit.Rect, leads: bool) {
	p, u := &app.p, kit.ui
	kit.box(r, kit.BG)
	x, w := r.x + 14, r.w - 28
	y := r.y + 8
	if len(p.books) > 1 {
		all_row({x, y, w, 40})
		if len(p.files) == 0 do return
		y += 46
	}
	leads := leads && w > 1000

	// columns
	rx, rw := x + 20, w - 20
	c_bin := rx + rw - 40
	c_len := c_bin - 70
	c_name := rx + 14
	room := c_len - c_name - 8
	c_now := c_name + room * (leads ? 0.27 : 0.36)
	c_new := c_now + room * (leads ? 0.18 : 0.26)
	c_lead := leads ? c_new + room * 0.27 : c_len
	head :: proc(s: string, x, y: f32) {kit.text(s, x, y + TITLES / 2, kit.fade(kit.FG, 0.55), 11, true)}
	head("FILE", c_name, y)
	head("CURRENT ENCODING", c_now, y)
	head("DESTINATION", c_new, y)
	if leads do head("LEADS TO", c_lead, y)
	kit.text("LENGTH", c_len, y + TITLES / 2, kit.fade(kit.FG, 0.55), 11, true, 58, .Right)
	y += TITLES

	area := kit.Rect{r.x, y, r.w, r.y + r.h - y}
	if held.live {
		if u.mouse.y < area.y + 40 do scroll.y -= min(18, (area.y + 40 - u.mouse.y) / 3)
		if u.mouse.y > area.y + area.h - 40 do scroll.y += min(18, (u.mouse.y - area.y - area.h + 40) / 3)
	}
	y = kit.scroll_begin(&scroll, area)
	over := kit.hovered(area)
	drop_at, drop_y, drop_book := -1, y, len(p.books) > 0 ? p.books[0].id : ""
	// changes wait until everything is drawn
	gone, link_part, link_to, link_file: string
	linked, found := false, 0
	if app.reveal == "*" {
		scroll.y = 0
		app.reveal = ""
	}
	if app.encoding == "*" && len(p.books) > 1 do y += encoding_panel(x, y, w) + 8
	last := "-"
	for f, i in p.files {
		if f.book != last {
			if last != "-" do y += 8
			show := app.filter == ""
			if !show do for g in p.files[i:] do if g.book == f.book && matches(g) do show = true
			if app.reveal != "" && app.reveal == f.book {
				scroll.y += y - area.y
				app.reveal = ""
				u.again = max(u.again, 2)
			}
			if show {
				n := len(app.p.files)
				if y < area.y + area.h && y + BOOK > area.y {
					if book_row({x, y, w, BOOK - 4}, f.book, true) && f.book != "" do select(f.book)
				}
				if len(app.p.files) != n { // removed right now
					kit.scroll_end(&scroll, y)
					return
				}
				y += BOOK
				if app.encoding != "" && (app.encoding == f.book || app.encoding == "*" && len(p.books) < 2) do y += encoding_panel(rx, y, rw) + 6
				if held.live && u.mouse.y > y - BOOK / 2 do drop_at, drop_y, drop_book = i, y - 2, f.book
			}
		}
		last = f.book
		if folded(f.book, false) && app.filter == "" {
			if held.live && drop_book == f.book do drop_at = i + 1
			continue
		}
		if !matches(f) do continue
		found += 1
		q := kit.Rect{rx, y, rw, LINE - 4}
		y += LINE
		if held.live && u.mouse.y > q.y + q.h / 2 do drop_at, drop_y, drop_book = i + 1, y - 2, f.book
		if app.sel == f.id && shown != app.sel { // chosen with the keys or on another page
			if q.y < area.y do scroll.y -= area.y - q.y + 4
			if q.y + q.h > area.y + area.h do scroll.y += q.y + q.h - area.y - area.h + 4
			shown = app.sel
			u.again = max(u.again, 2)
		}
		if q.y > area.y + area.h || q.y + q.h < area.y do continue
		hot := over && kit.inside(q, u.mouse)
		if hot && u.pressed && u.active == 0 && u.mouse.x < c_bin - 4 && !(leads && u.mouse.x > c_lead - 4 && u.mouse.x < c_len) {
			app.typing = ""
			select(f.id)
			shown = f.id
			if u.clicks == 2 do play(f)
			else do held = {f.id, u.mouse.y - q.y, u.mouse, false}
		}
		old := u.alpha
		if held.live && held.id == f.id do u.alpha *= 0.35
		kit.box(q, hot && !held.live ? kit.CARD_HOT : kit.CARD, 8)
		if app.sel == f.id do kit.frame(q, COLOR[.File], 8, 2)
		mid := q.y + q.h / 2
		a, b := mid - 8, mid + 9
		kit.text(model.base_name(f.path), c_name, mid, kit.FG, 13, true, c_now - c_name - 12)
		kit.text(audio.describe(f), c_now, a, kit.FG, 12.5, w = c_new - c_now - 12)
		kit.text(f.bitrate > 0 ? fmt.tprintf("%d kbit/s", (f.bitrate + 500) / 1000) : "", c_now, b, kit.fade(kit.FG, 0.6), 11.5, w = c_new - c_now - 12)
		why := app.now.why[f.id]
		if why == "" {
			kit.draw_icon(.Check, {c_new, a - 6, 12, 12}, kit.GOOD)
			kit.text("No re-encoding", c_new + 18, a, kit.GOOD, 12.5, true, c_lead - c_new - 28)
			kit.text("Left as it is", c_new + 18, b, kit.fade(kit.FG, 0.6), 11.5, w = c_lead - c_new - 28)
		} else {
			kit.draw_icon(.Right, {c_new, a - 6, 12, 12}, kit.ACCENT)
			to := audio.target(plan_of(f.book))
			kit.text(to, c_new + 18, a, kit.ACCENT, 12.5, true, c_lead - c_new - 28)
			kit.text(why, c_new + 18, b, kit.fade(kit.FG, 0.6), 11.5, w = c_lead - c_new - 28)
			if hot && u.mouse.x > c_new && u.mouse.x < c_lead - 8 do u.tip, u.tip_at = why, q
		}
		if leads {
			box := kit.Rect{c_lead, q.y + 7, c_len - c_lead, 30}
			if len(f.parts) > 1 {
				if kit.button(box, fmt.tprintf("%d chapters", len(f.parts)), .Right, tip = "Show the chapters in this file", name = f.id) do select(f.id)
			} else {
				mine := model.chapters_of(p, f.book)
				names := make([]string, len(mine) + 2, context.temp_allocator)
				names[0], names[1] = "No chapter mark", "New chapter"
				cur := 0
				for c, k in mine {
					j := model.chapter_at(p, c)
					names[k + 2] = fmt.tprintf("%d  %s", app.now.number[c], p.chapters[j].name != "" ? p.chapters[j].name : "No name")
					if c == f.parts[0].chapter do cur = k + 2
				}
				if n, ok := kit.combo(box, names, cur, name = f.id); ok {
					linked, link_file, link_part = true, f.id, f.parts[0].id
					link_to = n == 0 ? "" : n == 1 ? "new" : mine[n - 2]
				}
			}
		}
		kit.text(model.clock(f.duration), c_len, mid, kit.fade(kit.FG, 0.8), 12, w = 58, align = .Right)
		if bin(c_bin, mid - 14, "Remove this file from the app. It stays on disk.", model.base_name(f.path)) do gone = f.id
		u.alpha = old
	}
	if app.filter != "" do kit.text(found > 0 ? fmt.tprintf("%d of %d files", found, len(p.files)) : "Nothing matches", x, y + 16, kit.DIM, 12, w = w - 16, align = .Right)

	if held.id != "" {
		if d := u.mouse - held.from; u.down && abs(d.x) + abs(d.y) > 6 do held.live = true
		if held.live && u.down {
			u.cursor = .MOVE
			kit.box({rx, drop_y - 1.5, rw, 3}, COLOR[.File], 1.5)
			q := kit.Rect{rx + 10, u.mouse.y - held.grab, w * 0.5, LINE - 4}
			if i := model.file_at(p, held.id); i >= 0 {
				kit.box({q.x, q.y + 4, q.w, q.h}, kit.hex(0, 0.45), 8, 12)
				kit.box(q, kit.CARD_HOT, 8)
				kit.text(model.base_name(p.files[i].path), q.x + 14, q.y + q.h / 2, kit.FG, 13, true, q.w - 28)
			}
		}
		if u.released || !u.down {
			h := held
			held = {}
			if h.live && u.released do move(h.id, max(0, drop_at), drop_book)
		}
	}
	kit.scroll_end(&scroll, y + 34)
	if gone != "" do remove(gone)
	else if linked do link(link_file, link_part, link_to)
}

list_dragging :: proc() -> bool {return held.live}
