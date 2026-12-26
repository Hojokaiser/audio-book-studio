// The project: files, books and chapters, and every change to them. Knows nothing about sound or windows.
//
// A file has one or more parts. Each part has a start time inside the file and a chapter ("" = it plays on
// without a mark of its own). All times are milliseconds. Several books can share one project; then every
// file belongs to a book, and the files of a book play in a row.
package model

import "base:runtime"
import "core:encoding/json"
import "core:fmt"
import "core:math/rand"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:unicode"

Part :: struct {
	id:      string,
	start:   int,
	chapter: string,
}

Mark :: struct {
	start: int,
	name:  string,
}

Tags :: map[string]string

File :: struct {
	id, path:        string,
	duration:        int,
	codec, profile:  string,
	rate, channels:  int,
	bits, bitrate:   int,
	tags:            Tags,
	marks:           [dynamic]Mark, // chapters found inside the file, used once when it is added
	cover:           string,
	book:            string,
	parts:           [dynamic]Part,
}

Chapter :: struct {
	id, name: string,
	auto:     bool, // the name was made up here, so the chapter may vanish when nothing uses it
}

Book :: struct {
	id, name: string,
	// used when every book becomes a file of its own
	tags:     Tags,
	more:     [dynamic]Pair,
	cover:    string,
	own:      bool, // has settings of its own instead of the shared ones
	out:      Out,
}

Pair :: struct {
	name, value: string,
}

Out :: struct {
	format:   string,
	copy:     bool,
	bitrate:  int,
	mono:     bool,
	names:    string, // how books show in chapter names: prefix, first or plain
	encoder:  string,
	preset:   string,
	apart:    bool, // one file for each book instead of one for all
}

Project :: struct {
	v:        int,
	tags:     Tags,
	more:     [dynamic]Pair,
	cover:    string,
	books:    [dynamic]Book,
	files:    [dynamic]File,
	chapters: [dynamic]Chapter,
	out:      Out,
}

Field :: struct {
	key, title: string,
}

FIELDS := [?]Field{
	{"title", "Title"}, {"author", "Author"}, {"narrator", "Narrator"}, {"series", "Series"},
	{"part", "Number in series"}, {"year", "Year"}, {"genre", "Genre"}, {"publisher", "Publisher"},
	{"language", "Language"}, {"description", "Description"},
}

empty :: proc() -> Project {
	return {v = 1, out = {format = "auto", copy = true, names = "prefix", encoder = "ffmpeg", preset = "c"}}
}

to_json :: proc(p: ^Project, pretty := false, allocator := context.allocator) -> string {
	d, err := json.marshal(p^, {pretty = pretty, use_spaces = true, spaces = 1, sort_maps_by_key = true}, allocator)
	return err == nil ? string(d) : ""
}

from_json :: proc(text: string) -> (p: Project, ok: bool) {
	p = empty()
	if json.unmarshal_string(text, &p) != nil do return {}, false
	return p, sound(&p)
}

// Is a project from a file whole? Everything it points to has to be there.
sound :: proc(p: ^Project) -> bool {
	for f in p.files {
		if f.id == "" || f.path == "" || f.duration <= 0 || len(f.parts) == 0 || f.parts[0].start != 0 do return false
		for a in f.parts do if a.chapter != "" && chapter_at(p, a.chapter) < 0 do return false
	}
	return true
}

new_id :: proc() -> string {
	return fmt.aprintf("%010x", rand.uint64() & 0xff_ffff_ffff)
}

file_at :: proc(p: ^Project, id: string) -> int {
	for f, i in p.files do if f.id == id do return i
	return -1
}

chapter_at :: proc(p: ^Project, id: string) -> int {
	for c, i in p.chapters do if c.id == id do return i
	return -1
}

book_at :: proc(p: ^Project, id: string) -> int {
	for b, i in p.books do if b.id == id do return i
	return -1
}

part_at :: proc(f: ^File, id: string) -> int {
	for a, i in f.parts do if a.id == id do return i
	return -1
}

