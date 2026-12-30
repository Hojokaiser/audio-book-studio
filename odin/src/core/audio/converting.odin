package audio

// Converts the files that do not match the copied ones, several at once.

import "../model"
import "../run"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"

@(private = "file")
Odd :: struct {
	p:                ^model.Project,
	pl:               Plan,
	pr:               run.Progress,
	todo:             []int,
	made:             []string,
	errs:             []Err,
	next, busy, stop: int,
	ms:               []int, // converted so far, by file
	odd, all:         int,
	tmp:              string,
}

@(private = "file")
Part :: struct {
	o:    ^Odd,
	k:    int,
	last: f64,
}

@(private = "file")
running: int // over all books that are being written

// How many programs may convert at the same time.
@(private = "file")
limit :: proc() -> int {return clamp(os.get_processor_core_count() - 1, 1, 8)}

@(private = "file")
told :: proc(o: ^Odd, k, ms: int) -> Err {
	sync.atomic_store(&o.ms[k], ms)
	sum := 0
	for &x in o.ms do sum += sync.atomic_load(&x)
	n := len(o.todo)
	text := n == 1 ? fmt.tprintf("Converting %s", model.base_name(o.p.files[o.todo[0]].path)) : fmt.tprintf("Converting %d files", n)
	if sync.atomic_load(&o.stop) != 0 do return run.CANCELLED
	return run.report(o.pr, f64(sum) / f64(o.all) * 0.9, text)
}

@(private = "file")
one :: proc(o: ^Odd, k: int) -> Err {
	f := o.p.files[o.todo[k]]
	dir := inside(o.tmp, fmt.tprintf("odd%d", k)) // a place of its own, so no names clash
	if os.make_directory(dir) != nil do return "Could not write a temporary file."
	raw := o.pl.format == "m4b" ? ".aac" : o.pl.format == "mka" ? ".flac" : ext_of(o.pl.format)
	out := inside(dir, strings.concatenate({"sound", raw}))
	o.made[k] = out
	run.file(o.pr, f.id, 0)
	if strings.has_prefix(o.pl.encoder, "fdk") {
		quiet := run.Progress{data = &Part{o, k, 0}, tell = proc(d: rawptr, _: f64, _: string) -> bool {
			x := (^Part)(d)
			return told(x.o, x.k, sync.atomic_load(&x.o.ms[x.k])) == ""
		}, file = proc(d: rawptr, id: string, share: f64) {
			x := (^Part)(d)
			sync.atomic_store(&x.o.ms[x.k], int(share * f64(x.o.p.files[x.o.todo[x.k]].duration)))
			run.file(x.o.pr, id, share)
		}}
		return fdk_file(f, o.pl, out, dir, quiet, 0, "")
	}
	c := ff("-progress", "pipe:1", "-nostats", "-i", local(f.path))
	append(&c, ..PLAIN)
	append(&c, ..shape(o.pl))
	append(&c, ..encoder(o.pl))
	switch o.pl.format {
	case "mp3": append(&c, "-write_xing", "0", "-id3v2_version", "0", "-f", "mp3")
	case "m4b": append(&c, "-f", "adts")
	}
	append(&c, out)
	return pump(c[:], dir, {&Part{o, k, 0}, proc(d: rawptr, b: []u8) -> Err {
		x := (^Part)(d)
		s := string(b)
		if i := strings.last_index(s, "out_time_us="); i >= 0 {
			t := s[i + 12:]
			if j := strings.index_byte(t, '\n'); j > 0 {
				us, ok := strconv.parse_int(t[:j], 10)
				f := x.o.p.files[x.o.todo[x.k]]
				if ok {
					ms := clamp(us / 1000, 0, f.duration)
					run.file(x.o.pr, f.id, min(0.99, f64(ms) / f64(f.duration)))
					return told(x.o, x.k, ms)
				}
			}
		}
		return told(x.o, x.k, sync.atomic_load(&x.o.ms[x.k]))
	}})
}

// Returns the sound file made for each of them, and how many ms were converted.
@(private)
convert_odd :: proc(p: ^model.Project, pl: Plan, tmp: string, pr: run.Progress) -> (made: map[string]string, ms: int, err: Err) {
	todo := make([dynamic]int)
	for f, i in p.files do if pl.why[f.id] != "" {
		append(&todo, i)
		ms += f.duration
	}
	n := len(todo)
	if n == 0 do return
	o := Odd{p = p, pl = pl, pr = pr, todo = todo[:], tmp = tmp, odd = ms, all = ms + model.length_of(p)}
	o.made, o.errs, o.ms = make([]string, n), make([]Err, n), make([]int, n)
	ts := make([]^thread.Thread, min(n, limit()))
	for &t in ts do t = thread.create_and_start_with_data(&o, proc(d: rawptr) {
		defer run.leave()
		o := (^Odd)(d)
		for sync.atomic_load(&o.stop) == 0 {
			k := sync.atomic_add(&o.next, 1)
			if k >= len(o.todo) do return
			for { // wait for a free place, other books convert as well
				now := sync.atomic_load(&running)
				if now < limit() {
					if _, ok := sync.atomic_compare_exchange_strong(&running, now, now + 1); ok do break
					continue
				}
				if told(o, k, 0) != "" {
					o.errs[k] = run.CANCELLED
					sync.atomic_store(&o.stop, 1)
					return
				}
				time.sleep(30 * time.Millisecond)
			}
			o.errs[k] = one(o, k)
			sync.atomic_sub(&running, 1)
			if o.errs[k] != "" do sync.atomic_store(&o.stop, 1)
			free_all(context.temp_allocator)
		}
	}, run.here())
	for t in ts {
		thread.join(t)
		thread.destroy(t)
	}
	made = make(map[string]string)
	cancelled := false
	for e, k in o.errs { // a real reason comes before "stopped because another one failed"
		if e == run.CANCELLED do cancelled = true
		else if e != "" && err == "" do err = fmt.aprintf("%s: %s", model.base_name(p.files[todo[k]].path), e)
		made[p.files[todo[k]].id] = o.made[k]
	}
	if err == "" && cancelled do err = run.CANCELLED
	return
}
