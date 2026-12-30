package kit

// Pictures: covers and thumbnails, made small once and kept.

import "core:c"
import "core:math"
import "core:os"
import "core:strings"
import sdl "vendor:sdl3"
import stb "vendor:stb/image"

Picture :: struct {
	texture: ^sdl.Texture,
	w, h:    f32,
}

@(private)
ICON := #load("../../assets/icon.png")

// The icon of the window, for title bars and docks that take it from the program.
@(private)
window_icon :: proc() {
	w, h, n: c.int
	px := stb.load_from_memory(raw_data(ICON), c.int(len(ICON)), &w, &h, &n, 4)
	if px == nil do return
	defer stb.image_free(px)
	s := sdl.CreateSurfaceFrom(w, h, .RGBA32, px, w * 4)
	if s == nil do return
	defer sdl.DestroySurface(s)
	_ = sdl.SetWindowIcon(ui.window, s)
}

@(private)
kept: map[string]Picture

make_picture :: proc(data: []u8) -> (p: Picture) {
	w, h, n: c.int
	if len(data) == 0 do return
	if !(stb.info_from_memory(raw_data(data), c.int(len(data)), &w, &h, &n) != 0) || w > 12000 || h > 12000 do return
	px := stb.load_from_memory(raw_data(data), c.int(len(data)), &w, &h, &n, 4)
	if px == nil do return
	defer stb.image_free(px)
	MOST :: 512
	use, tw, th := ([^]u8)(px), w, h
	small: []u8
	if m := max(w, h); m > MOST {
		tw, th = max(1, w * MOST / m), max(1, h * MOST / m)
		small = make([]u8, int(tw * th) * 4)
		stb.resize_uint8_srgb(px, i64(w), i64(h), 0, raw_data(small), i64(tw), i64(th), 0, .RGBA)
		use = raw_data(small)
	}
	defer delete(small)
	p = {sdl.CreateTexture(ui.renderer, .RGBA32, .STATIC, tw, th), f32(tw), f32(th)}
	_ = sdl.UpdateTexture(p.texture, nil, use, tw * 4)
	_ = sdl.SetTextureScaleMode(p.texture, .LINEAR)
	return
}

// A QR code from its rows of 0 and 1, with the four empty dots around it that belong to it. Quieter than black on white, and still easy to scan.
make_code :: proc(rows: []string) -> (p: Picture) {
	EDGE, DOT :: 4, 6
	INK, PAPER :: [4]u8{0x17, 0x17, 0x2b, 255}, [4]u8{0xd3, 0xd2, 0xe2, 255}
	if len(rows) == 0 do return
	n := (len(rows) + 2 * EDGE) * DOT
	px := make([][4]u8, n * n, context.temp_allocator)
	for &d, i in px {
		x, y := i % n / DOT - EDGE, i / n / DOT - EDGE
		d = y >= 0 && y < len(rows) && x >= 0 && x < len(rows[y]) && rows[y][x] == '1' ? INK : PAPER
	}
	p = {sdl.CreateTexture(ui.renderer, .RGBA32, .STATIC, i32(n), i32(n)), f32(n), f32(n)}
	_ = sdl.UpdateTexture(p.texture, nil, raw_data(px), i32(n) * 4)
	_ = sdl.SetTextureScaleMode(p.texture, .LINEAR)
	return
}

drop_picture :: proc(p: Picture) {if p.texture != nil do sdl.DestroyTexture(p.texture)}

// The picture in this file, loaded once.
picture_of :: proc(path: string) -> Picture {
	if p, ok := kept[path]; ok do return p
	d, err := os.read_entire_file(path, context.allocator)
	defer delete(d)
	p := err == nil ? make_picture(d) : {}
	kept[strings.clone(path)] = p
	return p
}

forget_picture :: proc(path: string) {
	if p, ok := kept[path]; ok {
		if p.texture != nil do sdl.DestroyTexture(p.texture)
		delete_key(&kept, path)
	}
}

// Draw it as large as possible inside r.
picture :: proc(p: Picture, r: Rect) {
	if p.texture == nil {
		box(r, FIELD, 8)
		draw_icon(.Book, {r.x + r.w * .3, r.y + r.h * .3, r.w * .4, r.h * .4}, hex(0xffffff, 0.2))
		return
	}
	k := min(r.w / p.w, r.h / p.h)
	w, h := math.round(p.w * k), math.round(p.h * k)
	image(p.texture, {r.x + (r.w - w) / 2, r.y + (r.h - h) / 2, w, h})
}
