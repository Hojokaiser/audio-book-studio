// Tags: read from FFmpeg's names, written as ID3, MP4 atoms or Vorbis comments.
package tags

import "../model"
import "core:encoding/base64"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"

Pair :: model.Pair

// our name: the names other programs use, best first
READ := [?]struct {
	key:   string,
	names: []string,
}{
	{"title", {"title"}}, {"album", {"album"}}, {"author", {"album_artist", "artist", "author"}},
	{"narrator", {"narrator", "nrt", "©nrt", "composer"}}, {"series", {"series", "mvnm"}},
	{"part", {"series-part", "part", "mvin"}}, {"year", {"date", "year", "tyer"}}, {"genre", {"genre"}},
	{"publisher", {"publisher", "tpub", "organization"}}, {"language", {"language", "tlan"}},
	{"description", {"description", "synopsis", "comment"}}, {"track", {"track"}}, {"disc", {"disc"}},
}
VORBIS := [?]struct {
	key:   string,
	names: []string,
}{
	{"title", {"TITLE", "ALBUM"}}, {"author", {"ARTIST", "ALBUMARTIST"}}, {"narrator", {"COMPOSER", "NARRATOR"}},
	{"series", {"SERIES"}}, {"part", {"SERIES-PART"}}, {"year", {"DATE"}}, {"genre", {"GENRE"}}, {"publisher", {"PUBLISHER"}},
	{"language", {"LANGUAGE"}}, {"description", {"DESCRIPTION"}},
}

// Tags of the stream and then of the file, which win, under our own names.
read :: proc(sources: ..json.Object) -> model.Tags {
	low := make(map[string]string, allocator = context.temp_allocator)
	for o in sources do for k, v in o {
		if s, ok := v.(json.String); ok do low[strings.to_lower(k, context.temp_allocator)] = strings.trim_space(s)
	}
	// FFmpeg 9.1 shows the language of a comment: comment-eng
	for o in sources do for k, v in o {
		n := len(k) - 4
		if s, ok := v.(json.String); ok && n > 0 && k[n] == '-' {
			name := strings.to_lower(k[:n], context.temp_allocator)
			if low[name] == "" do low[name] = strings.trim_space(s)
		}
	}
	out := make(model.Tags)
	for r in READ do for n in r.names do if low[n] != "" {
		if !(r.key == "language" && low[n] == "und") do out[r.key] = strings.clone(low[n])
		break
	}
	return out
}

picture_kind :: proc(d: []u8) -> string {
	if len(d) > 8 && d[0] == 0xFF && d[1] == 0xD8 && d[2] == 0xFF do return "jpg"
	if len(d) > 8 && string(d[:4]) == "\x89PNG" do return "png"
	return ""
}

mime :: proc(d: []u8) -> string {return picture_kind(d) == "png" ? "image/png" : "image/jpeg"}

picture :: proc(p: ^model.Project) -> []u8 {
	if p.cover == "" do return nil
	d, _ := os.read_entire_file(p.cover, context.allocator)
	return d
}

extra :: proc(p: ^model.Project) -> []Pair {
	out := make([dynamic]Pair)
	for m in p.more {
		n, v := strings.trim_space(m.name), strings.trim_space(m.value)
		if n != "" && v != "" do append(&out, Pair{n, m.value})
	}
	return out[:]
}

// Name and value pairs for Vorbis comments and Matroska.
pairs :: proc(p: ^model.Project) -> []Pair {
	out := make([dynamic]Pair)
	for r in VORBIS do if v := p.tags[r.key]; v != "" do for n in r.names do append(&out, Pair{n, v})
	append(&out, ..extra(p))
	return out[:]
}

// Chapters and tags in FFmpeg's own text format.
ffmeta :: proc(list: []Pair, marks: []model.Marker) -> string {
	b := strings.builder_make()
	esc :: proc(b: ^strings.Builder, s: string) {
		for i in 0 ..< len(s) {
			switch s[i] {
			case '\\', '=', ';', '#', '\n': strings.write_byte(b, '\\')
			}
			strings.write_byte(b, s[i])
		}
	}
	strings.write_string(&b, ";FFMETADATA1\n")
	for x in list {
		esc(&b, x.name)
		strings.write_byte(&b, '=')
		esc(&b, x.value)
		strings.write_byte(&b, '\n')
	}
	for m in marks {
		fmt.sbprintf(&b, "[CHAPTER]\nTIMEBASE=1/1000\nSTART=%d\nEND=%d\ntitle=", m.start, m.end)
		esc(&b, m.name)
		strings.write_byte(&b, '\n')
	}
	return strings.to_string(b)
}

// Opus keeps its cover as a comment: a FLAC picture block in base64.
opus_pairs :: proc(p: ^model.Project) -> []Pair {
	out := make([dynamic]Pair)
	names: for x in pairs(p) {
		for c in x.name do if c < 32 || c > 125 || c == '=' do continue names
		append(&out, x)
	}
	if pic := picture(p); len(pic) > 0 {
		b := make([dynamic]u8)
		m := mime(pic)
		be32(&b, 3)
		be32(&b, len(m))
		append(&b, m)
		for _ in 0 ..< 5 do be32(&b, 0) // no description; size and colours unknown
		be32(&b, len(pic))
		append(&b, ..pic)
		append(&out, Pair{"METADATA_BLOCK_PICTURE", base64.encode(b[:])})
	}
	return out[:]
}

@(private)
be32 :: proc(b: ^[dynamic]u8, n: int) {append(b, u8(n >> 24), u8(n >> 16), u8(n >> 8), u8(n))}

@(private)
get32 :: proc(b: []u8) -> int {return int(b[0]) << 24 | int(b[1]) << 16 | int(b[2]) << 8 | int(b[3])}
