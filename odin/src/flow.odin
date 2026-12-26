package main

// The flow: files on the left in playing order, a dot on each, and lines to the chapters.

import "core/audio"
import "core/model"
import "core:fmt"
import "core:strings"
import "kit"
import sdl "vendor:sdl3"

Kind :: enum {
	None,
	File,
	Chapter,
	New,
	Book,
	Dot,
	Piece,
	Plus,
	Bin,
	Gear,
	Fold,
}

COLOR := [Kind]kit.Color {
	.None    = kit.hex(0xe5484d),
	.File    = kit.hex(0x4b9ff5),
	.Chapter = kit.hex(0xffb84d),
	.New     = kit.hex(0x3cc98c),
	.Book    = kit.hex(0xb07cf5),
	.Dot     = kit.hex(0xffffff),
	.Piece   = kit.hex(0xffb84d),
	.Plus    = kit.hex(0x3cc98c),
	.Bin     = kit.hex(0xe5484d),
	.Gear    = kit.hex(0xffffff),
	.Fold    = kit.hex(0xffffff),
}

TOP :: 44
SIDE :: 28
GAP :: 10
FILE_H :: 54
HEAD :: 40
ROW :: 28
CHAP_H :: 46
BOOK_H :: 48
PIECE_H :: 36

Hit :: struct {
	kind:     Kind,
	id, part: string,
}

@(private = "file")
Dot :: struct {
	file, part, chapter: string,
	at:                  kit.Vec,
}

// A small button on a card.
@(private = "file")
Act :: struct {
	kind: Kind,
	id:   string,
	r:    kit.Rect,
}

@(private = "file")
Section :: struct {
	book:     string,
	files:    [dynamic]int,
	chapters: [dynamic]int,
}

// Positions of everything, worked out when the project or the width changes. y counts from the top of the content.
@(private = "file")
Lay :: struct {
	width, x0, x1, w: f32,
	fy, by:           map[string][2]f32, // top and height
	cy, ch:           map[string]f32, // chapters: top and height
	pieces:           map[string]kit.Rect, // by part, only in chapters with more than one
	plus:             map[string]kit.Rect, // by chapter
	dots:             [dynamic]Dot,
	acts:             [dynamic]Act,
	sections:         [dynamic]Section,
	new_y, tall:      f32,
	fresh:            bool,
}
@(private = "file")
lay: Lay

@(private = "file")
Drag :: struct {
	kind:       Kind,
	id, part:   string,
	grab, side: f32,
	from:       kit.Vec,
	live:       bool,
}
@(private = "file")
drag: Drag
@(private = "file")
hover: Hit

lay_changed :: proc() {
	lay.fresh = false
	arrange(max(lay.width, 620)) // the numbers of the chapters are needed in other places too
}

@(private = "file")
arrange :: proc(width: f32) {
	if lay.fresh && lay.width == width do return
	p, l := &app.p, &lay
	context.allocator = heap()
	for &s in l.sections {
		delete(s.files)
		delete(s.chapters)
	}
	clear(&l.sections)
	clear(&l.fy)
	clear(&l.by)
	clear(&l.cy)
	clear(&l.ch)
	clear(&l.pieces)
	clear(&l.plus)
	clear(&l.dots)
	clear(&l.acts)
	l.width, l.fresh = width, true
	total := max(560, min(width - 2 * SIDE, 1240))
	l.x0 = max(SIDE, (width - total) / 2)
	l.w = total * 0.41
	l.x1 = l.x0 + total - l.w

	at := make(map[string]int, allocator = context.temp_allocator)
	if len(p.books) == 0 do append(&l.sections, Section{})
	for b, i in p.books {
		append(&l.sections, Section{book = b.id})
		at[b.id] = i
	}
	for f, i in p.files do append(&l.sections[at[f.book]].files, i)
	k := 0
	for c, i in p.chapters {
		if u, ok := app.now.parts[c.id]; ok do k = at[p.files[u[0][0]].book]
		append(&l.sections[k].chapters, i)
	}
	first := make(map[string]f32, allocator = context.temp_allocator)
	y, cy: f32 = TOP, TOP
	for s in l.sections {
		top := y
		if s.book != "" {
			y = top + BOOK_H + 10
			cy = y
			end := l.x1 + l.w + 14
			append(&l.acts, Act{.Fold, s.book, {l.x0 + 18, top + 10, 28, 28}}, Act{.Gear, s.book, {end - 82, top + 10, 28, 28}}, Act{.Bin, s.book, {end - 40, top + 10, 28, 28}})
			if folded(s.book, true) { // only its title shows
				n := 0
				for i in s.chapters {
					if p.chapters[i].id in app.now.parts do n += 1
					app.now.number[p.chapters[i].id] = n
				}
				l.by[s.book] = {top, BOOK_H}
				y = top + BOOK_H + 12
				cy = y
				continue
			}
		}
		for i in s.files {
			f := p.files[i]
			n := len(f.parts)
			h: f32 = n == 1 ? FILE_H : HEAD + ROW * f32(n) + 8
			l.fy[f.id] = {y, h}
			append(&l.acts, Act{.Bin, f.id, {l.x0 + l.w - 48, y + (n == 1 ? 14 : 7), 26, 26}})
			for a, k in f.parts {
				dy := y + (n == 1 ? h / 2 : HEAD + ROW * (f32(k) + 0.5) + 4)
				append(&l.dots, Dot{f.id, a.id, a.chapter, {l.x0 + l.w, dy}})
				if a.chapter != "" && a.chapter not_in first do first[a.chapter] = dy
			}
			y += h + GAP
		}
		n := 0
		for i in s.chapters { // beside its first file if there is room
			c := p.chapters[i].id
			u := app.now.parts[c]
			h: f32 = CHAP_H
			if len(u) > 1 {
				h += PIECE_H * f32(len(u) + 1) + 10
				cy = max(cy, first[c] - CHAP_H - PIECE_H / 2)
				for q, k in u do l.pieces[p.files[q[0]].parts[q[1]].id] = {l.x1 + 12, cy + CHAP_H + PIECE_H * f32(k), l.w - 24, PIECE_H}
				l.plus[c] = {l.x1 + 12, cy + CHAP_H + PIECE_H * f32(len(u)), l.w - 24, PIECE_H}
			} else {
				cy = max(cy, first[c] - CHAP_H / 2)
				if len(u) == 1 do l.plus[c] = {l.x1 + l.w - 70, cy + 9, 28, 28}
			}
			l.cy[c], l.ch[c] = cy, h
			append(&l.acts, Act{.Bin, c, {l.x1 + l.w - 36, cy + 9, 28, 28}})
			cy += h + 8
			if c in app.now.parts do n += 1
			app.now.number[c] = n
		}
		if s.book != "" {
			y = max(y, cy) + 4
			l.by[s.book] = {top, y - top}
			y += 16
			cy = y
		}
	}
	l.new_y = cy
	l.tall = max(y, cy + CHAP_H) + 20
}

