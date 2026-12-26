package lookup

// MusicBrainz, an open database of recordings with more than twenty thousand audiobooks. Its tracks are often
// shorter than chapters, so tracks in a row with the same name count as one.

import "../model"
import "core:encoding/json"
import "core:fmt"
import "core:strings"
import "core:sync"
import "core:time"
import "core:unicode"

@(private = "file")
BUSY :: "answered with error 503"
@(private = "file")
turn: sync.Mutex
@(private = "file")
last: time.Tick

// It allows one question a second.
@(private = "file")
ask :: proc(url: string, query: ..Query) -> (d: json.Object, err: Err) {
	sync.mutex_lock(&turn)
	defer sync.mutex_unlock(&turn)
	for try in 0 ..< 8 { // it often says that it is busy, and answers a moment later
		if last != {} do if wait := time.Duration(1100 + 200 * try) * time.Millisecond - time.tick_since(last); wait > 0 do time.sleep(wait)
		v, bad := fetch(url, ..query)
		last = time.tick_now()
		d, err = obj(v), bad
		if err != BUSY do return
	}
	return nil, "is busy at the moment. Try again in a few seconds."
}

@(private = "file")
bare :: proc(s: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for c in s do strings.write_rune(&b, unicode.is_letter(c) || unicode.is_digit(c) || c == '\'' ? c : ' ')
	return model.squeeze(strings.to_string(b))
}

musicbrainz :: proc(title, author: string) -> (out: [dynamic]Result, err: Err) {
	t := bare(title)
	if t == "" do return
	q := fmt.aprintf("release:\"%s\" AND secondarytype:audiobook", t)
	if a := bare(author); a != "" {
		if i := strings.last_index_byte(a, ' '); i >= 0 do a = a[i + 1:]
		q = fmt.aprintf("%s AND artist:\"%s\"", q, a)
	}
	d, bad := ask("https://musicbrainz.org/ws/2/release", {"query", q}, {"fmt", "json"}, {"limit", "10"})
	if bad != "" do return nil, bad
	for v in arr(d["releases"]) {
		x := obj(v)
		id := str(x["id"])
		if id == "" || strings.trim(id, "0123456789abcdef-") != "" do continue
		r := Result{source = "MusicBrainz", id = id, subtitle = line(str(x["disambiguation"])),
			thumb = fmt.aprintf("https://coverartarchive.org/release/%s/front-250", id), cover = fmt.aprintf("https://coverartarchive.org/release/%s/front-500", id)}
		by, reader := credits(arr(x["artist-credit"]))
		date, lang := str(x["date"]), ""
		switch str(obj(x["text-representation"])["language"]) {
		case "eng": lang = "English"
		case "deu": lang = "German"
		case "fra": lang = "French"
		case "ita": lang = "Italian"
		case "spa": lang = "Spanish"
		case "por": lang = "Portuguese"
		case "nld": lang = "Dutch"
		}
		set(&r.tags, "title", line(str(x["title"])))
		set(&r.tags, "author", by)
		set(&r.tags, "narrator", reader)
		set(&r.tags, "year", date[:min(4, len(date))])
		if l := arr(x["label-info"]); len(l) > 0 do set(&r.tags, "publisher", line(str(obj(obj(l[0])["label"])["name"])))
		set(&r.tags, "language", lang)
		append(&out, r)
	}
	return
}

// "Ann Writer read by Rita Reader": the words between the names tell who does what.
@(private = "file")
credits :: proc(list: json.Array) -> (author, reader: string) {
	by, read := make([dynamic]string), make([dynamic]string)
	reads := false
	for v in list {
		x := obj(v)
		if n := line(str(x["name"])); n != "" do append(reads ? &read : &by, n)
		join := strings.to_lower(str(x["joinphrase"]), context.temp_allocator)
		for w in ([]string{"read by", "narrated", "performed by", "gelesen", "liest", "lu par", "letto da", "leído por", "voorgelezen"}) do if strings.contains(join, w) do reads = true
	}
	return strings.join(by[:], ", "), strings.join(read[:], ", ")
}

// The name without "(Part 2)" and the like, for tracks that share a chapter.
@(private)
no_part :: proc(name: string) -> string {
	s := strings.trim_right(name, " )]")
	n := len(s)
	for n > 0 && s[n - 1] >= '0' && s[n - 1] <= '9' do n -= 1
	if n == len(s) || n == 0 do return name
	head := strings.trim_right(s[:n], " .")
	low := strings.to_lower(head, context.temp_allocator)
	if len(low) != len(head) do return name
	for w in ([]string{"part", "pt", "teil", "partie", "parte"}) do if strings.has_suffix(low, w) {
		i := len(head) - len(w)
		if i == 0 || !strings.contains_rune(" ([,-", rune(head[i - 1])) do return name
		if left := strings.trim_right(head[:i], " ([,-–:"); left != "" do return left
	}
	return name
}

// Its tracks as chapters. No times if one of the lengths is missing.
@(private)
musicbrainz_chapters :: proc(r: Result) -> (marks: []model.Mark, length: int, timed: bool) {
	d, bad := ask(strings.concatenate({"https://musicbrainz.org/ws/2/release/", r.id}), {"inc", "recordings"}, {"fmt", "json"})
	if bad != "" do return
	out := make([dynamic]model.Mark)
	before := ""
	timed = true
	for m in arr(d["media"]) do for v in arr(obj(m)["tracks"]) {
		x := obj(v)
		name := line(str(x["title"]))
		n := num(x["length"])
		if n == 0 do n = num(obj(x["recording"])["length"])
		if n <= 0 do timed = false
		if whole := no_part(name); whole == "" || whole != before {
			append(&out, model.Mark{length, whole})
			before = whole
		}
		length += n
	}
	if !timed {
		length = 0
		for &m in out do m.start = 0
	}
	return out[:], length, timed && len(out) > 0
}
