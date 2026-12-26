package kit

// Text: glyphs are drawn once into one big texture, in the exact size they are needed.

import "core:c"
import "core:math"
import "core:os"
import "core:strings"
import "core:unicode/utf8"
import sdl "vendor:sdl3"
import tt "vendor:stb/truetype"

@(private)
SIZE :: 2048
@(private)
WHITE :: Vec{1.5 / SIZE, 1.5 / SIZE}

@(private)
REGULAR := #load("../../assets/DejaVuSans.ttf")
@(private)
BOLD := #load("../../assets/DejaVuSans-Bold.ttf")

// For writing systems the built-in font does not have
@(private)
MORE_FONTS := [?]string{
	"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc", "/usr/share/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc",
	"/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc", "/run/host/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
	"/run/host/fonts/noto-cjk/NotoSansCJK-Regular.ttc", "/run/host/fonts/google-noto-cjk/NotoSansCJK-Regular.ttc",
	"C:\\Windows\\Fonts\\msyh.ttc", "C:\\Windows\\Fonts\\YuGothR.ttc", "C:\\Windows\\Fonts\\malgun.ttf", "C:\\Windows\\Fonts\\segoeui.ttf",
	"C:\\Windows\\Fonts\\Nirmala.ttf",
}

@(private)
Key :: struct {
	r:    rune,
	px:   i32, // size in quarter pixels
	bold: bool,
}
@(private)
Glyph :: struct {
	uv:   [4]f32,
	x, y: f32, // from the pen to the picture
	w, h: f32,
	adv:  f32,
}

@(private)
font_init :: proc() {
	append(&ui.fonts, tt.fontinfo{}, tt.fontinfo{})
	tt.InitFont(&ui.fonts[0], raw_data(REGULAR), 0)
	tt.InitFont(&ui.fonts[1], raw_data(BOLD), 0)
	ui.atlas = sdl.CreateTexture(ui.renderer, .RGBA32, .STATIC, SIZE, SIZE)
	_ = sdl.SetTextureBlendMode(ui.atlas, sdl.BLENDMODE_BLEND)
	atlas_clear()
}

@(private)
atlas_clear :: proc() {
	clear(&ui.glyphs)
	blank := make([]u32, SIZE * SIZE)
	defer delete(blank)
	for y in 0 ..< 4 do for x in 0 ..< 4 do blank[y * SIZE + x] = 0xffff_ffff
	_ = sdl.UpdateTexture(ui.atlas, nil, raw_data(blank), SIZE * 4)
	ui.pen, ui.row = {8, 1}, 0
}

@(private)
more_fonts :: proc() {
	if ui.more_loaded do return
	ui.more_loaded = true
	for f in MORE_FONTS {
		d, err := os.read_entire_file(f, context.allocator)
		if err != nil do continue
		i: tt.fontinfo
		if tt.InitFont(&i, raw_data(d), tt.GetFontOffsetForIndex(raw_data(d), 0)) do append(&ui.fonts, i)
	}
}

@(private)
glyph :: proc(r: rune, size: f32, bold: bool) -> Glyph {
	key := Key{r, i32(math.round(size * ui.scale * 4)), bold}
	if g, ok := ui.glyphs[key]; ok do return g
	font := bold ? 1 : 0
	n := tt.FindGlyphIndex(&ui.fonts[font], r)
	if n == 0 && r > 127 {
		more_fonts()
		for i in 2 ..< len(ui.fonts) do if k := tt.FindGlyphIndex(&ui.fonts[i], r); k != 0 {
			font, n = i, k
			break
		}
	}
	info := &ui.fonts[font]
	s := tt.ScaleForMappingEmToPixels(info, f32(key.px) / 4)
	adv, x0, y0, x1, y1: c.int
	tt.GetGlyphHMetrics(info, n, &adv, nil)
	tt.GetGlyphBitmapBoxSubpixel(info, n, s, s, 0, 0, &x0, &y0, &x1, &y1)
	g := Glyph{adv = f32(adv) * s, x = f32(x0), y = f32(y0), w = f32(x1 - x0), h = f32(y1 - y0)}
	if g.w > 0 && g.h > 0 {
		w, h := int(g.w), int(g.h)
		if ui.pen.x + w + 1 > SIZE do ui.pen, ui.row = {1, ui.pen.y + ui.row + 1}, 0
		if ui.pen.y + h + 1 > SIZE { // full: start over with the next frame
			ui.atlas_full = true
			return g
		}
		bits, pixels := make([]u8, w * h, context.temp_allocator), make([]u32, w * h, context.temp_allocator)
		tt.MakeGlyphBitmapSubpixel(info, raw_data(bits), c.int(w), c.int(h), c.int(w), s, s, 0, 0, n)
		for b, i in bits do pixels[i] = u32(b) << 24 | 0xff_ffff
		q := sdl.Rect{c.int(ui.pen.x), c.int(ui.pen.y), c.int(w), c.int(h)}
		_ = sdl.UpdateTexture(ui.atlas, &q, raw_data(pixels), c.int(w * 4))
		g.uv = {f32(ui.pen.x) / SIZE, f32(ui.pen.y) / SIZE, f32(ui.pen.x + w) / SIZE, f32(ui.pen.y + h) / SIZE}
		ui.pen.x += w + 1
		ui.row = max(ui.row, h)
	}
	ui.glyphs[key] = g
	return g
}