@(private = "file")
hit :: proc(q: kit.Vec) -> Hit {
	l := &lay
	for a in l.acts do if kit.inside(a.r, q) do return {a.kind, a.id, ""}
	for d in l.dots do if abs(d.at.x - q.x) < 15 && abs(d.at.y - q.y) < 14 do return {.Dot, d.file, d.part}
	if q.x >= l.x0 - 12 && q.x <= l.x1 + l.w + 12 do for id, b in l.by do if q.y >= b[0] && q.y <= b[0] + BOOK_H do return {.Book, id, ""}
	if q.x >= l.x0 && q.x <= l.x0 + l.w do for id, f in l.fy do if q.y >= f[0] && q.y <= f[0] + f[1] do return {.File, id, ""}
	if q.x >= l.x1 - 14 && q.x <= l.x1 + l.w {
		for id, r in l.plus do if kit.inside(r, q) do return {.Plus, id, ""}
		for id, r in l.pieces do if kit.inside(r, q) do for d in l.dots do if d.part == id do return {.Piece, d.file, id}
		for id, c in l.cy do if q.y >= c && q.y <= c + l.ch[id] do return {.Chapter, id, ""}
		if q.y >= l.new_y && q.y <= l.new_y + CHAP_H do return {kind = .New}
	}
	return {}
}

// Where a dragged card would land: place in the list, y of the line, and book.
@(private = "file")
slot :: proc(kind: Kind, y: f32) -> (n: int, at: f32, book: string) {
	l, p := &lay, &app.p
	if kind == .File {
		at = TOP - 5
		if len(p.books) > 0 do book = p.books[0].id
		last := "-"
		for f, k in p.files {
			if b, ok := l.by[f.book]; ok && f.book != last && y > b[0] + BOOK_H / 2 do n, at, book = k, b[0] + BOOK_H + 4, f.book
			last = f.book
			if folded(f.book, true) {
				if b := l.by[f.book]; y > b[0] + BOOK_H / 2 do n, at, book = k + 1, b[0] + b[1] + 4, f.book
				continue
			}
			if q := l.fy[f.id]; y > q[0] + q[1] / 2 do n, at, book = k + 1, q[0] + q[1] + 4, f.book
		}
		return
	}
	spots := make([dynamic][2]f32, context.temp_allocator)
	if kind == .Book do for b in p.books do append(&spots, l.by[b.id])
	else do for c in p.chapters {
		if c.id in l.cy {
			append(&spots, [2]f32{l.cy[c.id], l.ch[c.id]})
			continue
		}
		where_: [2]f32 // folded away: all at the title of the book
		if u, ok := app.now.parts[c.id]; ok do where_ = l.by[p.files[u[0][0]].book]
		else if len(spots) > 0 do where_ = spots[len(spots) - 1]
		append(&spots, where_)
	}
	for s in spots do if y > s[0] + s[1] / 2 do n += 1
	return n, n < len(spots) ? spots[n][0] - 5 : spots[len(spots) - 1][0] + spots[len(spots) - 1][1] + 4, ""
}

