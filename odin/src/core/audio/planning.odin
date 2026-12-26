package audio

// Decides what is copied and what must be converted.

import "../encoders"
import "../model"
import "core:fmt"
import "core:os"
import "core:strings"

Format :: struct {
	key, label, ext: string,
}
FORMATS := [?]Format{
	{"m4b", "M4B audiobook (AAC)", ".m4b"}, {"mp3", "MP3", ".mp3"}, {"opus", "Opus", ".opus"},
	{"mka", "Matroska audio (FLAC, lossless)", ".mka"},
}
RATES := [?]int{8000, 11025, 12000, 16000, 22050, 24000, 32000, 44100, 48000}

ext_of :: proc(format: string) -> string {return format == "" ? "" : fmt.tprintf(".%s", format)}

home :: proc(codec: string) -> string {
	switch codec {
	case "aac", "alac": return "m4b"
	case "mp3", "opus": return codec
	case "flac": return "mka"
	}
	return ""
}

Plan :: struct {
	format, encoder, preset:     string,
	why:                         map[string]string, // file id to the reason it is converted, "" when copied
	rate, channels, bits, kbps:  int,
	copied, converted:           int,
}

@(private)
Signature :: struct {
	codec:                string,
	rate, channels, bits: int,
}

// Files with the same signature can be joined as they are.
@(private)
signature :: proc(f: model.File) -> Signature {
	return {f.codec, f.codec == "opus" ? 48000 : f.rate, f.channels, f.codec == "flac" ? f.bits : 0}
}

@(private)
copyable :: proc(f: model.File, alone: bool) -> bool {
	switch f.codec {
	case "mp3", "opus", "flac": return true
	case "aac": return alone || f.profile == "LC"
	case "alac": return alone
	}
	return false
}

plan :: proc(p: ^model.Project, allocator := context.temp_allocator) -> (pl: Plan) {
	context.allocator = allocator
	out := p.out
	alone := len(p.files) == 1
	pl = {format = out.format, encoder = "ffmpeg", preset = out.preset, why = make(map[string]string)}
	best: Signature
	most := 0
	if out.copy {
		Weight :: struct {
			sig: Signature,
			ms:  int,
		}
		ws := make([dynamic]Weight, context.temp_allocator)
		next: for f in p.files {
			if !copyable(f, alone) || out.format != "auto" && out.format != home(f.codec) do continue
			for &w in ws do if w.sig == signature(f) {
				w.ms += f.duration
				continue next
			}
			append(&ws, Weight{signature(f), f.duration})
		}
		for w in ws do if w.ms > most do best, most = w.sig, w.ms
	}
	if most > 0 {
		like: model.File
		bits, total: f64
		for f in p.files do if copyable(f, alone) && signature(f) == best {
			if like.id == "" do like = f
			bits += f64(f.bitrate) * f64(f.duration)
			total += f64(f.duration)
		}
		pl.format = home(best.codec)
		for f in p.files {
			if signature(f) != best do pl.why[f.id] = fmt.aprintf("%s, but the rest is %s", describe(f), describe(like))
			else if !copyable(f, alone) do pl.why[f.id] = fmt.aprintf("%s sound cannot be joined as it is", f.profile)
			else do pl.why[f.id] = ""
		}
		pl.rate, pl.channels, pl.bits = best.rate, best.channels, like.bits
		// only AAC-LC can be joined with copied AAC-LC
		if pl.format == "m4b" && strings.has_prefix(out.encoder, "fdk") && best.codec == "aac" && !alone do pl.encoder = "fdk-lc"
		if best.codec != "flac" do pl.kbps = max(32, round(bits / total / 1000))
	} else {
		if pl.format == "auto" do pl.format = "m4b"
		reason := !out.copy ? "You chose to convert everything" : fmt.aprintf("This sound cannot go into %s as it is", ext_of(pl.format))
		top, mono := 0, true
		for f in p.files {
			pl.why[f.id] = reason
			top, pl.bits = max(top, f.rate), max(pl.bits, f.bits)
			if f.channels != 1 do mono = false
		}
		if len(p.files) == 0 do top, pl.bits = 44100, 16
		if pl.format == "mka" do pl.rate = top
		else {
			pl.rate = 48000
			if pl.format != "opus" do for r in RATES do if r >= top {
				pl.rate = r
				break
			}
		}
		pl.channels = out.mono || mono ? 1 : 2
		pl.kbps = out.bitrate > 0 ? out.bitrate : (pl.format == "opus" ? 48 : 64) * pl.channels
		if pl.format == "m4b" do pl.encoder = out.encoder
		if pl.encoder == "fdk-he2" && pl.channels == 1 do pl.encoder = "fdk-he" // version 2 only adds something to stereo
		switch pl.encoder {
		case "fdk-he", "fdk-he2":
			two := pl.encoder == "fdk-he2"
			pl.rate = max(pl.rate, 32000)
			pl.kbps = min(out.bitrate > 0 ? out.bitrate : 32 * (two ? 1 : pl.channels), pl.channels == 1 || two ? 64 : 128)
		case "exhale":
			if pl.rate != 48000 do pl.rate = 44100
			k := f64(encoders.preset_kbps(out.preset))
			pl.kbps = round(pl.channels == 1 ? k * 0.6 : k)
		}
	}
	pl.kbps = min(pl.kbps, 320)
	for _, w in pl.why {
		if w == "" do pl.copied += 1
		else do pl.converted += 1
	}
	return
}

