package main

// The Tags page.

import "core/lookup"
import "core/model"
import "core:fmt"
import "core:strings"
import "kit"

// Two boxes next to each other.
@(private = "file")
pair :: proc(c: kit.Col) -> (a, b: kit.Col) {
	w := (c.w - 8) / 2
	return {c.x, c.y, w}, {c.x + w + 8, c.y, w}
}

// What to search for. Follows the tags until the user types something else.
@(private = "file")
Query :: struct {
	title, author: string,
	count:         int,
	own:           bool,
	book:          string,
}
@(private = "file")
query: Query

// What the page edits: the tags of one book, or those of the only file there will be.
@(private = "file")
Sheet :: struct {
	book:  string,
	tags:  ^model.Tags,
	more:  ^[dynamic]model.Pair,
	cover: ^string,
}

@(private = "file")
sheet :: proc() -> Sheet {
	p := &app.p
	if !model.apart(p) do return {"", &p.tags, &p.more, &p.cover}
	i := model.book_at(p, app.tag_book)
	if i < 0 {
		app.tag_book = strings.clone(scope(""))
		i = max(0, model.book_at(p, app.tag_book))
	}
	b := &p.books[i]
	return {b.id, &b.tags, &b.more, &b.cover}
}

// Which book, when each becomes a file of its own.
@(private = "file")
book_picker :: proc(c: ^kit.Col, book: string) {
	p := &app.p
	if len(p.books) < 2 do return
	if !p.out.apart {
		c.y += kit.paragraph("These tags are for the one file with all books. With a file per book, each book has its own.", c.x, c.y, c.w, kit.DIM, 12.5) + 14
		return
	}
	names := make([]string, len(p.books), context.temp_allocator)
	for b, i in p.books do names[i] = book_title(b.id)
	at := max(0, model.book_at(p, book))
	go := at
	if kit.button({c.x, c.y, 34, 34}, "", .Left, .Normal, "The book before", at > 0) do go = at - 1
	if n, ok := kit.combo({c.x + 40, c.y, c.w - 80, 34}, names, at, name = "tag book"); ok do go = n
	if kit.button({c.x + c.w - 34, c.y, 34, 34}, "", .Right, .Normal, "The next book", at + 1 < len(p.books)) do go = at + 1
	c.y += 48
	if go == at do return
	app.tag_book = strings.clone(p.books[go].id)
	app.typing = ""
	kit.ui.focus = 0
}

@(private = "file")
online :: proc(c: ^kit.Col, z: Sheet) {
	p, q := &app.p, &query
	if q.count != app.now.count && !q.own || q.book != z.book {
		title, author := z.tags["title"], z.tags["author"]
		if title == "" && len(p.files) > 0 do title, author = lookup.guess(model.files_of(p, z.book))
		q^ = {strings.clone(title), strings.clone(author), app.now.count, false, strings.clone(z.book)}
	}
	if len(p.files) == 0 do q^ = {}
	H :: 118
	kit.box({c.x, c.y, c.w, H}, kit.mix(kit.PANEL, COLOR[.File], 0.12), 12)
	kit.draw_icon(.Search, {c.x + 16, c.y + 15, 16, 16}, COLOR[.File])
	kit.text("Find this book on the internet", c.x + 42, c.y + 23, kit.FG, 14, true, c.w - 60)
	kit.text("Fills in the tags, the cover and the chapter names. Only the title and author below are sent.", c.x + 42, c.y + 42, kit.DIM, 12, w = c.w - 60)
	b := kit.button_width("Search online", .Search)
	w := (c.w - b - 48) / 2
	y := c.y + 68
	x1, go1 := kit.field({c.x + 16, y, w, 34}, &q.title, "search title")
	x2, go2 := kit.field({c.x + 24 + w, y, w, 34}, &q.author, "search author")
	if x1 || x2 do q.own = true
	if q.title == "" do kit.text("Title", c.x + 26, y + 17, kit.fade(kit.FG, 0.35), 13)
	if q.author == "" do kit.text("Author", c.x + 34 + w, y + 17, kit.fade(kit.FG, 0.35), 13)
	if (kit.button({c.x + c.w - b - 16, y, b, 34}, "Search online", .Search, .Main, on = q.title != "") || go1 || go2) && q.title != "" {
		q.own = false
		search_book(z.book, q.title, q.author)
	}
	c.y += H + 18
}

