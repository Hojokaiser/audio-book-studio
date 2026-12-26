package audio

// Joins the files, copying the ones that fit without re-encoding.

import "../encoders"
import "../model"
import "../run"
import "core:fmt"
import "core:os"
import "core:strings"

// Everything the writing of one file needs while its sound streams through.
@(private)
Stream :: struct {
	out:       ^os.File,
	raw:       bool, // counts bytes of raw sound, else frames
	size:      int, // bytes per millisecond parts: sample size * channels
	rate:      int,
	bytes:     int,
	frames:    Counter,
	p:         run.Progress,
	done, all: int,
	label:     string,
	f:         ^model.File, // for its own progress
}

@(private)
stream_ms :: proc(s: ^Stream) -> int {
	return s.raw ? s.bytes * 1000 / (s.size * s.rate) : s.frames.samples * 1000 / s.rate
}

@(private)
take_stream :: proc(data: rawptr, b: []u8) -> Err {
	s := (^Stream)(data)
	if s.raw do s.bytes += len(b)
	else do count(&s.frames, b)
	if _, e := os.write(s.out, b); e != nil do return GONE
	if s.f != nil do run.file(s.p, s.f.id, min(0.99, f64(stream_ms(s)) / f64(s.f.duration)))
	return run.report(s.p, f64(s.done + stream_ms(s)) / f64(s.all) * 0.9, s.label)
}