dragging :: proc() -> bool {return drag.live}

flow_view :: proc(r: kit.Rect) {
	u := kit.ui
	s := &app.flow_scroll
	if drag.live { // a card held near the top or bottom scrolls
		if u.mouse.y < r.y + 50 do s.y -= min(18, (r.y + 50 - u.mouse.y) / 3)
		if u.mouse.y > r.y + r.h - 50 do s.y += min(18, (u.mouse.y - r.y - r.h + 50) / 3)
	}
	origin := kit.scroll_begin(s, r)
	defer kit.scroll_end(s, origin + lay.tall)
	arrange(max(620, r.w))
	offset := kit.Vec{r.x, origin}
	m := u.mouse - offset
	over := kit.hovered(r)

	h := over || drag.live ? hit(m) : Hit{}
	hover = drag.live ? {} : h
	if over && drag.kind == .None do #partial switch h.kind {
	case .Dot: u.cursor = .CROSSHAIR
	case .File, .Chapter, .Book, .Piece: u.cursor = .MOVE
	case .Bin, .Gear, .Fold:
		u.cursor = .POINTER
		for a in lay.acts do if a.kind == h.kind && a.id == h.id do u.tip_at = {a.r.x + offset.x, a.r.y + offset.y, a.r.w, a.r.h}
		if h.kind == .Gear do u.tip = "Encoding of this book"
		else if h.kind == .Fold do u.tip = folded(h.id, true) ? "Show its files" : "Hide its files"
		else do u.tip = model.chapter_at(&app.p, h.id) >= 0 ? "Remove this chapter. Its sound joins the one before it." : "Remove from the app. Your files stay on disk."
	case .Plus:
		u.cursor = .POINTER
		if q := lay.plus[h.id]; true do u.tip, u.tip_at = "Join the next file to this chapter", kit.Rect{q.x + offset.x, q.y + offset.y, q.w, q.h}
	}
	if over && u.pressed && u.active == 0 && !renaming_at(u.mouse) {
		app.typing = ""
		top, side: f32
		#partial switch h.kind {
		case .Piece: top, side = lay.pieces[h.part].y, m.x - lay.pieces[h.part].x
		case .File: top = lay.fy[h.id][0]
		case .Book: top = lay.by[h.id][0]
		case .Chapter: top = lay.cy[h.id]
		}
		drag = {h.kind, h.id, h.part, m.y - top, side, u.mouse, false}
		if h.kind == .New do drag = {}
		small := h.kind == .Bin || h.kind == .Gear || h.kind == .Fold || h.kind == .Plus
		if !small do select(h.id)
		if u.clicks == 2 && !small {
			#partial switch h.kind {
			case .Piece:
				f := &app.p.files[model.file_at(&app.p, h.id)]
				play(f^, f.parts[model.part_at(f, h.part)].start)
				drag = {}
			case .File:
				play(app.p.files[model.file_at(&app.p, h.id)])
				drag = {}
			case .Chapter, .Book:
				rename(h.id)
				drag = {}
			}
		}
	}
	if drag.kind != .None {
		if d := u.mouse - drag.from; u.down && abs(d.x) + abs(d.y) > 6 && drag.kind != .Bin && drag.kind != .Gear && drag.kind != .Fold do drag.live = true
		if u.released || !u.down {
			d := drag
			drag = {}
			if d.kind == .Bin || d.kind == .Gear || d.kind == .Fold {
				if u.released && h.kind == d.kind && h.id == d.id do #partial switch d.kind {
				case .Bin: remove(d.id)
				case .Gear: book_encoding(d.id)
				case .Fold: fold_book(d.id)
				}
			} else if d.live && u.released do drop(d, m)
			else if d.kind == .Plus && u.released && h.kind == .Plus && h.id == d.id do add_piece(d.id)
			arrange(max(620, r.w))
		}
	}
	draw_flow(r, offset, m)
	draw_rename(offset)
}

// The piece that was let go last slides into its place.
@(private = "file")
Snap :: struct {
	part: string,
	from: kit.Vec, // on the screen
	at:   u64,
}
@(private = "file")
snap: Snap
SNAP_MS :: 160

// The chapter a dragged dot or piece would join, and as which piece. -1: the chapter has no pieces yet.
@(private = "file")
place_for :: proc(d: Drag, m: kit.Vec) -> (chapter: string, at: int) {
	l := &lay
	if m.x < l.x1 - 14 || m.x > l.x1 + l.w + 30 do return "", -1
	for id, y in l.cy {
		if m.y < y || m.y > y + l.ch[id] do continue
		u := app.now.parts[id]
		if len(u) < 2 do return id, -1
		n := 0
		for q in u do if app.p.files[q[0]].parts[q[1]].id != d.part do n += 1
		grab := d.kind == .Piece ? d.grab : PIECE_H / 2
		return id, clamp(int((m.y - grab - y - CHAP_H) / PIECE_H + 0.5), 0, n)
	}
	return "", -1
}

