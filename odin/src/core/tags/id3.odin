package tags

// MP3: ID3 version 2.3, the one most players read.

import "../model"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:unicode/utf16"

@(private)
utf16_text :: proc(b: ^[dynamic]u8, s: string, end := false) {
	append(b, 0xFF, 0xFE)
	buf := make([]u16, len(s) + 1, context.temp_allocator)
	n := utf16.encode_string(buf, s)
	for u in buf[:n] do append(b, u8(u), u8(u >> 8))
	if end do append(b, 0, 0)
}

@(private)
frame :: proc(out: ^[dynamic]u8, id: string, body: []u8) {
	append(out, id)
	be32(out, len(body))
	append(out, 0, 0)
	append(out, ..body)
}

@(private)
text_frame :: proc(out: ^[dynamic]u8, id, text: string) {
	b := make([dynamic]u8, context.temp_allocator)
	append(&b, 1)
	utf16_text(&b, text)
	frame(out, id, b[:])
}

id3 :: proc(p: ^model.Project, marks: []model.Marker) -> []u8 {
	b := make([dynamic]u8)
	t := p.tags
	for x in ([][2]string{{"title", "TIT2"}, {"title", "TALB"}, {"author", "TPE1"}, {"author", "TPE2"}, {"narrator", "TCOM"},
		{"genre", "TCON"}, {"publisher", "TPUB"}, {"language", "TLAN"}}) {
		if t[x[0]] != "" do text_frame(&b, x[1], t[x[0]])
	}
	if y := t["year"]; y != "" do text_frame(&b, "TYER", y[:min(4, len(y))])
	body := make([dynamic]u8)
	if t["description"] != "" {
		append(&body, 1)
		append(&body, "eng")
		utf16_text(&body, "", true)
		utf16_text(&body, t["description"])
		frame(&b, "COMM", body[:])
	}
	own := make([dynamic]Pair)
	if t["series"] != "" do append(&own, Pair{"SERIES", t["series"]})
	if t["part"] != "" do append(&own, Pair{"SERIES-PART", t["part"]})
	append(&own, ..extra(p))
	for x in own {
		clear(&body)
		append(&body, 1)
		utf16_text(&body, x.name, true)
		utf16_text(&body, x.value)
		frame(&b, "TXXX", body[:])
	}
	if pic := picture(p); len(pic) > 0 {
		clear(&body)
		append(&body, 0)
		append(&body, mime(pic))
		append(&body, 0, 3)
		append(&body, "Cover")
		append(&body, 0)
		append(&body, ..pic)
		frame(&b, "APIC", body[:])
	}
	for m, i in marks {
		clear(&body)
		append(&body, fmt.tprintf("ch%d", i))
		append(&body, 0)
		be32(&body, m.start)
		be32(&body, m.end)
		for _ in 0 ..< 8 do append(&body, 0xFF)
		text_frame(&body, "TIT2", m.name)
		frame(&b, "CHAP", body[:])
	}
	// One table of contents holds at most 255 entries, so long books get a table of tables, and each book gets
	// its own table, for players that can show levels.
	toc :: proc(out: ^[dynamic]u8, id: string, flags: u8, children: []string, name := "") {
		b := make([dynamic]u8, context.temp_allocator)
		append(&b, id)
		append(&b, 0, flags, u8(len(children)))
		for c in children {
			append(&b, c)
			append(&b, 0)
		}
		if name != "" do text_frame(&b, "TIT2", name)
		frame(out, "CTOC", b[:])
	}
	Table :: struct {
		children: [dynamic]string,
		book:     string,
	}
	tables := make([dynamic]Table)
	for m, i in marks {
		n := len(tables)
		if n == 0 || len(tables[n - 1].children) == 250 || tables[n - 1].book != m.book {
			append(&tables, Table{book = m.book})
			n += 1
		}
		append(&tables[n - 1].children, fmt.aprintf("ch%d", i))
	}
	if len(tables) == 1 do toc(&b, "toc", 3, tables[0].children[:])
	else if len(tables) > 1 {
		ids := make([dynamic]string)
		for x, i in tables {
			id := fmt.aprintf("toc%d", i)
			append(&ids, id)
			k := model.book_at(p, x.book)
			toc(&b, id, 1, x.children[:], k >= 0 ? p.books[k].name : "")
		}
		toc(&b, "toc", 3, ids[:])
	}
	out := make([dynamic]u8)
	append(&out, "ID3")
	n := len(b)
	append(&out, 3, 0, 0, u8(n >> 21 & 127), u8(n >> 14 & 127), u8(n >> 7 & 127), u8(n & 127))
	append(&out, ..b[:])
	return out[:]
}

// Put the tag in front of bare MP3 frames.
write_mp3 :: proc(p: ^model.Project, bare, dest: string, marks: []model.Marker) -> string {
	f, e := os.open(dest, {.Write, .Create, .Trunc})
	if e != nil do return "The book could not be written."
	defer os.close(f)
	if _, bad := os.write(f, id3(p, marks)); bad != nil do return "The book could not be written."
	return append_file(f, bare, 0, -1)
}

// Copy part of a file to the end of an open one. n < 0: to its end.
append_file :: proc(to: ^os.File, path: string, from: i64, n: i64) -> string {
	f, e := os.open(path)
	if e != nil do return "The book could not be read."
	defer os.close(f)
	_, _ = os.seek(f, from, .Start)
	buf := make([]u8, 1 << 20)
	defer delete(buf)
	left := n
	for left != 0 {
		want := left < 0 ? i64(len(buf)) : min(left, i64(len(buf)))
		k, bad := os.read(f, buf[:want])
		if k <= 0 do break
		if _, w := os.write(to, buf[:k]); w != nil do return "The book could not be written. Is the disk full?"
		if left > 0 do left -= i64(k)
		if bad != nil do break
	}
	return left > 0 ? "The book is shorter than it should be." : ""
}

_ :: strings
