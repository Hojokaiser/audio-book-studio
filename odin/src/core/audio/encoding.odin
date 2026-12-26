package audio

// Encoding with FFmpeg, fdkaac and exhale, and running FFmpeg on whole files.

import "../encoders"
import "../model"
import "../run"
import "core:fmt"
import "core:os"
import "core:strconv"
import "core:strings"

@(private)
piece_bytes := 3_900_000_000 // exhale reads at most 4 GB of sound at once
set_piece_bytes :: proc(n: int) {piece_bytes = n}

Buf :: 1 << 18

// FFmpeg options for the target sound.
@(private)
encoder :: proc(pl: Plan) -> []string {
	c := make([dynamic]string)
	switch pl.format {
	case "m4b": append(&c, "-c:a", "aac")
	case "mp3": append(&c, "-c:a", "libmp3lame")
	case "opus": append(&c, "-c:a", "libopus")
	case: append(&c, "-c:a", "flac", "-sample_fmt", pl.bits <= 16 ? "s16" : "s32")
	}
	if pl.format != "mka" do append(&c, "-b:a", fmt.aprintf("%dk", pl.kbps))
	return c[:]
}

@(private)
shape :: proc(pl: Plan) -> []string {
	c := make([]string, 4)
	c[0], c[1], c[2], c[3] = "-ar", fmt.aprint(pl.rate), "-ac", fmt.aprint(pl.channels)
	return c
}

PLAIN :: []string{"-map", "0:a:0", "-map_metadata", "-1", "-map_chapters", "-1"}

// Turns a file into raw 16-bit sound.
@(private)
decode :: proc(f: model.File, pl: Plan) -> []string {
	c := ff("-i", local(f.path), "-map", "0:a:0")
	append(&c, ..shape(pl))
	append(&c, "-f", "s16le", "pipe:1")
	return c[:]
}

// Length in ms from the packets themselves, not from what the header claims.
@(private)
exact :: proc(path: string) -> int {
	out, _, _, _ := run.capture({FFPROBE, "-v", "error", "-select_streams", "a:0", "-show_entries", "packet=pts_time,duration_time", "-of", "csv=p=0", local(path)})
	defer delete(out)
	sum, first, last: f64
	n := 0
	rest := out
	for l in strings.split_lines_iterator(&rest) {
		s := strings.trim(l, ", \r")
		i := strings.index_byte(s, ',')
		at, ok := strconv.parse_f64(i < 0 ? "" : s[:i])
		v, _ := strconv.parse_f64(s[i + 1:])
		sum += v
		if ok {
			if n == 0 do first = at
			last = at + v
			n += 1
		}
	}
	switch model.extension(path) {
	case "mka", "mkv", "webm": if n > 0 do return round((last - first) * 1000) // every packet is rounded there, so a sum drifts
	}
	return round(sum * 1000)
}

Piece :: struct {
	path: string,
	ms:   int,
}

// Join files that need their container.
@(private)
concat :: proc(list: []Piece, out, tmp: string, p: run.Progress) -> Err {
	b := strings.builder_make()
	strings.write_string(&b, "ffconcat version 1.0\n")
	for x in list {
		if strings.contains(x.path, "\n") do return "Rename this file first, its name has a line break."
		q, _ := strings.replace_all(x.path, "'", "'\\''")
		fmt.sbprintf(&b, "file 'file:%s'\nduration %.3f\n", q, f64(x.ms) / 1000)
	}
	lst := inside(tmp, "list.txt")
	if os.write_entire_file(lst, strings.to_string(b)) != nil do return "Could not write a temporary file."
	c := ff("-f", "concat", "-safe", "0", "-i", lst)
	append(&c, ..PLAIN)
	append(&c, "-c", "copy", out)
	return run.watch(c[:], tmp, p, 0.92, "Joining")
}

@(private)
inside :: proc(dir, name: string) -> string {
	s, _ := os.join_path({dir, name}, context.allocator)
	return s
}

// Where the output of a program goes, piece by piece. Returns an error to stop.
Sink :: struct {
	data: rawptr,
	take: proc(data: rawptr, b: []u8) -> Err,
}

// Run a command and pass its output on.
@(private)
pump :: proc(cmd: []string, tmp: string, to: Sink) -> Err {
	c, bad := run.start(cmd, tmp, output = true)
	if bad != "" do return bad
	buf := make([]u8, Buf)
	defer delete(buf)
	for {
		n, e := os.read(c.output, buf)
		if n > 0 do if err := to.take(to.data, buf[:n]); err != "" {
			run.finish(&c, true)
			return err
		}
		if e != nil || n <= 0 do break
		free_all(context.temp_allocator)
	}
	return run.finish(&c)
}

