package lookup

// Searches all sources, and gets the chapters of one edition.

import "../model"
import "../run"
import "core:fmt"
import "core:slice"
import "core:strings"
import "core:thread"

SOURCES := [?][2]string{{"auto", "Automatic"}, {"audible", "Audible"}, {"librivox", "LibriVox"}, {"musicbrainz", "MusicBrainz"}, {"openlibrary", "Open Library"}}

// Editions of a book, those as long as the user's files first, and what went wrong. "auto" asks the audiobook
// shops first, and goes on to the next source only if none of their editions fits.
search :: proc(title, author: string, store := "com", length := 0, source := "auto") -> (out: [dynamic]Result, bad: [dynamic]string) {
	one: [dynamic]Result
	err: Err
	switch source {
	case "audible": one, err = audible(strings.trim_space(title), strings.trim_space(author), store)
	case "librivox": one, err = librivox(strings.trim_space(title), strings.trim_space(author))
	case "musicbrainz": one, err = musicbrainz(title, author)
	case "openlibrary": one, err = openlibrary(strings.trim_space(title), strings.trim_space(author))
	case: return search_all(title, author, store, length)
	}
	if err != "" {
		name := source
		for s in SOURCES do if s[0] == source do name = s[1]
		append(&bad, fmt.aprintf("%s: %s", name, err))
	}
	for want in ([]bool{true, false}) do for r in one do if same(r.length, length) == want do append(&out, r)
	return
}

@(private = "file")
search_all :: proc(title, author, store: string, length: int) -> (out: [dynamic]Result, bad: [dynamic]string) {
	Job :: struct {
		title, author, store: string,
		out:                  [dynamic]Result,
		err:                  Err,
	}
	a := Job{title = strings.trim_space(title), author = strings.trim_space(author), store = store}
	b := a
	t := thread.create_and_start_with_data(&b, proc(p: rawptr) {
		defer run.leave()
		j := (^Job)(p)
		j.out, j.err = librivox(j.title, j.author)
	}, run.here())
	a.out, a.err = audible(a.title, a.author, a.store)
	thread.join(t)
	thread.destroy(t)
	if a.err != "" do append(&bad, fmt.aprintf("Audible: %s", a.err))
	if b.err != "" do append(&bad, fmt.aprintf("LibriVox: %s", b.err))
	for want in ([]bool{true, false}) do for l in ([][]Result{a.out[:], b.out[:]}) do for r in l {
		if same(r.length, length) == want do append(&out, r)
	}
	if a.err != "" && b.err != "" do return // most likely there is no connection
	if i := suggest(out[:], a.title, length); i >= 0 && (length == 0 || same(out[i].length, length)) do return
	more, err := musicbrainz(title, author)
	if err != "" do append(&bad, fmt.aprintf("MusicBrainz: %s", err))
	append(&out, ..more[:])
	return
}

// Is this the same recording? Audible counts whole minutes, and shops add a few seconds of their own.
same :: proc(a, b: int) -> bool {
	return a > 0 && b > 0 && abs(a - b) <= max(90_000, b / 250)
}

Details :: struct {
	length, intro: int,
	lists:         [dynamic]List,
}

details :: proc(r: Result) -> (d: Details) {
	Job :: struct {
		title, author, work: string,
		out:                 [dynamic]Printed,
	}
	j := Job{title = r.tags["title"], author = r.tags["author"], work = r.source == "Open Library" ? r.id : ""}
	if i := strings.index_any(j.title, "(:"); i >= 0 && strings.trim_space(j.title[:i]) != "" do j.title = strings.trim_space(j.title[:i])
	if i := strings.index_byte(j.author, ','); i >= 0 do j.author = j.author[:i]
	t := thread.create_and_start_with_data(&j, proc(p: rawptr) {
		defer run.leave()
		j := (^Job)(p)
		j.out, _ = printed(j.title, j.author, j.work) // the edition's own chapters are enough without them
	}, run.here())
	marks := r.chapters
	d.length = r.length
	timed := true
	if r.source == "MusicBrainz" do marks, d.length, timed = musicbrainz_chapters(r)
	else if marks == nil && r.source == "Audible" {
		n: int
		marks, n, d.intro = audible_chapters(r)
		if n > 0 do d.length = n
	}
	thread.join(t)
	thread.destroy(t)
	if len(marks) > 0 do append(&d.lists, List{fmt.aprintf("%s, this edition", r.source), marks, timed})
	lang := ""
	switch r.tags["language"] {
	case "English": lang = "eng"
	case "German": lang = "ger"
	case "French": lang = "fre"
	case "Italian": lang = "ita"
	case "Spanish": lang = "spa"
	case "Portuguese": lang = "por"
	}
	k := 0
	for other in ([]bool{false, true}) do for x in j.out {
		if (lang != "" && x.language != "" && x.language != lang) != other || k == 5 do continue
		k += 1
		m, ok := merge(marks, x.names)
		if !ok {
			m = make([]model.Mark, len(x.names))
			for n, i in x.names do m[i] = {0, n}
		}
		where_ := x.language != "" ? fmt.aprintf("Printed book (%s), %d names", x.language, len(x.names)) : fmt.aprintf("Printed book, %d names", len(x.names))
		append(&d.lists, List{where_, m, ok && timed})
	}
	return
}

// Title and author from the tags of the files, or from the name of their folder.
guess :: proc(files: []model.File) -> (title, author: string) {
	f := files[0]
	title, author = f.tags["album"], f.tags["author"]
	if title == "" && len(files) == 1 do title = f.tags["title"]
	if title == "" do title = len(files) == 1 ? model.file_name(f.path) : model.folder(f.path)
	if f.tags["album"] == "" && author == "" && strings.count(title, " - ") == 1 {
		i := strings.index(title, " - ")
		author, title = title[:i], title[i + 3:]
	}
	// "(Unabridged)" and "audiobook" would only spoil the search
	for {
		low := strings.to_lower(title, context.temp_allocator)
		if len(low) != len(title) do break
		i, j := strings.index(low, "abridged"), 0
		if i >= 0 {
			a, b := strings.last_index_any(low[:i], "[("), strings.index_any(low[i:], "])")
			if a >= 0 && b >= 0 && (low[a + 1:i] == "" || low[a + 1:i] == "un") do i, j = a, i + b + 1
			else if i >= 2 && low[i - 2:i] == "un" do i, j = i - 2, i + 8
			else do i = -1
		}
		if i < 0 {
			i = strings.index(low, "audiobook")
			j = i + 9
		}
		if i < 0 do break
		title = strings.concatenate({title[:i], title[j:]})
	}
	return strings.trim(model.squeeze(title), " -_"), strings.clone(strings.trim_space(author))
}

_ :: slice
