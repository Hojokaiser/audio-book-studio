package lookup

// Tells real chapter names from plain numbers and credits.

import "../model"
import "core:slice"
import "core:strings"
import "core:unicode"

WORDS := [?]string{"zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
	"thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen", "twenty"}

@(private)
nonword :: proc(r: rune) -> bool {return !unicode.is_letter(r) && !unicode.is_digit(r) && r != '_'}

@(private)
trimmed :: proc(s: string) -> string {
	return strings.to_lower(strings.trim_right_proc(strings.trim_left_proc(s, nonword), nonword), context.temp_allocator)
}

// 12, xii or twelve
is_number :: proc(s: string) -> bool {
	low := strings.to_lower(s, context.temp_allocator)
	if low == "" do return false
	if slice.contains(WORDS[:], low) do return true
	digits, roman := true, true
	for c in low {
		if c < '0' || c > '9' do digits = false
		if !strings.contains_rune("ivxlc", c) do roman = false
	}
	return digits || roman
}

// "Chapter 3", "III" and the like: no real name.
is_plain :: proc(name: string) -> bool {
	s := trimmed(name)
	for w in ([]string{"chapter", "kapitel", "chapitre", "capítulo", "capitulo", "capitolo", "track", "part"}) {
		if strings.has_prefix(s, w) do return is_number(strings.trim_left_proc(s[len(w):], nonword))
	}
	return is_number(s)
}

is_credits :: proc(name: string) -> bool {
	switch trimmed(name) {
	case "opening credits", "end credits", "closing credits", "intro", "outro", "credits": return true
	}
	return false
}

// The pages around the chapters of a printed book.
is_front :: proc(name: string) -> bool {
	s := strings.to_lower(strings.trim_left_proc(name, nonword), context.temp_allocator)
	for w in ([]string{"list of", "note on", "introduction", "foreword", "preface", "contents", "illustrations", "dedication",
		"acknowledgement", "acknowledgment", "about the", "copyright", "index", "bibliography", "appendi", "title page", "cover"}) {
		if strings.has_prefix(s, w) do return true
	}
	first := s
	if i := strings.index_proc(s, nonword); i >= 0 do first = s[:i]
	return first == "note" || first == "notes" || first == "map" || first == "maps"
}

// Give plain "Chapter 1" marks their printed names. Not ok if the numbers do not agree.
merge :: proc(marks: []model.Mark, names: []string) -> (out: []model.Mark, ok: bool) {
	n := plain_count(marks)
	if n != len(names) || n * 2 < len(marks) do return nil, false
	out = slice.clone(marks)
	k := 0
	for &m in out do if is_plain(m.name) {
		m.name = strings.concatenate({strings.trim(m.name, " .:"), ": ", names[k]})
		k += 1
	}
	return out, true
}

@(private)
plain_count :: proc(marks: []model.Mark) -> (n: int) {
	for m in marks do if is_plain(m.name) do n += 1
	return
}

List :: struct {
	label: string,
	marks: []model.Mark,
	timed: bool,
}

// Which list to show first for a book with this many chapters: real names, as long as they fit. -1: none
best :: proc(lists: []List, count: int) -> int {
	found, low := -1, 9
	for l, i in lists {
		r := (l.timed || len(l.marks) == count ? 0 : 2) + (plain_count(l.marks) * 2 > len(l.marks) ? 1 : 0)
		if r < low do found, low = i, r
	}
	return found
}
