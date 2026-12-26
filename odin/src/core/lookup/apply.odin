package lookup

// Takes over what was found into one book of the project, and judges whether it is the same book at all.

import "../model"
import "core:fmt"
import "core:slice"
import "core:strings"
import "core:unicode"

// What to take over from an edition.
Use :: struct {
	tags, chapters: bool, // tags: title, author, reader and series
	more:           bool, // year, publisher, language, description and number in the shop
	names, spare:   []string, // if there are any: the name for each chapter ("" keeps its own), and chapters nothing leads to yet
	times:          bool, // chapter starts from the edition, else its names for the chapters there are
	extra:          bool, // names left over become chapters nothing leads to yet
	list:           int, // which of the lists of names
	cover:          string, // "" keeps the one there is
}

// Without the credits if that makes the numbers agree.
fitting :: proc(marks: []model.Mark, now: int) -> []model.Mark {
	bare := make([dynamic]model.Mark, context.temp_allocator)
	for m in marks do if !is_credits(m.name) do append(&bare, m)
	return len(marks) != now && len(bare) == now ? bare[:] : marks
}

// Is one of several books meant that share a file? Then only its name is seen, not its tags.
shares :: proc(p: ^model.Project, book: string) -> bool {return book != "" && len(p.books) > 1 && !p.out.apart}

apply :: proc(p: ^model.Project, book: string, r: Result, d: Details, u: Use) -> (note: string) {
	total, now := model.length_of(p, book), len(model.chapters_of(p, book))
	if u.chapters && u.list < len(d.lists) {
		x := d.lists[u.list]
		if u.names != nil {
			for id, k in model.chapters_of(p, book) do if k < len(u.names) && u.names[k] != "" do model.rename_chapter(p, id, u.names[k])
			if len(u.spare) > 0 do model.spare_chapters(p, u.spare, book)
		} else if u.times && x.timed {
			// shops put a jingle in front; leave its time out if the files are nearer to the length without it
			cut := abs(d.length - d.intro - total) < abs(d.length - total) ? d.intro : 0
			ms := slice.clone(x.marks, context.temp_allocator)
			for &m in ms do m.start = max(0, m.start - cut)
			model.place(p, ms, book)
			note = same(d.length, total) ? "The times come from this edition, so play a few starts to check them." :
				fmt.aprintf("This edition is %s long, but your files are %s. The chapters will probably start in the wrong places.", model.clock(d.length), model.clock(total))
		} else {
			f := fitting(x.marks, now)
			names := make([]string, len(f), context.temp_allocator)
			for m, i in f do names[i] = m.name
			model.rename_all(p, names, book)
			if u.extra && len(names) > now do model.spare_chapters(p, names[now:], book)
			if len(f) != now do note = fmt.aprintf("There are %d names for your %d chapters, so they may not fit.", len(f), now)
		}
	}
	i := model.book_at(p, book)
	if u.tags || u.more {
		if i >= 0 {
			b := &p.books[i]
			if u.tags do b.name = strings.clone(r.tags["title"])
			into(&b.tags, &b.more, r, u)
		}
		if !shares(p, book) && !(i >= 0 && p.out.apart) do into(&p.tags, &p.more, r, u)
	}
	if u.cover != "" {
		if i >= 0 do p.books[i].cover = strings.clone(u.cover)
		if !(i >= 0 && p.out.apart) do p.cover = strings.clone(u.cover)
	}
	return
}

@(private = "file")
into :: proc(tags: ^model.Tags, more: ^[dynamic]model.Pair, r: Result, u: Use) {
	for k, v in r.tags do if v != "" {
		main := false
		switch k {
		case "title", "author", "narrator", "series", "part": main = true
		}
		if main ? u.tags : u.more do tags[strings.clone(k)] = strings.clone(v)
	}
	if r.source != "Audible" || !u.more do return
	#reverse for m, i in more do if strings.equal_fold(m.name, "ASIN") do ordered_remove(more, i)
	append(more, model.Pair{"ASIN", strings.clone(r.id)})
}

// The words that say something, in small letters.
@(private = "file")
words :: proc(s: string) -> []string {
	low := strings.to_lower(s, context.temp_allocator)
	out := make([dynamic]string, context.temp_allocator)
	for w in strings.fields_proc(low, proc(c: rune) -> bool {return !unicode.is_letter(c) && !unicode.is_digit(c)}, context.temp_allocator) {
		switch w {
		case "the", "a", "an", "of", "and", "s", "der", "die", "das", "und", "le", "la", "les", "el", "unabridged", "abridged":
		case: append(&out, w)
		}
	}
	return out[:]
}

// Do these titles mean the same book? Shops add subtitles and series, users leave them out.
alike :: proc(asked, title: string, subtitle := "") -> bool {
	q, t, all := words(asked), words(title), words(strings.concatenate({title, " ", subtitle}, context.temp_allocator))
	if len(q) == 0 || len(t) == 0 do return strings.equal_fold(strings.trim_space(asked), strings.trim_space(title))
	// all of a in b, one after the other: “The Lost Lighthouse” is not “The Lighthouse Keeper and the Lost Letter”
	hold :: proc(a, b: []string) -> bool {
		for i in 0 ..= len(b) - len(a) do if slice.equal(a, b[i:i + len(a)]) do return true
		return false
	}
	if len(q) == 1 do return slice.equal(q, t) // one word is in too many titles
	// a title that is just one of several words asked for is another book
	return hold(q, all) && len(t) <= len(q) * 2 + 3 || hold(t, q) && len(t) * 2 > len(q)
}

// The edition to suggest: the same title, and as long as the files if there is one. -1: none is this book.
suggest :: proc(rs: []Result, title: string, length: int) -> int {
	first := -1
	for r, i in rs do if alike(title, r.tags["title"], r.subtitle) {
		if same(r.length, length) do return i
		if first < 0 do first = i
	}
	return first
}
