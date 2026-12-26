// Everything about sound. FFmpeg does the work.
package audio

// Finding audio files and reading what is in them.

import "../encoders"
import "../model"
import "../run"
import "../tags"
import "core:crypto/hash"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"

Err :: run.Err

EXTS := [?]string{"mp3", "m4a", "m4b", "mp4", "aac", "flac", "ogg", "oga", "opus", "wav", "wma", "mka", "aif", "aiff", "ape", "wv", "ac3"}

FF :: "ffmpeg"
FFPROBE :: "ffprobe"

// The start of every FFmpeg command.
ff :: proc(more: ..string) -> [dynamic]string {
	c := make([dynamic]string)
	append(&c, FF, "-hide_banner", "-nostdin", "-v", "error")
	append(&c, ..more)
	return c
}

local :: proc(path: string) -> string {return strings.concatenate({"file:", path})}

// Audio files among these paths, looking inside folders.
find :: proc(paths: []string) -> []string {
	out := make([dynamic]string)
	for p in paths {
		if !os.is_directory(p) {
			append(&out, strings.clone(p))
			continue
		}
		w := os.walker_create(p)
		defer os.walker_destroy(&w)
		for fi in os.walker_walk(&w) {
			if strings.has_prefix(fi.name, ".") {
				if fi.type == .Directory do os.walker_skip_dir(&w)
				continue
			}
			if fi.type != .Directory && slice.contains(EXTS[:], model.extension(fi.name)) do append(&out, strings.clone(fi.fullpath))
		}
	}
	return out[:]
}

inspect :: proc(path: string) -> (d: json.Object, err: Err) {
	out, errors, code, bad := run.capture({FFPROBE, "-v", "error", "-of", "json", "-show_format", "-show_streams", "-show_chapters", local(path)})
	if bad != "" do return nil, bad
	if code != 0 do return nil, strings.clone(run.last_line(errors))
	v, e := json.parse_string(out)
	o, ok := v.(json.Object)
	if e != nil || !ok do return nil, "FFmpeg gave an answer this app does not understand."
	return o, ""
}

@(private)
str :: proc(o: json.Object, k: string) -> string {
	#partial switch v in o[k] {
	case json.String: return v
	case json.Float: return fmt.aprintf("%v", v)
	case json.Integer: return fmt.aprintf("%v", v)
	}
	return ""
}

@(private)
num :: proc(o: json.Object, k: string) -> f64 {
	#partial switch v in o[k] {
	case json.String:
		n, _ := strconv.parse_f64(v)
		return n
	case json.Float: return v
	case json.Integer: return f64(v)
	}
	return 0
}

@(private)
round :: proc(x: f64) -> int {return int(x + 0.5)}

probe :: proc(file: string) -> (f: model.File, err: Err) {
	path, _ := os.get_absolute_path(file, context.allocator)
	if !os.is_file(path) do return f, "This file does not exist."
	d, bad := inspect(path)
	if bad != "" do return f, bad
	streams, _ := d["streams"].(json.Array)
	s, pic: json.Object
	for v in streams {
		o, _ := v.(json.Object)
		if s == nil && str(o, "codec_type") == "audio" do s = o
		at, _ := o["disposition"].(json.Object)
		if pic == nil && str(o, "codec_type") == "video" && num(at, "attached_pic") != 0 do pic = o
	}
	if s == nil do return f, "There is no sound in this file."
	tag, ext := str(s, "codec_tag_string"), model.extension(path)
	if tag == "aavd" || tag == "drms" || ext == "aax" || ext == "aa" do return f, "This file is copy-protected and cannot be read."
	format, _ := d["format"].(json.Object)
	dur := num(s, "duration")
	if dur == 0 do dur = num(format, "duration")
	if dur <= 0 do return f, "The length of this file is unknown. It may be damaged."
	st, _ := s["tags"].(json.Object)
	ft, _ := format["tags"].(json.Object)
	bits, rate := int(num(s, "bits_per_raw_sample")), int(num(s, "bit_rate"))
	f = {
		id = model.new_id(), path = path, duration = round(dur * 1000), codec = str(s, "codec_name"), profile = str(s, "profile"),
		rate = int(num(s, "sample_rate")), channels = int(num(s, "channels")), bits = bits > 0 ? bits : 16,
		bitrate = rate > 0 ? rate : int(num(format, "bit_rate")), tags = tags.read(st, ft),
	}
	chapters, _ := d["chapters"].(json.Array)
	slice.stable_sort_by(chapters[:], proc(a, b: json.Value) -> bool {
		x, _ := a.(json.Object)
		y, _ := b.(json.Object)
		return num(x, "start_time") < num(y, "start_time")
	})
	for v, i in chapters {
		c, _ := v.(json.Object)
		start := round(num(c, "start_time") * 1000)
		if start >= f.duration || len(f.marks) > 0 && start <= f.marks[len(f.marks) - 1].start do continue
		ct, _ := c["tags"].(json.Object)
		name := str(ct, "title")
		append(&f.marks, model.Mark{start, name != "" ? name : fmt.aprintf("Chapter %d", i + 1)})
	}
	if pic != nil do f.cover = cover(path, int(num(pic, "index")), str(pic, "codec_name"))
	return f, ""
}

