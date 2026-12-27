package main

// The bottom of the opening screen leads to the website: the download and a QR code for the phone in the right corner, coffee in
// the left one: small and faint until the mouse is over it, so it never gets in the way. The addresses come from the sealed credit.

import "core/credit"
import "core:fmt"
import "core:strings"
import "kit"
import sdl "vendor:sdl3"

visit :: proc(url: string) {
	if !sdl.OpenURL(strings.clone_to_cstring(url, context.temp_allocator)) do message("The website could not be opened", strings.clone(url))
}

// An address as people read it.
short_url :: proc(url: string) -> string {return strings.trim_suffix(strings.trim_prefix(url, "https://"), "/")}

site_corner :: proc(r: kit.Rect) {
	S, GAP, EDGE :: 82, 8, 18 // the code has two pixels a dot
	W, H :: 136, 38
	by := credit.read()
	bottom := r.y + r.h - EDGE
	c := kit.Rect{r.x + EDGE - 8, bottom - 28, kit.width("Buy me a coffee", 13, true) + 16, 28} // the words start at the edge, the button has no background
	old := kit.ui.alpha
	if !kit.inside(c, kit.ui.mouse) do kit.ui.alpha *= 0.6
	coffee := kit.button(c, "Buy me a coffee", style = .Flat, tip = fmt.tprintf("Opens %s", short_url(by.coffee)))
	kit.ui.alpha = old
	if coffee do visit(by.coffee)
	q := kit.Rect{r.x + r.w - EDGE - S, bottom - S, S, S}
	if kit.button({q.x - GAP - W, bottom - H, W, H}, "Download", tip = "The newest version, on the website") do visit(strings.concatenate({by.page, "#download"}, context.temp_allocator))
	if kit.button(q, "", tip = "Scan it with your phone, or click to open the website", name = "Website") do visit(by.page)
	@(static) code: kit.Picture
	if code.texture == nil do code = kit.make_code(by.code)
	kit.picture(code, q)
}

// A copy whose credit was changed shows only this. The address is written here, because the changed file cannot be trusted.
changed_page :: proc() {
	s := kit.ui.size
	kit.box({0, 0, s.x, s.y}, kit.BG)
	w := min(s.x - 60, 560)
	x, y := (s.x - w) / 2, s.y / 2 - 90
	kit.text("This copy was changed", x, y, kit.FG, 24, true)
	y += 48
	y += kit.paragraph("The file that says who made this app is missing, damaged or was changed, so the app does not start. Your books and projects are safe.", x, y, w, kit.DIM, 15) + 18
	y += kit.paragraph("The real app is free, for everyone:", x, y, w, kit.DIM, 15) + 14
	kit.text("hojokaiser.github.io/audio-book-studio", x, y, kit.FG, 16, true)
}
