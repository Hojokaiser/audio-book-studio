package audio

// Finding pauses, and with them the likely starts of chapters.

import "../model"
import "../run"
import "base:intrinsics"
import "core:bufio"
import "core:fmt"
import "core:io"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:sync"
import "core:thread"

Pause :: struct {
	start, end: int,
}

@(private)
after :: proc(line, key: string) -> (v: f64, ok: bool) {
	i := strings.index(line, key)
	if i < 0 do return
	w := strings.trim_left_space(line[i + len(key):])
	n := 0
	for n < len(w) && (w[n] >= '0' && w[n] <= '9' || w[n] == '.' || w[n] == '-') do n += 1
	return strconv.parse_f64(w[:n])
}

// Every pause of at least `pause` seconds.
quiet :: proc(path: string, duration: int, pause: f64, tmp: string, p: run.Progress) -> (out: [dynamic]Pause, err: Err) {
	pr, r, bad := run.reading({FF, "-hide_banner", "-nostdin", "-nostats", "-i", local(path), "-map", "0:a:0", "-af",
		fmt.aprintf("silencedetect=n=-38dB:d=%v", pause), "-f", "null", "-progress", "pipe:2", "-"}, true)
	if bad != nil do return nil, "FFmpeg could not be started."
	defer os.close(r)
	b: bufio.Reader
	bufio.reader_init(&b, os.to_stream(r), 1 << 14)
	defer bufio.reader_destroy(&b)
	start := -1
	for {
		line, re := bufio.reader_read_string(&b, '\n', context.temp_allocator)
		if v, ok := after(line, "silence_start:"); ok do start = max(0, round(v * 1000))
		if v, ok := after(line, "silence_end:"); ok && start >= 0 {
			append(&out, Pause{start, round(v * 1000)})
			start = -1
		}
		if v, ok := after(line, "out_time_us="); ok {
			if c := run.report(p, v / 1000 / f64(duration), "Listening for pauses"); c != "" {
				_ = os.process_kill(pr)
				_, _ = os.process_wait(pr)
				return out, c
			}
		}
		if re != nil do break
	}
	state, _ := os.process_wait(pr)
	if state.exit_code != 0 do return out, "FFmpeg could not read this file."
	if start >= 0 do append(&out, Pause{start, duration})
	return
}

// Starts of speech after a pause, at least `apart` ms from each other.
silences :: proc(path: string, duration: int, pause: f64, apart: int, p: run.Progress) -> (out: [dynamic]int, err: Err) {
	ps, bad := quiet(path, duration, pause, "", p)
	if bad != "" do return nil, bad
	last := 0
	for x in ps {
		ms := max(0, x.end - 400)
		if ms - last >= apart && duration - ms >= 5000 {
			append(&out, ms)
			last = ms
		}
	}
	return
}

// Where `count` chapters most likely start, counted from the beginning of the first file. With enough files,
// chapters start with a file. Otherwise the longest pauses decide.
places :: proc(files: []model.File, count: int, p: run.Progress) -> (out: [dynamic]int, err: Err) {
	Shared :: struct {
		files:  []model.File,
		pauses: [][dynamic]Pause,
		errors: []Err,
		done:   []f64, // share of each file
		next:   int,
		total:  int,
		p:      run.Progress,
		lock:   sync.Mutex,
		stop:   bool,
	}
	Job :: struct {
		s: ^Shared,
		i: int,
	}
	s := Shared{files = files, p = p}
	s.pauses, s.errors, s.done = make([][dynamic]Pause, len(files)), make([]Err, len(files)), make([]f64, len(files))
	for f in files do s.total += f.duration
	threads: [4]^thread.Thread
	for &t in threads do t = thread.create_and_start_with_data(&s, proc(data: rawptr) {
		s := (^Shared)(data)
		for {
			i := intrinsics.atomic_add(&s.next, 1)
			if i >= len(s.files) do return
			j := Job{s, i}
			f := s.files[i]
			s.pauses[i], s.errors[i] = quiet(f.path, f.duration, 0.7, "", {data = &j, tell = proc(data: rawptr, x: f64, text: string) -> bool {
				j := (^Job)(data)
				sync.guard(&j.s.lock)
				j.s.done[j.i] = min(1, x) * f64(j.s.files[j.i].duration)
				sum: f64
				for d in j.s.done do sum += d
				if !j.s.stop && run.report(j.s.p, sum / f64(j.s.total), text) != "" do j.s.stop = true
				return !j.s.stop
			}})
			free_all(context.temp_allocator)
		}
	}, run.here())
	for t in threads {
		thread.join(t)
		thread.destroy(t)
	}
	if s.stop do return nil, run.CANCELLED
	for e in s.errors do if e != "" do return nil, e
	Spot :: struct {
		long, at: int,
	}
	found := make([dynamic]Spot)
	pos, tail := 0, 0
	for f, i in files {
		head := 0
		for x in s.pauses[i] do if x.start < 100 {
			head = x.end
			break
		}
		if pos > 0 do append(&found, Spot{tail + head + (count <= len(files) ? 0 : 1000), pos})
		tail = 0
		for x in s.pauses[i] do if x.start >= 100 {
			if count > len(files) && x.end < f.duration - 5000 do append(&found, Spot{x.end - x.start, pos + x.end - 400})
			if x.end > f.duration - 200 && tail == 0 do tail = x.end - x.start
		}
		pos += f.duration
	}
	slice.sort_by(found[:], proc(a, b: Spot) -> bool {return a.long != b.long ? a.long > b.long : a.at < b.at})
	append(&out, 0)
	apart := s.total / max(count, 1) / 3
	next: for x in found {
		if len(out) == count do break
		for y in out do if abs(x.at - y) < apart do continue next
		if s.total - x.at >= min(apart, 30000) do append(&out, x.at)
	}
	slice.sort(out[:])
	return
}

_ :: io
