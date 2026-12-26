package main

// "--call": one core function per start, question and answer as JSON. The Python tests use it to compare this
// version with the first one.

import "core/audio"
import "core/encoders"
import "core/lookup"
import "core/model"
import "core/run"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"

Call :: struct {
	do_:                                      string `json:"do"`,
	p:                                        model.Project,
	files:                                    []model.File,
	marks:                                    []model.Mark,
	names:                                    []string,
	places:                                   []int,
	web:                                      []lookup.Recorded,
	result:                                   lookup.Result,
	lists:                                    []lookup.List,
	id, part, to, name, book, path, extra:    string,
	n, m:                                     int,
	x, stop:                                  f64,
	flag:                                     bool,
}

Reply :: struct {
	p:     model.Project,
	r:     any,
	error: string,
}

bridge :: proc() {
	data, _ := os.read_entire_file(os.stdin, context.allocator)
	c := Call{p = model.empty(), stop = 9, m = -1}
	if e := json.unmarshal(data, &c); e != nil {
		fmt.eprintln("cannot read the question:", e)
		os.exit(2)
	}
	p, r := &c.p, Reply{}
	if c.web != nil do lookup.use_recorded(c.web)
	pr := run.Progress{data = &c, tell = proc(d: rawptr, f: f64, _: string) -> bool {return f <= (^Call)(d).stop}}
	yes: bool
	text: string
	n: int
	r.r = yes
	switch c.do_ {
	case "add_files": model.add_files(p, c.files, c.flag)
	case "groups":
		g := model.groups(c.files)
		names := make([]string, len(g))
		for x, i in g do names[i] = x.name
		r.r = names
	case "link":
		yes = model.link(p, c.id, c.part, c.to)
		r.r = yes
	case "join":
		yes = model.join(p, c.id, c.part, c.to, c.n)
		r.r = yes
	case "pull_out":
		text = model.pull_out(p, c.id, c.part)
		r.r = text
	case "next_piece":
		q, _ := model.next_piece(p, c.id)
		text = q.part
		r.r = text
	case "move_file": model.move_file(p, c.id, c.n, c.book)
	case "remove_file": model.remove_file(p, c.id)
	case "move_chapter":
		yes = model.move_chapter(p, c.id, c.n)
		r.r = yes
	case "remove_chapter": model.remove_chapter(p, c.id)
	case "split":
		text = model.split(p, c.id, c.n, c.name)
		r.r = text
	case "start_book":
		text = model.start_book(p, c.id, c.name)
		r.r = text
	case "move_book": model.move_book(p, c.id, c.n)
	case "join_book": model.join_book(p, c.id)
	case "remove_book": model.remove_book(p, c.id)
	case "add_to": model.add_to(p, c.files, c.book)
	case "clear_chapters": model.clear_chapters(p)
	case "clear_books": model.clear_books(p)
	case "set_apart": model.set_apart(p, c.flag)
	case "name_book": model.name_book(p, c.book, c.name)
	case "place_of":
		text = model.place_of(p, c.book)
		r.r = text
	case "units":
		x := model.units(p, context.allocator)
		r.r = x
	case "count":
		a, b := audio.tally(p)
		x := []int{a, b}
		r.r = x
	case "place":
		n = model.place(p, c.marks, c.book, c.m < 0 ? 20000 : c.m)
		r.r = n
	case "per_file":
		n = model.per_file(p, c.book)
		r.r = n
	case "rename_all": model.rename_all(p, c.names, c.book)
	case "markers":
		x := model.markers(p)
		r.r = x
	case "labelled":
		x := model.labelled(p)
		r.r = x
	case "notes":
		x := model.notes(p)
		r.r = x
	case "parse_clock":
		n, yes = model.parse_clock(c.name)
		r.r = n
		if !yes do r.error = "no time"
	case "probe":
		x: model.File
		x, r.error = audio.probe(c.path)
		r.r = x
	case "plan":
		x := audio.plan(p)
		r.r = x
	case "check":
		x := audio.check(p, c.path)
		r.r = x
	case "summary":
		h, d := audio.summary(p, audio.plan(p))
		x := []string{h, d}
		r.r = x
	case "export":
		if c.n > 0 do audio.set_piece_bytes(c.n)
		n, r.error = audio.export(p, c.path, pr)
		r.r = n
	case "cut":
		audio.set_piece_bytes(c.n)
		w := audio.Pieces{f = c.files[0], pl = audio.plan(p)}
		n = audio.next_cut(&w)
		r.r = n
	case "silences":
		x: [dynamic]int
		x, r.error = audio.silences(c.path, c.m, c.x, c.n, pr)
		r.r = x
	case "places":
		x: [dynamic]int
		x, r.error = audio.places(c.files, c.n, pr)
		r.r = x
	case "choose":
		text, r.error = encoders.choose(c.name, c.path)
		r.r = text
	case "forget": encoders.forget(c.name)
	case "encoder_path":
		text = encoders.path(c.name)
		r.r = text
	case "search":
		x, bad := lookup.search(c.name, c.extra, c.to, c.n, c.id != "" ? c.id : "auto")
		r.r = struct {
			list: []lookup.Result,
			bad:  []string,
		}{x[:], bad[:]}
		answer(r)
		return
	case "details":
		x := lookup.details(c.result)
		r.r = x
	case "best":
		n = lookup.best(c.lists, c.n)
		r.r = n
	case "contents":
		v, _ := json.parse_string(c.extra)
		x := lookup.contents(lookup.arr(v))
		r.r = x
	case "merge":
		x, _ := lookup.merge(c.marks, c.names)
		r.r = x
	case "take": // only what is named in extra: tags, more
		names := make([]string, len(c.names))
		copy(names, c.names)
		_ = lookup.apply(p, c.book, c.result, {lists = slice.clone_to_dynamic(c.lists)}, {tags = strings.contains(c.extra, "tags"), more = strings.contains(c.extra, "more"),
			chapters = len(names) > 0, names = names[:min(len(names), max(0, c.n))], spare = names[min(len(names), max(0, c.n)):]})
	case "arrange": // files as long as c.places, chapters found, and the whole length: the order, and how well it fits
		found := lookup.lengths(c.marks, c.n)
		order := lookup.arrange(c.places, c.marks, found, c.flag)
		x := struct {order: []int, share: int}{order[:], lookup.agree(c.places, found, order[:min(len(order), len(c.places))])}
		r.r = x
		answer(r)
		return
	case "alike":
		yes = lookup.alike(c.name, c.to, c.extra)
		r.r = yes
	case "apply":
		text = lookup.apply(p, c.book, c.result, {lists = slice.clone_to_dynamic(c.lists), length = c.m}, {tags = true, more = true, chapters = true, times = c.flag, extra = true})
		r.r = text
	case "guess":
		a, b := lookup.guess(c.files)
		x := []string{a, b}
		r.r = x
	case:
		fmt.eprintln("unknown:", c.do_)
		os.exit(2)
	}
	r.p = p^
	answer(r)
}

answer :: proc(r: Reply) {
	r := r
	if r.error == run.CANCELLED do r.error = "cancelled"
	d, e := json.marshal(r)
	if e != nil {
		fmt.eprintln("cannot write the answer:", e)
		os.exit(2)
	}
	fmt.println(string(d))
}

_ :: strings