@(private = "file")
drop :: proc(d: Drag, m: kit.Vec) {
	if d.kind == .Plus do return
	if d.kind == .Dot || d.kind == .Piece {
		h := hit(m)
		if c, at := place_for(d, m); c != "" {
			from := kit.ui.mouse - kit.Vec{d.side, d.grab}
			if d.kind == .Dot do from = kit.ui.mouse - {40, PIECE_H / 2}
			if at < 0 do link(d.id, d.part, c)
			else do join_piece(d.id, d.part, c, at)
			snap = {d.part, from, sdl.GetTicks()}
			return
		}
		if d.kind == .Piece || h.kind == .New {
			pull_out(d.id, d.part)
			return
		}
		if h.kind == .File || h.kind == .Dot || h.kind == .Book do return
		link(d.id, d.part, h.kind == .Chapter ? h.id : h.kind == .New ? "new" : "")
		return
	}
	n, _, book := slot(d.kind, m.y)
	move(d.id, n, book)
}

// ---------------------------------------------------------------- drawing
@(private = "file")
grip :: proc(x, y: f32) {
	for i in 0 ..< 6 do kit.dot({x + 6 * f32(i % 2), y + 6 * f32(i / 2)}, 1.5, kit.fade(kit.FG, 0.4))
}

@(private = "file")
card :: proc(r: kit.Rect, edge: kit.Color, selected: bool, color: kit.Color) {
	kit.box({r.x, r.y + 2, r.w, r.h}, kit.hex(0, 0.28), 10, 6)
	kit.box(r, kit.CARD, 10)
	old := kit.clip({r.x, r.y, 6, r.h})
	kit.box(r, edge, 10)
	kit.ui.clip = old
	if selected do kit.frame(r, color, 10, 2.5)
}

