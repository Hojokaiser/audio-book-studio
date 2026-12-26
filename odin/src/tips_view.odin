package main

// The line above the flow after a search: how many chapters were found, or the question how many there are.

import "core/model"
import "core:fmt"
import "core:strings"
import "kit"

@(private = "file")
Tip :: struct {
	book:   string,
	found:  int, // 0: nothing was found, so the user has to say
	amount: f64,
}
@(private = "file")
tips: [dynamic]Tip

clear_tips :: proc() {clear(&tips)}

add_tip :: proc(book: string, found: int) {
	append(&tips, Tip{strings.clone(book), found, f64(max(1, len(model.chapters_of(&app.p, book))))})
}

// Questions come first. Returns how much room it took.
draw_tip :: proc(r: kit.Rect) -> f32 {
	p := &app.p
	#reverse for t, i in tips do if len(model.files_of(p, t.book)) == 0 || t.book == "" && len(p.books) > 0 do ordered_remove(&tips, i)
	if len(tips) == 0 do return 0
	at := 0
	#reverse for t, i in tips do if t.found == 0 do at = i
	t := &tips[at]
	files, now := len(model.files_of(p, t.book)), len(model.chapters_of(p, t.book))
	H :: 58
	q := kit.Rect{r.x + 14, r.y + 8, r.w - 28, H - 8}
	kit.box({r.x, r.y, r.w, H}, kit.BG)
	kit.box(q, kit.mix(kit.BG, t.found > 0 ? kit.GOOD : kit.ACCENT, 0.16), 9)
	mid := q.y + q.h / 2
	name := book_title(t.book)
	if len(tips) > 1 do name = fmt.tprintf("%s (%d more)", name, len(tips) - 1)
	x := q.x + 14
	end := q.x + q.w - 10
	place :: proc(end: ^f32, y: f32, label: string, style := kit.Style.Normal, tip := "") -> bool {
		w := kit.button_width(label)
		end^ -= w + 6
		return kit.button({end^ + 6, y - 16, w, 32}, label, style = style, tip = tip)
	}
	if t.found > 0 {
		wait := 0
		for c in p.chapters do if c.id not_in app.now.parts do wait += 1
		ok := place(&end, mid, "OK", .Main)
		s := fmt.tprintf("%d chapter%s found, %d file%s.", t.found, plural(t.found), files, plural(files))
		if wait > 0 do s = fmt.tprintf("%s %d chapter%s for a file: drag a dot there.", s, wait, wait == 1 ? " still waits" : "s still wait")
		else do s = fmt.tprintf("%s Join or divide them here if something is wrong.", s)
		kit.text(name, x, mid - 9, kit.FG, 13, true, end - x)
		kit.text(s, x, mid + 9, kit.DIM, 12, w = end - x)
		if ok do ordered_remove(&tips, at)
		return H
	}
	book := t.book
	keep := place(&end, mid, now == files || now < 1 ? "Close" : fmt.tprintf("Keep %d", now), .Flat, "The chapters stay as they are")
	each := now != files && place(&end, mid, "One per file", tip = "Every file becomes a chapter")
	set := place(&end, mid, "Find the places", .Main, "Listens for pauses and suggests where the chapters start")
	end -= 130
	if kit.button({end, mid - 16, 32, 32}, "", .Minus, tip = "Less") do t.amount = max(1, t.amount - 1)
	kit.number_field({end + 36, mid - 16, 50, 32}, &t.amount, 1, 999, "tip amount", #location())
	if kit.button({end + 90, mid - 16, 32, 32}, "", .Plus, tip = "More") do t.amount = min(999, t.amount + 1)
	end -= 12
	kit.text(name, x, mid - 9, kit.FG, 13, true, end - x)
	kit.text(fmt.tprintf("Not found online. How many chapters does it have? It has %d file%s.", files, plural(files)), x, mid + 9, kit.DIM, 12, w = end - x)
	n := int(t.amount)
	if keep || each || set do ordered_remove(&tips, at)
	if set do set_amount(n, book)
	else if each {
		push()
		model.per_file(p, book)
		changed()
	}
	return H
}
