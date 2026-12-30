package main

// Editions of a book in a list, with their pictures. Used by the search page.

import "core/lookup"
import "core/model"
import "core/run"
import "core:encoding/json"
import "core:fmt"
import "core:mem/virtual"
import "core:slice"
import "core:strings"
import "core:sync"
import "core:thread"
import "kit"

// Thumbnails, loaded while the list is already there. Belongs to the threads that load them.
Pictures :: struct {
	urls:  []string,
	data:  [][]u8,
	ready: []bool,
	made:  []kit.Picture,
	next:  int,
	stop:  bool,
	users: int, // threads still loading
}

hours :: proc(ms: int) -> string {
	s := model.clock(ms)
	return fmt.tprintf("%s h", s[:len(s) - 3])
}

// Results leave the memory of the job as text and come back as new values.
keep :: proc(from: $T, to: ^T) {
	d, err := json.marshal(from, allocator = context.temp_allocator)
	if err == nil do _ = json.unmarshal(d, to)
}

// It goes when the last thread has let go of it.
stop_pictures :: proc(at: ^^Pictures) {
	p := at^
	if p == nil do return
	at^ = nil
	sync.atomic_store(&p.stop, true)
	later(p, proc(d: rawptr) -> bool {
		p := (^Pictures)(d)
		if sync.atomic_load(&p.users) > 0 do return false
		for x in p.made do kit.drop_picture(x)
		for x in p.data do delete(x)
		for x in p.urls do delete(x)
		delete(p.urls)
		delete(p.data)
		delete(p.ready)
		delete(p.made)
		free(p)
		return true
	})
}

load_pictures :: proc(results: []lookup.Result) -> ^Pictures {
	context.allocator = heap()
	n := len(results)
	p := new(Pictures)
	p.urls, p.data, p.ready, p.made = make([]string, n), make([][]u8, n), make([]bool, n), make([]kit.Picture, n)
	for r, i in results do p.urls[i] = strings.clone(r.thumb)
	p.users = min(4, n)
	for _ in 0 ..< p.users do thread.create_and_start_with_data(p, proc(d: rawptr) {
		defer run.leave()
		p := (^Pictures)(d)
		defer {
			sync.atomic_sub(&p.users, 1)
			kit.wake()
		}
		a: virtual.Arena
		defer virtual.arena_destroy(&a)
		for !sync.atomic_load(&p.stop) {
			i := sync.atomic_add(&p.next, 1)
			if i >= len(p.urls) do return
			{
				context.allocator = virtual.arena_allocator(&a)
				p.data[i] = slice.clone(lookup.picture(p.urls[i]), heap())
			}
			sync.atomic_store(&p.ready[i], true)
			free_all(virtual.arena_allocator(&a))
			free_all(context.temp_allocator)
			kit.wake()
		}
	}, run.here(), self_cleanup = true)
	return p
}

thumb :: proc(p: ^Pictures, i: int) -> kit.Picture {
	if p == nil || i >= len(p.made) do return {}
	if sync.atomic_load(&p.ready[i]) && p.data[i] != nil {
		p.made[i] = kit.make_picture(p.data[i])
		delete(p.data[i], heap())
		p.data[i] = nil
	}
	return p.made[i]
}

// One edition in a list. Returns whether it was chosen.
edition_row :: proc(q: kit.Rect, x: lookup.Result, pic: kit.Picture, total: int) -> bool {
	c := kit.ui.clip
	if q.y > c.y + c.h || q.y + q.h < c.y do return false
	H := q.h
	hot := kit.hovered(q)
	k := kit.id(x.id, #location())
	focus := kit.focusable(k, q)
	kit.box(q, hot ? kit.CARD_HOT : kit.CARD, 9)
	if focus do kit.frame(q, kit.FOCUS, 9, 2)
	if hot do kit.ui.cursor = .POINTER
	kit.picture(pic, {q.x + 8, q.y + 8, H - 16, H - 16})
	t, tx, tw := x.tags, q.x + H + 6, q.w - H - 50
	kit.text(x.subtitle != "" ? fmt.tprintf("%s: %s", t["title"], x.subtitle) : t["title"], tx, q.y + 17, kit.FG, 13.5, true, tw)
	kit.text(t["author"], tx, q.y + 35, kit.DIM, 12, w = tw)
	if t["narrator"] != "" do kit.text(fmt.tprintf("Read by %s", t["narrator"]), tx, q.y + 51, kit.DIM, 12, w = tw)
	fits := lookup.same(x.length, total)
	kit.text(x.length <= 0 ? fmt.tprintf("%s, length not known yet", x.source) : fmt.tprintf("%s, %s%s", x.source, hours(x.length), fits ? ", as long as your files" : ""),
		tx, q.y + 68, fits ? kit.GOOD : kit.DIM, 12, w = tw)
	kit.draw_icon(fits ? .Check : .Right, {q.x + q.w - 30, q.y + H / 2 - 8, 16, 16}, fits ? kit.GOOD : kit.DIM)
	return kit.clicked(q)
}
