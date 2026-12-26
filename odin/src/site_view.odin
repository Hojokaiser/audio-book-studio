package main

// The corner of the opening screen that leads to the website: a QR code for the phone, and two buttons for this computer.
// The code is exactly as tall as the two buttons beside it.

import "core:strings"
import "kit"
import sdl "vendor:sdl3"

SITE :: "https://hojokaiser.github.io/audio-book-studio/" // after a change run packaging/qr.py
@(private = "file")
CODE := #load("../assets/site-qr.png")

@(private = "file")
visit :: proc(part: string) {
	url := strings.concatenate({SITE, part}, context.temp_allocator)
	if !sdl.OpenURL(strings.clone_to_cstring(url, context.temp_allocator)) do message("The website could not be opened", strings.clone(url))
}

site_corner :: proc(r: kit.Rect) {
	S, GAP, W :: 82, 6, 136 // two pixels a dot
	H :: (S - GAP) / 2
	x, y := r.x + r.w - S - GAP - W - 18, r.y + r.h - S - 18
	if kit.button({x, y, W, H}, "Buy me a coffee", tip = "Opens the website") do visit("#coffee")
	if kit.button({x, y + H + GAP, W, H}, "Download", tip = "The newest version, on the website") do visit("#download")
	q := kit.Rect{x + W + GAP, y, S, S}
	if kit.button(q, "", tip = "Scan it with your phone, or click to open the website", name = "Website") do visit("")
	@(static) code: kit.Picture
	if code.texture == nil do code = kit.make_picture(CODE)
	kit.picture(code, q)
}