// How many files are copied and how many converted, over everything that will be written.
tally :: proc(p: ^model.Project) -> (copied, converted: int) {
	for &u in model.units(p) {
		pl := plan(&u)
		copied += pl.copied
		converted += pl.converted
	}
	return
}

// Size of the files now and of the finished book, in bytes. known: false when it depends on the sound.
estimate :: proc(p: ^model.Project, pl: Plan) -> (now, later: f64, known: bool) {
	known = true
	for f in p.files {
		sec := f64(f.duration) / 1000
		now += sec * f64(f.bitrate) / 8
		if pl.why[f.id] == "" do later += sec * f64(f.bitrate) / 8
		else if pl.format == "mka" do known = false
		else do later += sec * f64(pl.kbps) * 125
	}
	return
}

// What a converted file becomes.
target :: proc(pl: Plan, allocator := context.temp_allocator) -> string {
	name: string
	switch pl.format {
	case "m4b":
		switch pl.encoder {
		case "fdk-he": name = "HE-AAC"
		case "fdk-he2": name = "HE-AAC v2"
		case "exhale": name = "xHE-AAC"
		case: name = "AAC-LC"
		}
	case "mp3": name = "MP3"
	case "opus": name = "Opus"
	case: name = "FLAC"
	}
	s := fmt.aprintf("%s, %s kHz, %s", name, khz(pl.rate), ways(pl.channels), allocator = allocator)
	return pl.format == "mka" ? s : fmt.aprintf("%s, %d kbit/s", s, pl.kbps, allocator = allocator)
}

// Headline and detail for the plan.
summary :: proc(p: ^model.Project, pl: Plan, allocator := context.temp_allocator) -> (head, detail: string) {
	context.allocator = allocator
	n := len(p.files)
	if n == 0 do return
	if pl.converted == 0 {
		return "No re-encoding", n > 1 ? fmt.aprintf("All %d files are %s. The sound is copied untouched.", n, describe(p.files[0])) :
			fmt.aprintf("The file is %s. The sound is copied untouched.", describe(p.files[0]))
	}
	to := fmt.aprintf("%s, %s kHz, %s", ext_of(pl.format), khz(pl.rate), ways(pl.channels))
	if pl.format != "mka" do to = fmt.aprintf("%s, %s%d kbit/s", to, pl.encoder == "exhale" ? "about " : "", pl.kbps)
	if pl.encoder != "ffmpeg" do to = fmt.aprintf("%s, with %s", to, encoders.choice(pl.encoder).label)
	if pl.copied > 0 do return fmt.aprintf("%d of %d files copied untouched", pl.copied, n), fmt.aprintf("%d converted to match: %s", pl.converted, to)
	return "Everything is converted", to
}

// Reasons the export cannot run.
check :: proc(p: ^model.Project, dest := "", allocator := context.temp_allocator) -> []string {
	context.allocator = allocator
	out := make([dynamic]string)
	if len(p.files) == 0 {
		append(&out, "Add at least one audio file.")
		return out[:]
	}
	to: os.File_Info
	there := false
	if dest != "" {
		e: os.Error
		to, e = os.stat(dest, allocator)
		there = e == nil
	}
	clash := false
	for f in p.files {
		fi, e := os.stat(f.path, allocator)
		if e != nil do append(&out, fmt.aprintf("File not found: %s", f.path))
		else if there && os.same_file(to, fi) do clash = true
	}
	if p.cover != "" && !os.exists(p.cover) do append(&out, fmt.aprintf("Cover picture not found: %s", p.cover))
	pl := plan(p)
	tool := encoders.choice(pl.encoder).tool
	if pl.converted > 0 && tool != "" && encoders.path(tool) == "" {
		append(&out, fmt.aprintf("Choose your %s program on the Encoding page, or another encoder.", tool))
	}
	if clash do append(&out, "The book cannot replace one of its own files. Choose another name.")
	return out[:]
}