@(private = "file")
draw_flow :: proc(r: kit.Rect, o, m: kit.Vec) {
	p, l, d := &app.p, &lay, drag
	kit.box(r, kit.BG)
	lo, hi := r.y - o.y - 80, r.y + r.h - o.y + 80
	target: Hit
	at := -1
	if d.live && (d.kind == .Dot || d.kind == .Piece) {
		target = hit(m)
		if c, n := place_for(d, m); c != "" do target, at = {.Chapter, c, ""}, n
	}
	x0, x1 := o.x + l.x0, o.x + l.x1
	kit.text("FILES, IN PLAYING ORDER", x0, o.y + 24, kit.fade(kit.FG, 0.55), 11, true, l.w)
	kit.text("CHAPTERS", x1, o.y + 24, kit.fade(kit.FG, 0.55), 11, true, l.w)
	ghost :: proc(d: Drag, id: string) {kit.ui.alpha = d.live && d.kind != .Dot && d.kind != .Piece && d.id == id ? 0.35 : 1}

	for b in p.books {
		q := l.by[b.id]
		if q[0] > hi || q[0] + q[1] < lo do continue
		ghost(d, b.id)
		c := kit.Rect{x0 - 14, o.y + q[0], l.x1 + l.w - l.x0 + 28, q[1]}
		kit.box(c, kit.fade(kit.FG, 0.045), 14)
		old := kit.clip({c.x, c.y, c.w, BOOK_H})
		kit.box(c, kit.mix(kit.BG, COLOR[.Book], 0.26), 14)
		kit.ui.clip = old
		mid := c.y + BOOK_H / 2
		grip(c.x + 14, c.y + 18)
		right := c.x + c.w - 94
		n := len(model.files_of(p, b.id))
		kit.text(book_title(b.id), c.x + 68, mid - 9, kit.FG, 14, true, right - c.x - 240)
		kit.text(model.place_of(p, b.id), c.x + 68, mid + 10, kit.fade(kit.FG, 0.65), 11.5, w = right - c.x - 240)
		kit.text(short(plan_of(b.id)), right - 164, mid - 9, kit.fade(kit.FG, 0.9), 12, w = 158, align = .Right)
		kit.text(fmt.tprintf("%d file%s, %s", n, plural(n), model.clock(model.length_of(p, b.id))), right - 164, mid + 10, kit.fade(kit.FG, 0.65), 11.5, w = 158, align = .Right)
		if app.sel == b.id do kit.frame(c, COLOR[.Book], 14, 2.5)
	}
	kit.ui.alpha = 1

	// lines first, the ones in focus on top
	focus := hover.id != "" ? hover.id : app.sel
	for top in ([]bool{false, true}) do for q in l.dots {
		if q.chapter == "" || q.chapter not_in l.cy || d.live && d.part == q.part do continue
		lit := focus != "" && (focus == q.file || focus == q.chapter)
		to := kit.Vec{l.x1, l.cy[q.chapter] + CHAP_H / 2}
		if r, ok := l.pieces[q.part]; ok do to.y = r.y + PIECE_H / 2 + shift(q.part, q.chapter, d, target.id, at)
		if lit != top || max(q.at.y, to.y) < lo || min(q.at.y, to.y) > hi do continue
		kit.curve(o + q.at, o + to, kit.fade(COLOR[.Chapter], lit ? 1 : focus != "" ? 0.3 : 0.75), lit ? 3 : 2)
	}

	for f in p.files {
		q, there := l.fy[f.id]
		if !there || q[0] > hi || q[0] + q[1] < lo do continue
		ghost(d, f.id)
		if !matches(f) do kit.ui.alpha *= 0.3
		draw_file(f, {x0, o.y + q[0], l.w, q[1]})
	}
	for c in p.chapters {
		y, there := l.cy[c.id]
		if !there || y > hi || y + l.ch[c.id] < lo do continue
		ghost(d, c.id)
		if !matches_chapter(c) do kit.ui.alpha *= 0.3
		draw_chapter(c, {x1, o.y + y, l.w, l.ch[c.id]}, target.kind == .Chapter && target.id == c.id)
		if len(app.now.parts[c.id]) > 1 do draw_pieces(c, o, d, target.id, at)
	}
	kit.ui.alpha = 1
	for a in l.acts {
		q := kit.Rect{o.x + a.r.x, o.y + a.r.y, a.r.w, a.r.h}
		if a.r.y > hi || a.r.y + a.r.h < lo do continue
		hot := !d.live && hover.kind == a.kind && hover.id == a.id
		if hot do kit.box(q, kit.fade(COLOR[a.kind], 0.22), 7)
		icon: kit.Icon = a.kind == .Bin ? .Trash : a.kind == .Gear ? .Cog : folded(a.id, true) ? .Right : .Down
		col := a.kind == .Bin ? kit.BAD : kit.FG
		kit.draw_icon(icon, {q.x + q.w / 2 - 8, q.y + q.h / 2 - 8, 16, 16}, kit.fade(col, hot ? 1 : 0.7))
		if kit.ui.record {
			name := ""
			if i := model.file_at(p, a.id); i >= 0 do name = model.base_name(p.files[i].path)
			else if i := model.chapter_at(p, a.id); i >= 0 do name = p.chapters[i].name
			else do name = book_title(a.id)
			seen(fmt.tprintf("(%s %s)", a.kind == .Bin ? "bin" : a.kind == .Gear ? "gear" : "fold", name), q)
		}
	}
	if len(p.files) > 0 {
		on := target.kind == .New
		q := kit.Rect{x1, o.y + l.new_y, l.w, CHAP_H}
		kit.box(q, kit.fade(COLOR[.New], on ? 0.35 : 0.07), 10)
		kit.frame(q, kit.fade(COLOR[.New], on || d.live && (d.kind == .Dot || d.kind == .Piece) ? 1 : 0.4), 10, 1.5)
		kit.text("+  Drop a dot or a piece here for a new chapter", q.x + 20, q.y + CHAP_H / 2, kit.fade(kit.FG, 0.8), 12.5, w = l.w - 30)
	}
	for q in l.dots do if q.at.y > lo && q.at.y < hi {
		hot := hover.kind == .Dot && hover.part == q.part || d.live && d.kind == .Dot && d.part == q.part
		kit.dot(o + q.at, hot ? 9 : 7, kit.FG)
		kit.dot(o + q.at, hot ? 7 : 5.5, COLOR[q.chapter != "" ? .Chapter : .None])
		if kit.ui.record {
			i := model.file_at(p, q.file)
			append(&kit.ui.seen, kit.Seen{fmt.aprintf("(dot %s %d)", model.base_name(p.files[i].path), model.part_at(&p.files[i], q.part)),
				kit.overlap({o.x + q.at.x - 4, o.y + q.at.y - 4, 8, 8}, kit.ui.clip), 0})
		}
	}
	if !d.live do return
	if d.kind == .Dot {
		for q in l.dots do if q.part == d.part do kit.curve(o + q.at, kit.ui.mouse, kit.FG, 3, true)
		return
	}
	if d.kind == .Plus do return
	if d.kind == .Piece {
		f, k := piece_of(d.id, d.part)
		if f == nil do return
		q := kit.Rect{kit.ui.mouse.x - d.side, kit.ui.mouse.y - d.grab, l.w - 24, PIECE_H}
		if at >= 0 { // close to its place it is drawn there
			home := kit.Vec{x1 + 12, o.y + l.cy[target.id] + CHAP_H + PIECE_H * f32(at)}
			q.x, q.y = home.x + (q.x - home.x) * 0.2, home.y + (q.y - home.y) * 0.2
		}
		for z in l.dots do if z.part == d.part do kit.curve(o + z.at, {q.x, q.y + PIECE_H / 2}, COLOR[.Chapter], 3, at < 0)
		kit.box({q.x, q.y + 4, q.w, q.h}, kit.hex(0, 0.45), 8, 12)
		draw_piece(f, k, q, false, true)
		kit.dot({q.x, q.y + PIECE_H / 2}, 6.5, kit.FG)
		kit.dot({q.x, q.y + PIECE_H / 2}, 5, COLOR[.Chapter])
		return
	}
	_, line, _ := slot(d.kind, m.y)
	kit.box({d.kind == .Chapter ? x1 : x0, o.y + line - 1.5, d.kind == .Book ? l.x1 + l.w - l.x0 : l.w, 3}, COLOR[d.kind], 1.5)
	kit.ui.alpha = 0.88
	y := kit.ui.mouse.y - d.grab
	#partial switch d.kind {
	case .Book:
		q := kit.Rect{x0 + 10, y, l.w, BOOK_H}
		card(q, COLOR[.Book], false, {})
		if i := model.book_at(p, d.id); i >= 0 do kit.text(p.books[i].name, q.x + 46, q.y + BOOK_H / 2, kit.FG, 14, true, l.w - 60)
	case .File: if i := model.file_at(p, d.id); i >= 0 do draw_file(p.files[i], {x0 + 10, y, l.w, l.fy[d.id][1]})
	case .Chapter: if i := model.chapter_at(p, d.id); i >= 0 do draw_chapter(p.chapters[i], {x1 + 10, y, l.w, CHAP_H}, false, true)
	}
	kit.ui.alpha = 1
}