width :: proc(s: string, size: f32 = 14, bold := false) -> (w: f32) {
	for r in s do if r != '\n' do w += glyph(r, size, bold).adv
	return w / ui.scale
}

Align :: enum {
	Left,
	Right,
	Center,
}

// One line of text, centred on y. With w it is cut with an ellipsis when it is too long.
text :: proc(s: string, x, y: f32, col: Color, size: f32 = 14, bold := false, w: f32 = 0, align := Align.Left) -> f32 {
	s := s
	if w < 0 do return 0
	total := width(s, size, bold)
	dots := false
	if w > 0 && total > w + 0.5 {
		dots = true
		room := w - width("…", size, bold)
		total = 0
		for r, i in s {
			a := glyph(r, size, bold).adv / ui.scale
			if total + a > room {
				s = s[:i]
				break
			}
			total += a
		}
		total += width("…", size, bold)
	}
	x := x
	if align == .Right do x += w - total
	if align == .Center do x += (w - total) / 2
	r := Rect{x, y - size * 0.7, total, size * 1.4}
	if hidden(r) do return total
	if ui.record do append(&ui.seen, Seen{strings.clone(dots ? strings.concatenate({s, "…"}, context.temp_allocator) : s), overlap(r, ui.clip), ui.layer})
	command(ui.atlas)
	pen, base := math.round(x * ui.scale), math.round((y + size * 0.36) * ui.scale)
	put :: proc(pen: ^f32, base: f32, r: rune, size: f32, bold: bool, col: Color) {
		g := glyph(r, size, bold)
		if g.w > 0 {
			px, py := (math.round(pen^) + g.x) / ui.scale, (base + g.y) / ui.scale
			qx, qy := px + g.w / ui.scale, py + g.h / ui.scale
			a, b := vertex({px, py}, col, {g.uv[0], g.uv[1]}), vertex({qx, py}, col, {g.uv[2], g.uv[1]})
			d, e := vertex({qx, qy}, col, {g.uv[2], g.uv[3]}), vertex({px, qy}, col, {g.uv[0], g.uv[3]})
			triangle(a, b, d)
			triangle(a, d, e)
		}
		pen^ += g.adv
	}
	for ch in s do if ch != '\n' do put(&pen, base, ch, size, bold, col)
	if dots do put(&pen, base, '…', size, bold, col)
	return total
}

Span :: struct {
	a, b: int,
}

// Lines of a text that fit into w (0: only at line breaks).
wrap :: proc(s: string, w: f32, size: f32 = 14, bold := false) -> []Span {
	out := make([dynamic]Span, context.temp_allocator)
	start, blank := 0, -1
	x: f32
	for i := 0; i < len(s); {
		r, n := utf8.decode_rune(s[i:])
		if r == '\n' {
			append(&out, Span{start, i})
			i += n
			start, blank, x = i, -1, 0
			continue
		}
		a := glyph(r, size, bold).adv / ui.scale
		if w > 0 && x + a > w && i > start && r != ' ' {
			if blank >= start do i = blank + 1
			append(&out, Span{start, i})
			start, blank, x = i, -1, 0
			continue
		}
		if r == ' ' || r == '/' || r == '\\' do blank = i
		x += a
		i += n
	}
	append(&out, Span{start, len(s)})
	return out[:]
}

LINE :: 1.4 // line height

// Text over several lines from y down. Returns its height.
paragraph :: proc(s: string, x, y, w: f32, col: Color, size: f32 = 13, bold := false, draw := true) -> f32 {
	if s == "" do return 0
	lines := wrap(s, w, size, bold)
	h := size * LINE
	if draw do for l, i in lines do text(strings.trim_right_space(s[l.a:l.b]), x, y + (f32(i) + 0.5) * h, col, size, bold)
	return f32(len(lines)) * h
}
