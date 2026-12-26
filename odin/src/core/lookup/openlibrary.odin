package lookup

// Open Library, for chapter names printed in books.

import "core:encoding/json"
import "core:fmt"
import "core:slice"
import "core:strings"

// Its books: title, author, year and cover. It knows nothing about readings.
openlibrary :: proc(title, author: string) -> (out: [dynamic]Result, err: Err) {
	q := make([dynamic]Query)
	append(&q, Query{"title", title}, Query{"limit", "10"}, Query{"fields", "key,title,subtitle,author_name,first_publish_year,cover_i"})
	if author != "" do append(&q, Query{"author", author})
	d, bad := fetch("https://openlibrary.org/search.json", ..q[:])
	if bad != "" do return nil, bad
	for v in arr(obj(d)["docs"]) {
		x := obj(v)
		r := Result{source = "Open Library", id = str(x["key"]), subtitle = line(str(x["subtitle"]))}
		if c := num(x["cover_i"]); c > 0 {
			r.thumb = fmt.aprintf("https://covers.openlibrary.org/b/id/%d-M.jpg", c)
			r.cover = fmt.aprintf("https://covers.openlibrary.org/b/id/%d-L.jpg", c)
		}
		names := make([dynamic]string)
		for a in arr(x["author_name"]) do if len(names) < 3 do append(&names, line(str(a)))
		set(&r.tags, "title", line(str(x["title"])))
		set(&r.tags, "author", strings.join(names[:], ", "))
		if y := num(x["first_publish_year"]); y > 0 do set(&r.tags, "year", fmt.aprint(y))
		if r.tags["title"] != "" do append(&out, r)
	}
	return
}

Printed :: struct {
	names:    []string,
	language: string,
	count:    int,
}

// Chapter names printed in the book: lists from different editions, the most common first.
printed :: proc(title, author: string, work := "") -> (out: [dynamic]Printed, err: Err) {
	works := make([dynamic]string)
	if work != "" do append(&works, work)
	else {
		q := make([dynamic]Query)
		append(&q, Query{"title", title}, Query{"limit", "3"}, Query{"fields", "key,title"})
		if author != "" do append(&q, Query{"author", author})
		d, bad := fetch("https://openlibrary.org/search.json", ..q[:])
		if bad != "" do return nil, bad
		docs := arr(obj(d)["docs"])
		for w in docs[:min(2, len(docs))] do append(&works, str(obj(w)["key"]))
	}
	for key in works {
		if !strings.has_prefix(key, "/works/OL") || strings.contains_any(key[7:], "/?#&") do continue
		e, wrong := fetch(strings.concatenate({"https://openlibrary.org", key, "/editions.json"}), Query{"limit", "200"})
		if wrong != "" do return nil, wrong
		next: for x in arr(obj(e)["entries"]) {
			names := contents(arr(obj(x)["table_of_contents"]))
			if names == nil do continue
			for &p in out do if same_names(p.names, names) {
				p.count += 1
				continue next
			}
			lang := ""
			if l := arr(obj(x)["languages"]); len(l) > 0 {
				lang = str(obj(l[0])["key"])
				lang = lang[max(0, len(lang) - 3):]
			}
			append(&out, Printed{names, lang, 1})
		}
		if len(out) > 0 do break
	}
	slice.stable_sort_by(out[:], proc(a, b: Printed) -> bool {return a.count > b.count})
	return
}

@(private)
same_names :: proc(a, b: []string) -> bool {
	if len(a) != len(b) do return false
	for x, i in a do if !strings.equal_fold(x, b[i]) do return false
	return true
}

// The chapters in a printed table of contents, without the pages around them. nil if it is not usable.
contents :: proc(toc: json.Array) -> []string {
	Row :: struct {
		numbered: bool,
		name:     string,
	}
	rows := make([dynamic]Row)
	n := 0
	for t in toc {
		r := Row{name = line(str(t))}
		if o, ok := t.(json.Object); ok {
			r.name = line(str(o["title"]))
			for w in strings.fields_proc(str(o["label"]), nonword, context.temp_allocator) do if is_number(w) do r.numbered = true
		}
		if rest, ok := after_number(r.name); ok do r = {true, rest}
		r.name = strings.trim_right(r.name, " -–—.")
		if r.numbered do n += 1
		append(&rows, r)
	}
	names := make([dynamic]string)
	plain := true
	for r in rows {
		if n * 2 > len(rows) ? !r.numbered : is_front(r.name) do continue
		if r.name == "" || strings.rune_count(r.name) > 120 do return nil
		if !is_plain(r.name) do plain = false
		append(&names, r.name)
	}
	return len(names) < 3 || plain ? nil : names[:]
}

// "Chapter 1: The Boy" and "2. The Glass" to the name.
@(private)
after_number :: proc(s: string) -> (rest: string, ok: bool) {
	t := s
	if len(t) > 8 && strings.equal_fold(t[:8], "chapter ") do t = strings.trim_left_space(t[8:])
	i := strings.index_proc(t, nonword)
	if i <= 0 || !is_number(t[:i]) do return
	t = strings.trim_left_space(t[i:])
	u := strings.trim_left(t, ".:)–—-")
	if len(u) == len(t) do return
	u = strings.trim_left_space(u)
	return u, u != ""
}
