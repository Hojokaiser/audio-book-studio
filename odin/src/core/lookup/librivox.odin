package lookup

// LibriVox, free recordings of books without copyright.

import "../model"
import "core:slice"
import "core:strings"

librivox :: proc(title, author: string) -> (out: [dynamic]Result, err: Err) {
	t := title
	low := strings.to_lower(t, context.temp_allocator)
	for a in ([]string{"the ", "an ", "a "}) do if strings.has_prefix(low, a) {
		t = t[len(a):]
		break
	}
	d, bad := fetch("https://librivox.org/api/feed/audiobooks", {"title", strings.concatenate({"^", t})}, {"format", "json"},
		{"extended", "1"}, {"coverart", "1"}, {"limit", "8"})
	if bad == NOT_FOUND do return // its way of saying that nothing was found
	if bad != "" do return nil, bad
	last := author
	if i := strings.last_index_byte(author, ' '); i >= 0 do last = author[i + 1:]
	last = strings.to_lower(last)
	for v in arr(obj(d)["books"]) {
		b := obj(v)
		names := make([dynamic]string)
		for a in arr(b["authors"]) do append(&names, strings.trim_space(strings.concatenate({str(obj(a)["first_name"]), " ", str(obj(a)["last_name"])})))
		by := strings.join(names[:], ", ")
		if last != "" && !strings.contains(strings.to_lower(by, context.temp_allocator), last) do continue
		r := Result{source = "LibriVox", id = str(b["id"]), thumb = str(b["coverart_thumbnail"]), cover = str(b["coverart_jpg"])}
		readers := make([dynamic]string)
		marks := make([dynamic]model.Mark)
		for x in arr(b["sections"]) {
			s := obj(x)
			for y in arr(s["readers"]) {
				n := str(obj(y)["display_name"])
				if n != "" && !slice.contains(readers[:], n) do append(&readers, n)
			}
			append(&marks, model.Mark{r.length, line(str(s["title"]))})
			r.length += num(s["playtime"]) * 1000
		}
		r.chapters = marks[:]
		set(&r.tags, "title", line(str(b["title"])))
		set(&r.tags, "author", by)
		set(&r.tags, "narrator", len(readers) < 4 ? strings.join(readers[:], ", ") : "LibriVox volunteers")
		set(&r.tags, "publisher", "LibriVox")
		set(&r.tags, "language", str(b["language"]))
		set(&r.tags, "description", text(str(b["description"])))
		append(&out, r)
	}
	return
}