@(private = "file")
draw_file :: proc(f: model.File, r: kit.Rect) {
	fg, w := kit.FG, r.w
	card(r, COLOR[.File], app.sel == f.id, COLOR[.File])
	grip(r.x + 17, r.y + 21)
	why := app.now.why[f.id]
	kit.text(model.base_name(f.path), r.x + 36, r.y + 18, fg, 13, true, w - 164)
	kit.text(model.clock(f.duration), r.x + w - 122, r.y + 18, kit.fade(fg, 0.75), 12, w = 62, align = .Right)
	kit.text(audio.describe(f), r.x + 36, r.y + 37, kit.fade(fg, 0.6), 11, w = w * 0.6 - 36)
	kit.text(why != "" ? "will be converted" : "no re-encoding", r.x + w * 0.6, r.y + 37, COLOR[why != "" ? .Chapter : .New], 11, w = w * 0.4 - 60, align = .Right)
	if len(f.parts) > 1 do for a, k in f.parts {
		y := r.y + HEAD + ROW * (f32(k) + 0.5) + 4
		if y < kit.ui.clip.y - 20 || y > kit.ui.clip.y + kit.ui.clip.h + 20 do continue
		kit.text(model.clock(a.start), r.x + 36, y, kit.fade(fg, 0.65), 12, w = 70)
		c := model.chapter_at(&app.p, a.chapter)
		kit.text(c >= 0 ? app.p.chapters[c].name : "No chapter mark", r.x + 106, y, kit.fade(fg, 0.9), 12, w = w - 130)
	}
}

@(private = "file")
draw_chapter :: proc(c: model.Chapter, r: kit.Rect, target: bool, floating := false) {
	fg, w, mid := kit.FG, r.w, r.y + CHAP_H / 2
	m, on := app.now.marks[c.id]
	card(r, kit.fade(COLOR[.Chapter], on ? 1 : 0.35), app.sel == c.id || target, COLOR[.Chapter])
	if target && len(app.now.parts[c.id]) < 2 do kit.box(r, kit.fade(COLOR[.Chapter], 0.25), 10)
	kit.text(on ? fmt.tprint(app.now.number[c.id]) : "–", r.x + 14, mid, kit.fade(fg, 0.55), 12, true, 30, .Right)
	kit.text(c.name != "" ? c.name : "No name", r.x + 54, on ? r.y + 16 : mid, kit.fade(fg, on && c.name != "" ? 1 : 0.55), 13, true, w - (on ? 138 : 190))
	if on {
		s := fmt.tprintf("starts %s   lasts %s", model.clock(m.start), model.clock(m.end - m.start))
		if k := len(app.now.parts[c.id]); k > 1 do s = fmt.tprintf("%s   %d parts", s, k)
		kit.text(s, r.x + 54, r.y + 33, kit.fade(fg, 0.6), 11, w = w - 138)
	} else do kit.text("not used", r.x + w - 150, mid, kit.fade(fg, 0.55), 11, w = 104, align = .Right)
	many := len(app.now.parts[c.id]) > 1
	if on && !many && !floating {
		q, hot := kit.Rect{r.x + w - 70, r.y + 9, 28, 28}, hover.kind == .Plus && hover.id == c.id
		kit.box(q, kit.fade(COLOR[.Plus], hot ? 0.4 : 0.1), 8)
		kit.text("+", q.x, q.y + 14, kit.fade(fg, hot ? 1 : 0.55), 17, true, 28, .Center)
		seen(fmt.tprintf("(plus %s)", c.name), q)
	}
	if many && !floating do return // each piece has a dot of its own
	kit.dot({r.x, mid}, 6.5, fg)
	kit.dot({r.x, mid}, 5, on ? COLOR[.Chapter] : kit.CARD)
}

