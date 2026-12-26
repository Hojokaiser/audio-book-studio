// The immediate-mode kit: shapes, text, input and widgets on top of SDL3. Knows nothing about audiobooks.
package kit

// Shapes with soft edges, collected in one list and drawn at the end of the frame.

import "core:c"
import "core:math"
import sdl "vendor:sdl3"

Color :: [4]f32
Vec :: [2]f32
Rect :: struct {
	x, y, w, h: f32,
}

hex :: proc "contextless" (v: u32, a: f32 = 1) -> Color {
	return {f32(v >> 16 & 255) / 255, f32(v >> 8 & 255) / 255, f32(v & 255) / 255, a}
}
fade :: proc(c: Color, a: f32) -> Color {return {c.r, c.g, c.b, c.a * a}}

mix :: proc(a, b: Color, t: f32) -> Color {return a + (b - a) * t}

inside :: proc(r: Rect, p: Vec) -> bool {return p.x >= r.x && p.x < r.x + r.w && p.y >= r.y && p.y < r.y + r.h}
shrink :: proc(r: Rect, d: f32) -> Rect {return {r.x + d, r.y + d, r.w - 2 * d, r.h - 2 * d}}
overlap :: proc(a, b: Rect) -> Rect {
	x, y := max(a.x, b.x), max(a.y, b.y)
	return {x, y, max(0, min(a.x + a.w, b.x + b.w) - x), max(0, min(a.y + a.h, b.y + b.h) - y)}
}

@(private)
Command :: struct {
	clip:         Rect,
	texture:      ^sdl.Texture,
	first, count: int,
}

@(private)
command :: proc(texture: ^sdl.Texture) {
	n := len(ui.commands)
	if n > 0 && ui.commands[n - 1].texture == texture && ui.commands[n - 1].clip == ui.clip do return
	append(&ui.commands, Command{ui.clip, texture, len(ui.indices), 0})
}

@(private)
vertex :: proc(p: Vec, col: Color, uv: Vec) -> c.int {
	append(&ui.vertices, sdl.Vertex{position = {p.x * ui.scale, p.y * ui.scale}, color = {col.r, col.g, col.b, col.a * ui.alpha}, tex_coord = {uv.x, uv.y}})
	return c.int(len(ui.vertices) - 1)
}

@(private)
triangle :: proc(a, b, d: c.int) {
	append(&ui.indices, a, b, d)
	ui.commands[len(ui.commands) - 1].count += 3
}

@(private)
strip :: proc(a, b: []c.int, closed: bool) {
	n := len(a)
	for i in 0 ..< (closed ? n : n - 1) {
		j := (i + 1) % n
		triangle(a[i], b[i], a[j])
		triangle(b[i], b[j], a[j])
	}
}

// Points around a rounded box, moved outwards by `grow`.
@(private)
outline :: proc(r: Rect, radius, grow: f32) -> []Vec {
	rad := min(radius, r.w / 2, r.h / 2)
	n := clamp(int(rad * ui.scale / 1.5), 1, 12)
	out := make([]Vec, 4 * (n + 1), context.temp_allocator)
	corners := [4]Vec{{r.x + r.w - rad, r.y + r.h - rad}, {r.x + rad, r.y + r.h - rad}, {r.x + rad, r.y + rad}, {r.x + r.w - rad, r.y + rad}}
	for ctr, k in corners do for i in 0 ..= n {
		a := (f32(k) + f32(i) / f32(n)) * math.PI / 2
		out[k * (n + 1) + i] = ctr + Vec{math.cos(a), math.sin(a)} * max(0, rad + grow) + (rad + grow < 0 ? Vec{k == 0 || k == 3 ? 1 : -1, k < 2 ? 1 : -1} * (rad + grow) : {})
	}
	return out
}

@(private)
ring_of :: proc(pts: []Vec, col: Color) -> []c.int {
	out := make([]c.int, len(pts), context.temp_allocator)
	for p, i in pts do out[i] = vertex(p, col, WHITE)
	return out
}

@(private)
hidden :: proc(r: Rect) -> bool {
	o := overlap(r, ui.clip)
	return o.w <= 0 || o.h <= 0
}

// A filled box. soft: width of the blurred edge, for shadows.
box :: proc(r: Rect, col: Color, radius: f32 = 0, soft: f32 = 0) {
	if r.w <= 0 || r.h <= 0 || col.a <= 0 || hidden({r.x - soft, r.y - soft, r.w + 2 * soft, r.h + 2 * soft}) do return
	command(ui.atlas)
	f := soft > 0 ? soft : 0.5 / ui.scale
	a, b := ring_of(outline(r, radius, -f), col), ring_of(outline(r, radius, f), fade(col, 0))
	mid := vertex({r.x + r.w / 2, r.y + r.h / 2}, col, WHITE)
	for i in 0 ..< len(a) do triangle(mid, a[i], a[(i + 1) % len(a)])
	strip(a, b, true)
}