tags_view :: proc(r: kit.Rect) {
	p := &app.p
	kit.box(r, kit.BG)
	w := min(860, r.w - 48)
	c := kit.Col{r.x + (r.w - w) / 2, 0, w}
	c.y = kit.scroll_begin(&app.tags_scroll, r) + 22
	defer kit.scroll_end(&app.tags_scroll, c.y + 24)

	z := sheet()
	book_picker(&c, z.book)
	z = sheet()
	online(&c, z)

	// cover on the left, the main tags beside it
	top := c.y
	cover: kit.Picture
	if z.cover^ != "" do cover = kit.picture_of(z.cover^)
	kit.picture(cover, {c.x, top, 210, 210})
	kit.frame({c.x, top, 210, 210}, kit.EDGE, 8)
	y := top + 220
	if kit.button({c.x, y, 210, 34}, "Choose picture…", .Open) do choose(.One, "Pictures", "png;jpg;jpeg", proc(f: []string) {
		push()
		sheet().cover^ = strings.clone(f[0])
		kit.forget_picture(f[0])
		changed()
	})
	if z.cover^ != "" && kit.button({c.x, y + 40, 210, 34}, "Remove cover", .Trash, .Flat) do put(z.cover, "")
	empty := make([dynamic]string, context.temp_allocator)
	if z.cover^ == "" do append(&empty, "cover")
	for f in model.FIELDS do if z.tags[f.key] == "" do append(&empty, strings.to_lower(f.title, context.temp_allocator))
	all := len(empty) == 0
	kit.text(all ? "All filled in" : fmt.tprintf("%d of %d filled in", len(model.FIELDS) + 1 - len(empty), len(model.FIELDS) + 1), c.x, y + 92, all ? kit.GOOD : kit.FG, 13, true, 210)
	side: f32 = 0
	if !all do side = kit.paragraph(strings.concatenate({"Still empty: ", strings.join(empty[:], ", ", context.temp_allocator)}, context.temp_allocator), c.x, y + 104, 210, kit.DIM, 12)

	d := kit.Col{c.x + 230, top, c.w - 230}
	tag :: proc(c: ^kit.Col, k: int) {
		f := model.FIELDS[k]
		z := sheet()
		s := z.tags[f.key]
		if entry(c, f.title, &s, f.key) {
			z.tags[strings.clone(f.key)] = s
			if i := model.book_at(&app.p, z.book); i >= 0 && f.key == "title" && s != "" do app.p.books[i].name = strings.clone(s)
			changed(typing = true)
		}
	}
	for k in 0 ..= 2 do tag(&d, k)
	for k := 3; k < len(model.FIELDS) - 1; k += 2 {
		a, b := pair(d)
		tag(&a, k)
		if k + 1 < len(model.FIELDS) - 1 do tag(&b, k + 1)
		d.y = max(a.y, b.y)
	}
	d.y += kit.paragraph("Written into the finished book: ID3 for MP3, and the matching tags for M4B, Opus and Matroska. Your original files keep theirs.", d.x, d.y, d.w, kit.DIM, 12)
	c.y = max(d.y, y + 112 + side) + 16

	kit.heading(&c, "Description")
	s := z.tags["description"]
	if kit.area({c.x, c.y, c.w, 130}, &s, true, "description") {
		typed("description")
		z.tags["description"] = s
		changed(typing = true)
	}
	c.y += 146

	pw := kit.button_width("Add a tag", .Plus)
	plus := kit.Rect{c.x + c.w - pw, c.y - 4, pw, 30}
	kit.heading(&c, "Other tags", "For anything else, such as ASIN or ISBN.")
	if kit.button(plus, "Add a tag", .Plus, .Flat) {
		push()
		append(z.more, model.Pair{})
		changed()
	}
	for i in 0 ..< len(z.more^) {
		b := kit.Rect{c.x, c.y, c.w, 46}
		kit.box(b, kit.CARD, 9)
		third := (c.w - 60) * 0.32
		key := strings.concatenate({"more ", string([]u8{u8('0' + i / 10), u8('0' + i % 10)})}, context.temp_allocator)
		m := z.more[i]
		x, _ := kit.field({b.x + 8, b.y + 8, third, 30}, &m.name, strings.concatenate({key, " name"}, context.temp_allocator))
		v, _ := kit.field({b.x + 16 + third, b.y + 8, c.w - third - 66, 30}, &m.value, strings.concatenate({key, " value"}, context.temp_allocator))
		if m.name == "" && !x do kit.text("Name", b.x + 18, b.y + 23, kit.fade(kit.FG, 0.35), 13)
		if m.value == "" && !v do kit.text("Value", b.x + 26 + third, b.y + 23, kit.fade(kit.FG, 0.35), 13)
		if x || v {
			typed(key)
			z.more[i] = m
			changed(typing = true)
		}
		c.y += 52
		if kit.button({b.x + b.w - 40, b.y + 7, 32, 32}, "", .Trash, .Flat, "Remove this tag", name = key) {
			push()
			ordered_remove(z.more, i)
			kit.ui.focus = 0
			changed()
			break
		}
	}
}
