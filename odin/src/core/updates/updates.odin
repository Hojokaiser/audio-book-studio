// Newer parts: ask for the list, download, check, put in place.
//
// A part file is: "ABSPART1", a 64 byte Ed25519 signature, and a .tar.gz that the signature is for. The program only takes
// parts signed with the key whose public half is in update.json. So neither the server nor the connection has to be trusted.
package updates

import "../parts"
import "../run"
import "core:archive"
import "core:archive/tar"
import "core:crypto/ed25519"
import "core:encoding/hex"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:slice"
import "core:strings"
import "core:time"

MAGIC :: "ABSPART1"
MOST :: 400 << 20
EXT :: ".abspart"

Config :: struct {
	index, key: string, // address of the list; public key
	ffmpeg:     string, // another source for FFmpeg than the usual one
}
Offer :: struct {
	id, name, version, system, file, notes: string,
	size: int,
}

config :: proc() -> (c: Config) {
	d, err := os.read_entire_file(parts.join(parts.home(), "update.json"), context.allocator)
	if err == nil do _ = json.unmarshal(d, &c)
	if !strings.has_prefix(c.index, "https://") do c.index = ""
	if !strings.has_prefix(c.ffmpeg, "https://") do c.ffmpeg = ""
	return
}

// Flatpak and the Microsoft Store update programs themselves, and want no other way.
Way :: enum {
	Here, // by this program
	Flatpak,
	Store,
	None, // no address or key is set in this version
}
way :: proc() -> Way {
	if os.exists("/.flatpak-info") do return .Flatpak
	if strings.contains(parts.home(), "\\WindowsApps\\") do return .Store
	c := config()
	return c.key == "" || c.index == "" ? .None : .Here
}

@(private)
load :: proc(url, to: string, most: int, p: run.Progress, from, share: f64, text: string) -> run.Err {
	c, bad := run.start({"curl", "-q", "-sS", "-f", "-L", "--globoff", "--proto", "=https", "--proto-redir", "=https", "--connect-timeout", "20",
		"--speed-limit", "200", "--speed-time", "30", "--max-filesize", fmt.aprint(most), "-A", "AudioBookStudio", "-o", to, "--", url}, os.dir(to))
	if bad != "" do return "The program curl was not found."
	for {
		state, _ := os.process_wait(c.process, 60 * time.Millisecond)
		if state.exited {
			run.ended(c.process)
			c.process = {}
			run.finish(&c)
			return state.exit_code == 0 ? "" : "Could not load the update. Check your connection and try again."
		}
		i, err := os.stat(to, context.temp_allocator)
		part := err == nil ? f64(i.size) / f64(max(most, 1)) : 0
		if e := run.report(p, from + share * min(part, 1), text); e != "" {
			run.finish(&c, true)
			return e
		}
	}
}

@(private)
work_folder :: proc() -> (dir: string, err: run.Err) {
	dir = parts.join(parts.added_dir(), fmt.aprintf(".new-%d", time.now()._nsec))
	if os.make_directory_all(dir) != nil do return "", "The folder for parts could not be made."
	return dir, ""
}

// What is newer than the parts in use.
look :: proc(p: run.Progress) -> (out: []Offer, err: run.Err) {
	c := config()
	dir: string
	if dir, err = work_folder(); err != "" do return
	defer os.remove_all(dir)
	f := parts.join(dir, "index.json")
	if err = load(c.index, f, 1 << 20, p, 0, 1, "Looking for updates"); err != "" do return
	d, e := os.read_entire_file(f, context.allocator)
	list: struct {
		items: []Offer `json:"parts"`,
	}
	if e != nil || json.unmarshal(d, &list) != nil do return nil, "The list of updates could not be read."
	mix, off := parts.in_use(), parts.switched_off()
	found := make([dynamic]Offer)
	for o in list.items {
		have, known := mix[o.id]
		if !known || o.system != parts.SYSTEM || !parts.newer(o.version, have.version) || o.size <= 0 || o.size > MOST do continue
		if slice.contains(off, strings.concatenate({o.id, "-", o.version})) do continue
		append(&found, o)
	}
	return found[:], ""
}

