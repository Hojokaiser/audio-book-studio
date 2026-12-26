package tags

// M4B: Apple's tags, which FFmpeg writes only in part. FFmpeg leaves the index (moov) at the end; here it gets our
// tags and moves to the front, so players can start at once.

import "../model"
import "core:os"
import "core:strings"

@(private)
atom :: proc(out: ^[dynamic]u8, name: string, parts: ..[]u8) {
	n := 8
	for p in parts do n += len(p)
	be32(out, n)
	append(out, name)
	for p in parts do append(out, ..p)
}

@(private)
bytes :: proc(s: string) -> []u8 {return transmute([]u8)s}

@(private)
item :: proc(out: ^[dynamic]u8, name: string, kind: u8, value: []u8) {
	d := make([dynamic]u8, context.temp_allocator)
	atom(&d, "data", {0, 0, 0, kind, 0, 0, 0, 0}, value)
	atom(out, name, d[:])
}

@(private)
own_item :: proc(out: ^[dynamic]u8, name, value: string) {
	d := make([dynamic]u8, context.temp_allocator)
	atom(&d, "mean", {0, 0, 0, 0}, bytes("com.apple.iTunes"))
	atom(&d, "name", {0, 0, 0, 0}, bytes(name))
	atom(&d, "data", {0, 0, 0, 1, 0, 0, 0, 0}, bytes(value))
	atom(out, "----", d[:])
}

@(private)
ilst :: proc(p: ^model.Project) -> []u8 {
	b := make([dynamic]u8)
	t := p.tags
	for x in ([][2]string{{"title", "\xa9nam"}, {"title", "\xa9alb"}, {"author", "\xa9ART"}, {"author", "aART"},
		{"narrator", "\xa9wrt"}, {"narrator", "\xa9nrt"}, {"year", "\xa9day"}, {"genre", "\xa9gen"}, {"description", "desc"},
		{"description", "ldes"}, {"description", "\xa9cmt"}, {"publisher", "\xa9pub"}}) {
		if t[x[0]] != "" do item(&b, x[1], 1, bytes(t[x[0]]))
	}
	for x in ([][2]string{{"SERIES", "series"}, {"SERIES-PART", "part"}, {"LANGUAGE", "language"}, {"PUBLISHER", "publisher"}}) {
		if t[x[1]] != "" do own_item(&b, x[0], t[x[1]])
	}
	for x in extra(p) do own_item(&b, x.name, x.value)
	item(&b, "stik", 21, {2}) // "audiobook", so Apple players put it on the right shelf
	item(&b, "pgap", 21, {1})
	if pic := picture(p); len(pic) > 0 do item(&b, "covr", picture_kind(pic) == "png" ? 14 : 13, pic)
	return b[:]
}

@(private)
Box :: struct {
	name: string,
	at, size, head: int,
}

@(private)
boxes :: proc(b: []u8) -> []Box {
	out := make([dynamic]Box, context.temp_allocator)
	for i := 0; i + 8 <= len(b); {
		n, h := get32(b[i:]), 8
		if n == 1 && i + 16 <= len(b) do n, h = get32(b[i + 8:]) << 32 | get32(b[i + 12:]), 16
		if n == 0 do n = len(b) - i
		if n < h || i + n > len(b) do break
		append(&out, Box{string(b[i + 4:][:4]), i, n, h})
		i += n
	}
	return out[:]
}

// The index with our tags in place of the old ones.
@(private)
retag :: proc(moov: []u8, p: ^model.Project) -> []u8 {
	hdlr, meta, udta, out := make([dynamic]u8), make([dynamic]u8), make([dynamic]u8), make([dynamic]u8)
	atom(&hdlr, "hdlr", {0, 0, 0, 0, 0, 0, 0, 0}, bytes("mdirappl"), {0, 0, 0, 0, 0, 0, 0, 0, 0})
	list := make([dynamic]u8)
	atom(&list, "ilst", ilst(p))
	atom(&meta, "meta", {0, 0, 0, 0}, hdlr[:], list[:])
	body := make([dynamic]u8)
	for x in boxes(moov[8:]) {
		d := moov[8:][x.at:][:x.size]
		if x.name != "udta" {
			append(&body, ..d)
			continue
		}
		for y in boxes(d[8:]) do if y.name != "meta" do append(&udta, ..d[8:][y.at:][:y.size]) // the chapter list stays
	}
	append(&udta, ..meta[:])
	atom(&body, "udta", udta[:])
	atom(&out, "moov", body[:])
	return out[:]
}

// Add to every place in the file that the index points to. False if a number gets too big for its field.
@(private)
shift :: proc(b: []u8, by: int) -> bool {
	for x in boxes(b) {
		d := b[x.at + x.head:][:x.size - x.head]
		switch x.name {
		case "trak", "mdia", "minf", "stbl", "moov":
			if !shift(d, by) do return false
		case "stco", "co64":
			wide := x.name == "co64" ? 8 : 4
			for i in 0 ..< get32(d[4:]) {
				q := d[8 + i * wide:]
				n := wide == 8 ? get32(q) << 32 | get32(q[4:]) : get32(q)
				n += by
				if wide == 4 && n > 0xffff_ffff do return false
				for k in 0 ..< wide do q[k] = u8(n >> uint(8 * (wide - 1 - k)))
			}
		}
	}
	return true
}

write_mp4 :: proc(p: ^model.Project, src, dest: string) -> string {
	BAD :: "The book has a structure this app does not understand."
	f, e := os.open(src)
	if e != nil do return "The book could not be read."
	defer os.close(f)
	total, _ := os.file_size(f)
	Span :: struct {
		name:   string,
		at, n:  i64,
	}
	spans := make([dynamic]Span)
	for at: i64 = 0; at + 8 <= total; {
		h: [16]u8
		_, _ = os.seek(f, at, .Start)
		_, _ = os.read(f, h[:])
		n := i64(get32(h[:]))
		if n == 1 do n = i64(get32(h[8:])) << 32 | i64(get32(h[12:]))
		if n == 0 do n = total - at
		if n < 8 || at + n > total do return BAD
		append(&spans, Span{strings.clone(string(h[4:8])), at, n})
		at += n
	}
	last := len(spans) - 1
	if last < 1 || spans[0].name != "ftyp" || spans[last].name != "moov" do return BAD
	moov := make([]u8, spans[last].n)
	_, _ = os.seek(f, spans[last].at, .Start)
	for got := 0; got < len(moov); {
		k, bad := os.read(f, moov[got:])
		if k <= 0 || bad != nil && got + k < len(moov) do return BAD
		got += k
	}
	index := retag(moov, p)
	front := shift(index, len(index))
	if !front do index = retag(moov, p) // a huge file without room for bigger numbers: leave the index at the end
	o, bad := os.open(dest, {.Write, .Create, .Trunc})
	if bad != nil do return "The book could not be written."
	defer os.close(o)
	for s, i in spans[:last] {
		if msg := append_file(o, src, s.at, s.n); msg != "" do return msg
		if i == 0 && front do if _, w := os.write(o, index); w != nil do return "The book could not be written."
	}
	if !front do if _, w := os.write(o, index); w != nil do return "The book could not be written."
	return ""
}