// ---------------------------------------------------------------- exhale
// Takes raw sound of one file and has exhale encode it in pieces small enough to read. A piece ends at a chapter
// where possible, so a seam falls between two sentences.
Pieces :: struct {
	f:              model.File,
	pl:             Plan,
	tmp, name:      string,
	made:           ^[dynamic]Piece,
	wav:            ^os.File,
	total, cut:     int,
	in_piece:       int,
	p:              run.Progress,
	done, all:      int, // ms, for the progress
	label:          string,
}

// Bytes from the start of the file at which the piece starting now has to end.
next_cut :: proc(w: ^Pieces) -> int {
	size := 2 * w.pl.channels
	most := w.total + piece_bytes / size * size
	best := -1
	for a in w.f.parts {
		m := a.start * w.pl.rate / 1000 * size
		if w.total + piece_bytes / 4 < m && m <= most do best = max(best, m)
	}
	return best < 0 ? most : best
}

@(private)
wav_head :: proc(pl: Plan, bytes: int) -> [44]u8 {
	h: [44]u8
	le :: proc(b: []u8, n: int) {for &x, i in b do x = u8(n >> uint(8 * i))}
	copy(h[0:], "RIFF")
	le(h[4:8], bytes + 36)
	copy(h[8:], "WAVEfmt ")
	le(h[16:20], 16)
	le(h[20:22], 1)
	le(h[22:24], pl.channels)
	le(h[24:28], pl.rate)
	le(h[28:32], pl.rate * pl.channels * 2)
	le(h[32:34], pl.channels * 2)
	le(h[34:36], 16)
	copy(h[36:], "data")
	le(h[40:44], bytes)
	return h
}

@(private)
take_pieces :: proc(data: rawptr, chunk: []u8) -> Err {
	w := (^Pieces)(data)
	b := chunk
	for len(b) > 0 {
		if w.wav == nil {
			w.name, w.in_piece = inside(w.tmp, "piece.wav"), 0
			e: os.Error
			w.wav, e = os.open(w.name, {.Write, .Create, .Trunc})
			h := wav_head(w.pl, 0)
			if e == nil do _, e = os.write(w.wav, h[:])
			if e != nil do return "Could not write a temporary file."
		}
		n := min(len(b), w.cut - w.total)
		if _, e := os.write(w.wav, b[:n]); e != nil do return "Could not write a temporary file. Is the disk full?"
		w.total += n
		w.in_piece += n
		b = b[n:]
		if w.total == w.cut {
			if err := flush_piece(w); err != "" do return err
			w.cut = next_cut(w)
		}
	}
	run.file(w.p, w.f.id, min(0.99, f64(w.total) / f64(max(1, w.f.duration * w.pl.rate / 1000 * w.pl.channels * 2))))
	return run.report(w.p, pieces_share(w), w.label)
}

@(private)
pieces_share :: proc(w: ^Pieces) -> f64 {
	return f64(w.done + w.total * 1000 / (2 * w.pl.channels * w.pl.rate)) / f64(w.all) * 0.9
}

@(private)
flush_piece :: proc(w: ^Pieces) -> Err {
	if w.wav == nil do return ""
	h := wav_head(w.pl, w.in_piece)
	_, _ = os.seek(w.wav, 0, .Start)
	_, _ = os.write(w.wav, h[:])
	os.close(w.wav)
	w.wav = nil
	out := inside(w.tmp, fmt.tprintf("piece%d.m4a", len(w.made)))
	if err := run.watch(encoders.exhale(w.pl.preset, w.name, out), w.tmp, w.p, pieces_share(w), w.label); err != "" do return err
	os.remove(w.name)
	append(w.made, Piece{out, exact(out)})
	return ""
}

// ---------------------------------------------------------------- fdkaac
@(private)
fdk_file :: proc(f: model.File, pl: Plan, out, tmp: string, p: run.Progress, share: f64, label: string) -> Err {
	To :: struct {
		c:     run.Child,
		p:     run.Progress,
		share: f64,
		label: string,
		id:    string,
		bytes: int,
		all:   int,
	}
	t := To{p = p, share = share, label = label, id = f.id, all = max(1, f.duration * pl.rate / 1000 * pl.channels * 2)}
	bad: Err
	t.c, bad = run.start(encoders.fdkaac(pl.encoder, pl.rate, pl.channels, pl.kbps, out), tmp, input = true)
	if bad != "" do return bad
	err := pump(decode(f, pl), tmp, {&t, proc(data: rawptr, b: []u8) -> Err {
		t := (^To)(data)
		if _, e := os.write(t.c.input, b); e != nil do return GONE
		t.bytes += len(b)
		run.file(t.p, t.id, min(0.99, f64(t.bytes) / f64(t.all)))
		return run.report(t.p, t.share, t.label)
	}})
	own := run.finish(&t.c, err == run.CANCELLED)
	if err == run.CANCELLED do return err
	if own != "" do return fmt.aprintf("fdkaac: %s", own)
	return err == GONE ? "" : err
}

GONE :: "The encoder stopped too early."