// ---------------------------------------------------------------- the pieces of a chapter
@(private = "file")
seen :: proc(name: string, r: kit.Rect) {
	if kit.ui.record do append(&kit.ui.seen, kit.Seen{strings.clone(name), kit.overlap(r, kit.ui.clip), 0})
}

@(private = "file")
piece_of :: proc(file, part: string) -> (f: ^model.File, k: int) {
	i := model.file_at(&app.p, file)
	if i < 0 do return nil, 0
	k = model.part_at(&app.p.files[i], part)
	return k < 0 ? nil : &app.p.files[i], k
}

// How far a piece makes room while another one is held over its chapter.
@(private = "file")
shift :: proc(part, chapter: string, d: Drag, target: string, at: int) -> f32 {
	if at < 0 || chapter != target do return 0
	now, n := 0, 0
	for q, k in app.now.parts[chapter] {
		id := app.p.files[q[0]].parts[q[1]].id
		if id == part do now = k
	}
	for q, k in app.now.parts[chapter] do if k < now && app.p.files[q[0]].parts[q[1]].id != d.part do n += 1
	return PIECE_H * f32((n >= at ? n + 1 : n) - now)
}

KNOB :: 50 // where the knob is, from the left

// One piece. They all look the same; a knob shows only where the next piece is locked in below.
@(private = "file")
draw_piece :: proc(f: ^model.File, k: int, r: kit.Rect, joint, hot: bool) {
	col := kit.mix(kit.CARD, COLOR[.Piece], hot ? 0.36 : 0.25)
	knob := kit.Vec{r.x + KNOB, r.y + r.h + 2}
	if joint do kit.dot(knob, 11, kit.CARD)
	kit.box({r.x, r.y + 1, r.w, r.h - 2}, col, 6)
	if joint do kit.dot(knob, 9, col)
	if app.sel == f.id do kit.frame({r.x, r.y + 1, r.w, r.h - 2}, COLOR[.Piece], 6, 1.5)
	mid := r.y + r.h / 2
	grip(r.x + 16, mid - 6)
	a := f.parts[k]
	end := k + 1 < len(f.parts) ? f.parts[k + 1].start : f.duration
	name := model.base_name(f.path)
	if len(f.parts) > 1 do name = fmt.tprintf("%s, from %s", name, model.clock(a.start))
	kit.text(name, r.x + 74, mid, kit.FG, 12, true, r.w - 150)
	kit.text(model.clock(end - a.start), r.x + r.w - 70, mid, kit.fade(kit.FG, 0.75), 11, w = 58, align = .Right)
}

@(private = "file")
draw_pieces :: proc(c: model.Chapter, o: kit.Vec, d: Drag, target: string, at: int) {
	u := app.now.parts[c.id]
	mine := d.live && at >= 0 && target == c.id
	if !mine { // the plus is the empty place for the next piece
		q := lay.plus[c.id]
		q.x += o.x
		q.y += o.y
		hot := hover.kind == .Plus && hover.id == c.id
		kit.box({q.x, q.y + 3, q.w, q.h - 5}, kit.fade(COLOR[.Plus], hot ? 0.32 : 0.08), 6)
		kit.frame({q.x, q.y + 3, q.w, q.h - 5}, kit.fade(COLOR[.Plus], hot ? 1 : 0.4), 6, 1.2)
		kit.text("+", q.x + 74, q.y + q.h / 2, kit.FG, 16, true)
		kit.text("Join the next file", q.x + 92, q.y + q.h / 2, kit.fade(kit.FG, 0.75), 12, w = q.w - 116)
		seen(fmt.tprintf("(plus %s)", c.name), q)
	}
	if mine && d.kind == .Dot { // the gap that is waiting
		q := kit.Rect{o.x + lay.x1 + 12, o.y + lay.cy[c.id] + CHAP_H + PIECE_H * f32(at), lay.w - 24, PIECE_H}
		kit.box({q.x, q.y + 2, q.w, q.h - 4}, kit.fade(COLOR[.Plus], 0.35), 6)
		kit.frame({q.x, q.y + 2, q.w, q.h - 4}, COLOR[.Plus], 6, 1.5)
	}
	// from the bottom up, so that each knob lies in the piece below
	late: kit.Rect
	below: f32 = -1 // top of the piece drawn before, if it is at rest
	#reverse for w, k in u {
		f := &app.p.files[w[0]]
		id := f.parts[w[1]].id
		q := lay.pieces[id]
		q.x += o.x
		q.y += o.y + shift(id, c.id, d, target, at)
		if q.y > kit.ui.clip.y + kit.ui.clip.h + 60 || q.y + q.h < kit.ui.clip.y - 60 do continue
		held := d.live && d.kind == .Piece && d.part == id
		if held && mine do continue
		if snap.part == id {
			t := f32(sdl.GetTicks() - snap.at) / SNAP_MS
			if t < 1 {
				e := (1 - t) * (1 - t)
				q.x += (snap.from.x - q.x) * e
				q.y += (snap.from.y - q.y) * e
				kit.ui.again = max(kit.ui.again, 2)
				late = q
				below = -1
				continue
			}
			snap = {}
		}
		old := kit.ui.alpha
		if held do kit.ui.alpha *= 0.3
		if held do below = -1
		draw_piece(f, w[1], q, below > 0 && abs(below - q.y - PIECE_H) < 1, hover.kind == .Piece && hover.part == id)
		kit.box({o.x + lay.x1, q.y + PIECE_H / 2 - 1.5, 12, 3}, COLOR[.Piece])
		p := kit.Vec{o.x + lay.x1, q.y + PIECE_H / 2}
		kit.dot(p, 6.5, kit.FG)
		kit.dot(p, 5, COLOR[.Chapter])
		kit.ui.alpha = old
		below = held ? -1 : q.y
		seen(fmt.tprintf("(piece %s %d)", model.base_name(f.path), w[1]), q)
	}
	if late.w > 0 do for w, k in u {
		f := &app.p.files[w[0]]
		if f.parts[w[1]].id == snap.part do draw_piece(f, w[1], late, false, true)
	}
}