// Save the picture inside a file once, and return where.
@(private)
cover :: proc(path: string, index: int, codec: string) -> string {
	if codec != "mjpeg" && codec != "png" do return ""
	c := ff("-i", local(path), "-map", fmt.aprintf("0:%d", index), "-c", "copy", "-frames:v", "1", "-f", "image2pipe", "pipe:1")
	out, _, code, err := run.capture(c[:])
	if err != "" || code != 0 || out == "" do return ""
	return keep_cover(transmute([]u8)out)
}

// Keep a picture under a name made from its content. "" if it is neither JPEG nor PNG.
keep_cover :: proc(data: []u8) -> string {
	ext := tags.picture_kind(data)
	if ext == "" do return ""
	sum := hash.hash_bytes(.SHA256, data, context.temp_allocator)
	dir, _ := os.join_path({run.data_dir(), "covers"}, context.temp_allocator)
	b := strings.builder_make()
	fmt.sbprintf(&b, "%s/", dir)
	for x in sum[:12] do fmt.sbprintf(&b, "%02x", x)
	fmt.sbprintf(&b, ".%s", ext)
	out := strings.to_string(b)
	if !os.exists(out) {
		_ = os.make_directory_all(dir)
		part := fmt.tprintf("%s.%s", out, model.new_id()) // several files with the same picture load at once
		if os.write_entire_file(part, data) != nil do return ""
		_ = os.rename(part, out)
	}
	return out
}

codec_name :: proc(codec: string) -> string {
	switch codec {
	case "aac", "mp3", "flac": return strings.to_upper(codec, context.temp_allocator)
	case "opus": return "Opus"
	case "alac": return "Apple Lossless"
	case "vorbis": return "Vorbis"
	case "wmav2": return "WMA"
	}
	return strings.has_prefix(codec, "pcm_") ? "PCM" : strings.to_upper(codec, context.temp_allocator)
}

khz :: proc(rate: int, allocator := context.temp_allocator) -> string {
	if rate % 1000 == 0 do return fmt.aprintf("%d", rate / 1000, allocator = allocator)
	s := fmt.aprintf("%.3f", f64(rate) / 1000, allocator = allocator)
	return strings.trim_right(s, "0")
}

ways :: proc(channels: int) -> string {
	return channels == 1 ? "mono" : channels == 2 ? "stereo" : fmt.tprintf("%d channels", channels)
}

describe :: proc(f: model.File, allocator := context.temp_allocator) -> string {
	name := codec_name(f.codec)
	if f.codec == "aac" && f.profile != "LC" && f.profile != "" do name = f.profile
	return fmt.aprintf("%s, %s kHz, %s", name, khz(f.rate), ways(f.channels), allocator = allocator)
}

