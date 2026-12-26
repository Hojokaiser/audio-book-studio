package lookup

// Audible's public catalogue.

import "../model"
import "core:strings"

STORES := [?][2]string{{"com", "United States"}, {"co.uk", "United Kingdom"}, {"ca", "Canada"}, {"com.au", "Australia"}, {"in", "India"},
	{"de", "Germany"}, {"fr", "France"}, {"it", "Italy"}, {"es", "Spain"}, {"com.br", "Brazil"}, {"co.jp", "Japan"}}

Result :: struct {
	source, id, store:      string,
	length:                 int,
	thumb, cover, subtitle: string,
	tags:                   model.Tags,
	chapters:               []model.Mark, // only when the search itself brings them
}

@(private)
first_of :: proc(a, b: string) -> string {return a != "" ? a : b}

audible :: proc(title, author, store: string) -> (out: [dynamic]Result, err: Err) {
	q := make([dynamic]Query)
	append(&q, Query{"num_results", "15"}, Query{"response_groups", "contributors,media,product_attrs,product_desc,product_extended_attrs,series"},
		Query{"image_sizes", "500,1024"}, Query{"products_sort_by", "Relevance"})
	if author != "" do append(&q, Query{"title", title}, Query{"author", author})
	else do append(&q, Query{"keywords", title})
	d, bad := fetch(strings.concatenate({"https://api.audible.", store, "/1.0/catalog/products"}), ..q[:])
	if bad != "" do return nil, bad
	for v in arr(obj(d)["products"]) {
		p := obj(v)
		name := line(str(p["title"]))
		if name == "" do continue
		switch str(p["content_type"]) {
		case "", "Product", "Performance", "Speech", "Lecture":
		case: continue
		}
		pics := obj(p["product_images"])
		s_name, s_part: string
		if l := arr(p["series"]); len(l) > 0 do s_name, s_part = line(str(obj(l[0])["title"])), str(obj(l[0])["sequence"])
		date := str(p["release_date"])
		r := Result{source = "Audible", id = str(p["asin"]), store = store, length = num(p["runtime_length_min"]) * 60000,
			thumb = str(pics["500"]), cover = first_of(str(pics["1024"]), str(pics["500"])), subtitle = line(str(p["subtitle"]))}
		lang, _ := strings.replace_all(str(p["language"]), "_", " ")
		if lang != "" do lang = strings.concatenate({strings.to_upper(lang[:1]), lang[1:]})
		set(&r.tags, "title", name)
		set(&r.tags, "author", people(arr(p["authors"])))
		set(&r.tags, "narrator", people(arr(p["narrators"])))
		set(&r.tags, "series", s_name)
		set(&r.tags, "part", s_part)
		set(&r.tags, "year", date[:min(4, len(date))])
		set(&r.tags, "publisher", line(str(p["publisher_name"])))
		set(&r.tags, "language", lang)
		set(&r.tags, "description", text(first_of(str(p["publisher_summary"]), str(p["merchandising_summary"]))))
		append(&out, r)
	}
	return
}

@(private)
set :: proc(t: ^model.Tags, key, value: string) {if value != "" do t[key] = value}

// Chapters of one edition with their times.
audible_chapters :: proc(r: Result) -> (marks: []model.Mark, length, intro: int) {
	d, bad := fetch(strings.concatenate({"https://api.audible.", r.store, "/1.0/content/", r.id, "/metadata"}),
		{"response_groups", "chapter_info"}, {"chapter_titles_type", "Flat"})
	if bad != "" do return // some editions have none
	c := obj(obj(obj(d)["content_metadata"])["chapter_info"])
	l := arr(c["chapters"])
	marks = make([]model.Mark, len(l))
	for x, i in l do marks[i] = {num(obj(x)["start_offset_ms"]), line(str(obj(x)["title"]))}
	return marks, num(c["runtime_length_ms"]), num(c["brandIntroDurationMs"])
}