clock :: proc(ms: int, tenths := false, allocator := context.temp_allocator) -> string {
	s := ms / 1000
	if tenths do return fmt.aprintf("%d:%02d:%02d.%d", s / 3600, s / 60 % 60, s % 60, ms % 1000 / 100, allocator = allocator)
	return fmt.aprintf("%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60, allocator = allocator)
}

// "1:02:03.5", "62:03" or "90" to milliseconds.
parse_clock :: proc(text: string) -> (ms: int, ok: bool) {
	t, _ := strings.replace_all(strings.trim_space(text), ",", ".", context.temp_allocator)
	bits := strings.split(t, ":", context.temp_allocator)
	if len(bits) > 3 do return 0, false
	total: f64
	for b, i in bits {
		dots := 0
		if b == "" || b[0] == '.' || b[len(b) - 1] == '.' do return 0, false
		for ch in b {
			if ch == '.' && i == len(bits) - 1 do dots += 1
			else if ch < '0' || ch > '9' do return 0, false
		}
		if dots > 1 do return 0, false
		v, good := strconv.parse_f64(b)
		if !good do return 0, false
		total = total * 60 + v
	}
	return int(total * 1000 + 0.5), true
}

// Compares names the way people count: 2 before 10.
natural_less :: proc(a, b: string) -> bool {
	return natural(a, b) < 0
}

natural :: proc(a, b: string) -> int {
	a, b := a, b
	digit :: proc(s: string) -> bool {return s != "" && s[0] >= '0' && s[0] <= '9'}
	for a != "" && b != "" {
		if digit(a) != digit(b) do return digit(a) ? -1 : 1
		if digit(a) {
			i, j := 0, 0
			for i < len(a) && digit(a[i:]) do i += 1
			for j < len(b) && digit(b[j:]) do j += 1
			x, y := strings.trim_left(a[:i], "0"), strings.trim_left(b[:j], "0")
			if len(x) != len(y) do return len(x) < len(y) ? -1 : 1
			if c := strings.compare(x, y); c != 0 do return c
			a, b = a[i:], b[j:]
			continue
		}
		x, n := next_rune(a)
		y, m := next_rune(b)
		if x != y do return x < y ? -1 : 1
		a, b = a[n:], b[m:]
	}
	return a == b ? 0 : a == "" ? -1 : 1
}

@(private)
next_rune :: proc(s: string) -> (rune, int) {
	for r, i in s {
		if i > 0 do return unicode.to_lower(first_rune(s)), i
		_ = r
	}
	return unicode.to_lower(first_rune(s)), len(s)
}

@(private)
first_rune :: proc(s: string) -> rune {
	for r in s do return r
	return 0
}

base_name :: proc(path: string) -> string {
	i := max(strings.last_index_byte(path, '/'), strings.last_index_byte(path, '\\'))
	return path[i + 1:]
}

dir_name :: proc(path: string) -> string {
	i := max(strings.last_index_byte(path, '/'), strings.last_index_byte(path, '\\'))
	return i < 0 ? "" : path[:i]
}

extension :: proc(path: string) -> string { // without the dot, small letters
	b := base_name(path)
	i := strings.last_index_byte(b, '.')
	return i <= 0 ? "" : strings.to_lower(b[i + 1:], context.temp_allocator)
}

// White space made into single blanks.
squeeze :: proc(s: string, allocator := context.allocator) -> string {
	return strings.join(strings.fields(s, context.temp_allocator), " ", allocator)
}

// A name for a chapter from its file name.
file_name :: proc(path: string) -> string {
	b := base_name(path)
	s := b
	if i := strings.last_index_byte(b, '.'); i > 0 do s = b[:i]
	t, _ := strings.replace_all(s, "_", " ", context.temp_allocator)
	out := squeeze(t)
	return out != "" ? out : strings.clone(b)
}

add_chapter :: proc(p: ^Project, name: string, auto := true) -> string {
	c := Chapter{new_id(), strings.clone(name), auto}
	append(&p.chapters, c)
	return c.id
}

// First number in a text like "3/12".
number :: proc(s: string) -> (n: int, ok: bool) {
	i := 0
	for i < len(s) && s[i] >= '0' && s[i] <= '9' do i += 1
	if i == 0 do return 0, false
	return strconv.parse_int(s[:i], 10)
}

distinct_names :: proc(names: []string) -> bool {
	seen := make(map[string]bool, allocator = context.temp_allocator)
	for n in names {
		if n == "" || seen[n] do return false
		seen[n] = true
	}
	return true
}

_ :: slice
_ :: runtime