// Check a part file and unpack it into an empty folder.
open :: proc(file, folder: string) -> (p: parts.Part, err: run.Err) {
	i, e := os.stat(file, context.temp_allocator)
	if e != nil || i.size > MOST do return p, "This file is too large or cannot be read."
	d, e2 := os.read_entire_file(file, context.allocator)
	defer delete(d)
	if e2 != nil || len(d) < 100 || string(d[:8]) != MAGIC do return p, "This file is not a part of Audio Book Studio."
	key, no_hex := hex.decode(transmute([]u8)config().key, context.temp_allocator)
	pub: ed25519.Public_Key
	if no_hex != nil || len(key) != 32 || !ed25519.public_key_set_bytes(&pub, key) || !ed25519.verify(&pub, d[72:], d[8:72]) {
		return p, "This part is damaged or not from the makers of this program. Nothing was changed."
	}
	a, bad := archive.open(d[72:])
	if bad != nil do return p, "This part is damaged. Nothing was changed."
	defer archive.close(&a)
	if os.make_directory_all(folder) != nil || archive.extract_all(&a, folder) != nil do return p, "The part could not be unpacked."
	ok: bool
	p, ok = parts.read(folder)
	if !ok do return p, "This part was made for another system."
	p.added = true
	may_run(p.folder)
	if old, known := parts.built_in()[p.id]; !known || !parts.newer(p.version, old.version) do return p, fmt.aprintf("“%s” %s is not newer than what came with this program.", p.name, p.version)
	return p, ""
}

_ :: tar // reads the archive

// Put part files in place, all or none. They are used from the next start.
install :: proc(files: []string, p: run.Progress) -> (new: []parts.Part, err: run.Err) {
	dir: string
	if dir, err = work_folder(); err != "" do return
	defer os.remove_all(dir)
	list := make([dynamic]parts.Part)
	for f, i in files {
		if err = run.report(p, 0.8 + 0.1 * f64(i) / f64(len(files)), "Checking"); err != "" do return
		x: parts.Part
		x, err = open(f, parts.join(dir, fmt.aprint(i)))
		if err != "" do return
		append(&list, x)
	}
	return list[:], place(list[:], dir, p)
}

// Unpacking forgets that a file is a program.
@(private)
may_run :: proc(folder: string) {
	when ODIN_OS != .Windows do for sub in ([]string{"bin", "exe", "lib"}) {
		list, _ := os.read_directory_by_path(parts.join(folder, sub), -1, context.allocator)
		for f in list do if f.type == .Regular do _ = os.chmod(f.fullpath, os.perm(0o755))
	}
}

// New parts lie unpacked in dir. Try them, then move them to the others.
@(private)
place :: proc(list: []parts.Part, dir: string, p: run.Progress) -> run.Err {
	// do they fit with the others?
	extra := make([dynamic]parts.Part)
	append(&extra, ..parts.added())
	append(&extra, ..list)
	mix := parts.choose(parts.built_in(), extra[:])
	for x in list do if mix[x.id].folder != x.folder do return fmt.aprintf("“%s” %s does not fit with the other parts yet. Nothing was changed. Update all parts together, or get the newest full version.", x.name, x.version)
	// can they be loaded? Tried in a program of its own, so nothing can happen to this one
	if err := run.report(p, 0.92, "Trying the new parts"); err != "" do return err
	_, _, code, bad := run.capture({os.get_env("ABS_START", context.allocator), "--try", dir})
	if bad != "" || code != 0 do return "The new parts do not work on this computer. Nothing was changed."
	for &x in list {
		to := parts.join(parts.added_dir(), parts.full_name(x))
		if os.exists(to) do _ = os.remove_all(to)
		if os.rename(x.folder, to) != nil do return "The new parts could not be put in place."
		x.folder = to
		parts.switch_on(x)
	}
	return ""
}

// Load the offered parts and put them in place.
update :: proc(offers: []Offer, p: run.Progress) -> (new: []parts.Part, err: run.Err) {
	dir: string
	if dir, err = work_folder(); err != "" do return
	defer os.remove_all(dir)
	base := config().index
	base = base[:strings.last_index_byte(base, '/') + 1]
	total, done := 0, 0
	for o in offers do total += o.size
	files := make([]string, len(offers))
	for o, i in offers {
		if !parts.plain_name(o.file) do return nil, "The list of updates could not be read."
		files[i] = parts.join(dir, o.file)
		if err = load(strings.concatenate({base, o.file}), files[i], o.size, p, 0.8 * f64(done) / f64(total), 0.8 * f64(o.size) / f64(total),
			fmt.aprintf("Loading %s", o.name)); err != "" do return
		done += o.size
	}
	return install(files, p)
}