// ---------------------------------------------------------------- a name box right on the card
@(private = "file")
Rename :: struct {
	id, text:  string,
	box:       kit.Rect,
	fresh:     bool,
	next:      string,
}
@(private = "file")
name_box: Rename

rename :: proc(id: string) {
	i, j := model.chapter_at(&app.p, id), model.book_at(&app.p, id)
	if i < 0 && j < 0 do return
	select(id)
	name_box = {id = id, text = strings.clone(i >= 0 ? app.p.chapters[i].name : app.p.books[j].name), fresh = true}
	show_selected()
	kit.ui.again = max(kit.ui.again, 3)
}

stop_rename :: proc() {name_box = {}}

@(private = "file")
renaming_at :: proc(m: kit.Vec) -> bool {return name_box.id != "" && kit.inside(name_box.box, m)}

@(private = "file")
draw_rename :: proc(o: kit.Vec) {
	n := &name_box
	if n.id == "" do return
	i, j := model.chapter_at(&app.p, n.id), model.book_at(&app.p, n.id)
	if i < 0 && j < 0 {
		stop_rename()
		return
	}
	if i >= 0 do n.box = {o.x + lay.x1 + 46, o.y + lay.cy[n.id] + 5, lay.w - 54, CHAP_H - 10}
	else do n.box = {o.x + lay.x0 + 46, o.y + lay.by[n.id][0] + 7, lay.x1 + lay.w - lay.x0 - 310, BOOK_H - 14}
	kit.box(n.box, kit.CARD, 7)
	_, entered := kit.field(n.box, &n.text, "rename", n.fresh)
	focus := kit.ui.typing
	fresh := n.fresh
	n.fresh = false
	next := ""
	if kit.key(sdl.K_ESCAPE) {
		stop_rename()
		kit.ui.focus = 0
		return
	}
	if kit.key(sdl.K_TAB) { // on to the next one
		entered = true
		if i >= 0 && i + 1 < len(app.p.chapters) do next = app.p.chapters[i + 1].id
		if j >= 0 && j + 1 < len(app.p.books) do next = app.p.books[j + 1].id
	}
	if !entered && (focus || fresh) do return
	if n.text != (i >= 0 ? app.p.chapters[i].name : app.p.books[j].name) {
		push()
		if i >= 0 do model.rename_chapter(&app.p, n.id, n.text)
		else do model.name_book(&app.p, n.id, n.text)
		changed()
	}
	stop_rename()
	kit.ui.focus = 0
	if next != "" do rename(next)
}

// Files and Flow fold their books separately.
@(private = "file")
fold_key :: proc(id: string, flow: bool) -> string {return flow ? strings.concatenate({"flow ", id}, context.temp_allocator) : id}

folded :: proc(id: string, flow: bool) -> bool {return app.shut[fold_key(id, flow)]}

// Hide or show what is in a book.
fold_book :: proc(id: string) {
	flow := app.page == .Flow
	k := fold_key(id, flow)
	app.shut[k in app.shut ? k : strings.clone(k)] = !folded(id, flow)
	lay_changed()
}

show_selected :: proc() {
	if b := scope(""); folded(b, true) && model.book_at(&app.p, app.sel) < 0 do fold_book(b)
	arrange(lay.width)
	y, h: f32 = 0, CHAP_H
	if q, ok := lay.fy[app.sel]; ok do y, h = q[0], q[1]
	else if q, ok := lay.by[app.sel]; ok do y, h = q[0], BOOK_H
	else do y, h = lay.cy[app.sel], max(CHAP_H, lay.ch[app.sel])
	s := &app.flow_scroll
	if y - 30 < s.y do s.y = max(0, y - 30)
	else if y + h + 30 > s.y + s.r.h do s.y = y + h + 30 - s.r.h
}