frame :: proc(r: Rect, col: Color, radius: f32 = 0, width: f32 = 1) {
	if hidden(r) do return
	command(ui.atlas)
	f := 0.5 / ui.scale
	a, b := ring_of(outline(r, radius, f), fade(col, 0)), ring_of(outline(r, radius, -f), col)
	d, e := ring_of(outline(r, radius, -width + f), col), ring_of(outline(r, radius, -width - f), fade(col, 0))
	strip(a, b, true)
	strip(b, d, true)
	strip(d, e, true)
}

dot :: proc(p: Vec, r: f32, col: Color) {box({p.x - r, p.y - r, 2 * r, 2 * r}, col, r)}

path :: proc(pts: []Vec, col: Color, width: f32 = 1.5, caps := true) {
	if len(pts) < 2 do return
	command(ui.atlas)
	f, h := 0.5 / ui.scale, width / 2
	rows: [4][]c.int
	for &r in rows do r = make([]c.int, len(pts), context.temp_allocator)
	for p, i in pts {
		d := pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)]
		l := math.sqrt(d.x * d.x + d.y * d.y)
		n: Vec = l > 0 ? {-d.y / l, d.x / l} : {0, 1}
		k: f32 = 1
		if i > 0 && i < len(pts) - 1 { // keep the width around corners
			e := p - pts[i - 1]
			m := math.sqrt(e.x * e.x + e.y * e.y)
			if m > 0 do k = min(2, 1 / max(0.3, abs((-e.y * n.x + e.x * n.y) / m)))
		}
		rows[0][i], rows[1][i] = vertex(p + n * (h + f) * k, fade(col, 0), WHITE), vertex(p + n * max(0, h - f) * k, col, WHITE)
		rows[2][i], rows[3][i] = vertex(p - n * max(0, h - f) * k, col, WHITE), vertex(p - n * (h + f) * k, fade(col, 0), WHITE)
	}
	for i in 0 ..< 3 do strip(rows[i], rows[i + 1], false)
	if caps && width > 1.6 && col.a > 0.95 {
		dot(pts[0], h, col)
		dot(pts[len(pts) - 1], h, col)
	}
}

line :: proc(a, b: Vec, col: Color, width: f32 = 1.5) {path({a, b}, col, width)}

// The S-shaped line between a dot and a chapter.
curve :: proc(a, b: Vec, col: Color, width: f32, dashed := false) {
	k := max(40, abs(b.x - a.x) * 0.45)
	N :: 40
	pts: [N + 1]Vec
	for i in 0 ..= N {
		t := f32(i) / N
		u := 1 - t
		pts[i] = a * u * u * u + Vec{a.x + k, a.y} * 3 * u * u * t + Vec{b.x - k, b.y} * 3 * u * t * t + b * t * t * t
	}
	if !dashed do path(pts[:], col, width)
	else do for i := 0; i < N; i += 2 do path(pts[i:i + 2], col, width)
}

clip :: proc(r: Rect) -> (old: Rect) {
	old = ui.clip
	ui.clip = overlap(old, r)
	return
}

image :: proc(t: ^sdl.Texture, r: Rect) {
	if t == nil || hidden(r) do return
	command(t)
	a, b := vertex({r.x, r.y}, 1, {0, 0}), vertex({r.x + r.w, r.y}, 1, {1, 0})
	d, e := vertex({r.x + r.w, r.y + r.h}, 1, {1, 1}), vertex({r.x, r.y + r.h}, 1, {0, 1})
	triangle(a, b, d)
	triangle(a, d, e)
}

@(private)
flush :: proc() {
	r := ui.renderer
	_ = sdl.SetRenderDrawColor(r, 0, 0, 0, 255)
	_ = sdl.RenderClear(r)
	for m in ui.commands do if m.count > 0 {
		x0, y0 := math.floor(m.clip.x * ui.scale), math.floor(m.clip.y * ui.scale)
		q := sdl.Rect{c.int(x0), c.int(y0), c.int(math.ceil((m.clip.x + m.clip.w) * ui.scale) - x0), c.int(math.ceil((m.clip.y + m.clip.h) * ui.scale) - y0)}
		if q.w <= 0 || q.h <= 0 do continue
		_ = sdl.SetRenderClipRect(r, &q)
		_ = sdl.RenderGeometry(r, m.texture, raw_data(ui.vertices), c.int(len(ui.vertices)), raw_data(ui.indices[m.first:]), c.int(m.count))
	}
	_ = sdl.SetRenderClipRect(r, nil)
	clear(&ui.commands)
	clear(&ui.vertices)
	clear(&ui.indices)
}