// Make one sound file from all files, and measure each. Lengths stay empty for a single copied file.
join :: proc(p: ^model.Project, pl: Plan, tmp: string, pr: run.Progress) -> (out: string, lengths: map[string]int, err: Err) {
	lengths = make(map[string]int)
	if len(p.files) == 1 && pl.copied == 1 {
		run.file(pr, p.files[0].id, 1)
		return p.files[0].path, lengths, ""
	}
	total, done := model.length_of(p), 0
	made: map[string]string
	if pl.copied > 0 {
		extra: int
		made, extra, err = convert_odd(p, pl, tmp, pr)
		if err != "" do return
		total += extra
		done = extra
	}

	label :: proc(f: model.File, pl: Plan) -> string {
		return fmt.aprintf("%s %s", pl.why[f.id] == "" ? "Copying" : "Converting", model.base_name(f.path))
	}
	named :: proc(f: model.File, e: Err) -> Err {
		return e == run.CANCELLED ? e : fmt.aprintf("%s: %s", model.base_name(f.path), e)
	}

	if pl.copied > 0 && (pl.format == "opus" || pl.format == "mka") { // these need their container, so join by list
		list := make([dynamic]Piece)
		// Files in different containers count time differently, and joined like that the times go wrong. So bring all into one.
		// FLAC goes into plain .flac files, as Matroska rounds the length of every packet.
		kind := pl.format == "mka" ? ".flac" : ".opus"
		same := true
		for f in p.files {
			src := f.id in made ? made[f.id] : f.path
			first := p.files[0].id in made ? made[p.files[0].id] : p.files[0].path
			if model.extension(src) != strings.clone(model.extension(first)) do same = false
		}
		for f, i in p.files {
			src, share := f.path, f64(done) / f64(total) * 0.9
			if err = run.report(pr, share, label(f, pl)); err != "" do return
			if x, ok := made[f.id]; ok do src = x
			else if !same && model.extension(src) != kind[1:] {
				src = inside(tmp, fmt.tprintf("same%d%s", i, kind))
				c := ff("-i", local(f.path))
				append(&c, ..PLAIN)
				append(&c, "-c", "copy", src)
				if err = run.watch(c[:], tmp, pr, share, label(f, pl)); err != "" do return "", lengths, named(f, err)
			}
			ms := exact(src)
			lengths[f.id] = ms
			done += ms
			append(&list, Piece{src, ms})
			run.file(pr, f.id, 1)
		}
		out = inside(tmp, fmt.tprintf("book%s", ext_of(pl.format)))
		return out, lengths, concat(list[:], out, tmp, pr)
	}

	if pl.encoder == "exhale" {
		pieces := make([dynamic]Piece)
		for f in p.files {
			w := Pieces{f = f, pl = pl, tmp = tmp, made = &pieces, p = pr, done = done, all = total, label = label(f, pl)}
			w.cut = next_cut(&w)
			before := len(pieces)
			err = pump(decode(f, pl), tmp, {&w, take_pieces})
			if err == "" do err = flush_piece(&w)
			if w.wav != nil do os.close(w.wav)
			if err != "" do return "", lengths, named(f, err)
			if w.total == 0 do return "", lengths, fmt.aprintf("%s has no readable sound.", model.base_name(f.path))
			ms := 0
			for x in pieces[before:] do ms += x.ms
			lengths[f.id] = ms
			done += f.duration
			run.file(pr, f.id, 1)
		}
		out = inside(tmp, "book.m4a")
		return out, lengths, concat(pieces[:], out, tmp, pr)
	}

	raw := pl.format == "m4b" ? "adts" : pl.format == "mka" ? "matroska" : pl.format
	own := strings.has_prefix(pl.encoder, "fdk")
	convert := pl.copied == 0
	out = inside(tmp, own && convert ? "book.m4a" : pl.format == "m4b" ? "book.aac" : fmt.tprintf("book%s", ext_of(pl.format)))
	deep := pl.format == "mka" && pl.bits > 16
	s := Stream{raw = convert, size = (deep ? 4 : 2) * pl.channels, rate = pl.rate, p = pr, all = total}
	enc: run.Child
	if convert { // one encoder for the whole book, so there are no gaps between files
		cmd: []string
		if own do cmd = encoders.fdkaac(pl.encoder, pl.rate, pl.channels, pl.kbps, out)
		else {
			c := make([dynamic]string)
			append(&c, FF, "-hide_banner", "-v", "error", "-f", deep ? "s32le" : "s16le")
			append(&c, ..shape(pl))
			append(&c, "-i", "pipe:0")
			append(&c, ..encoder(pl))
			append(&c, "-f", raw, out)
			cmd = c[:]
		}
		if enc, err = run.start(cmd, tmp, input = true); err != "" do return
		s.out = enc.input
	} else {
		e: os.Error
		if s.out, e = os.open(out, {.Write, .Create, .Trunc}); e != nil do return "", lengths, "Could not write a temporary file."
	}
	for &f in p.files {
		s.f = &f
		s.done, s.bytes, s.frames, s.label = done, 0, {aac = pl.format == "m4b"}, label(f, pl)
		odd := pl.why[f.id] != ""
		if odd && !convert {
			d, e := os.read_entire_file(made[f.id], context.allocator)
			err = e != nil ? "Could not read a temporary file." : take_stream(&s, d)
			delete(d)
			os.remove(made[f.id])
		} else {
			c := ff("-i", local(f.path))
			append(&c, ..PLAIN)
			if convert {
				append(&c, ..shape(pl))
				append(&c, "-f", deep ? "s32le" : "s16le")
			} else {
				append(&c, "-c", "copy")
				if pl.format == "mp3" do append(&c, "-write_xing", "0", "-id3v2_version", "0")
				append(&c, "-f", raw)
			}
			append(&c, "pipe:1")
			err = pump(c[:], tmp, {&s, take_stream})
		}
		if err == GONE && convert do break // the encoder says why below
		if err != "" do break
		ms := stream_ms(&s)
		delete(s.frames.rest)
		if ms == 0 {
			err = "has no readable sound."
			break
		}
		lengths[f.id] = ms
		done += ms
		run.file(pr, f.id, 1)
		if err != "" do break
	}
	if convert {
		why := run.finish(&enc, err != "" && err != GONE)
		if why != "" && (err == "" || err == GONE) {
			if strings.contains(why, "unsupported profile") {
				why = "Your fdkaac was made without HE-AAC. Choose AAC-LC, or use a full version of fdkaac."
			}
			err = why
		}
	} else do os.close(s.out)
	if err != "" && err != run.CANCELLED && s.label != "" && !strings.has_prefix(err, "Your fdkaac") {
		for f in p.files do if f.id not_in lengths do return "", lengths, named(f, err)
	}
	return
}
