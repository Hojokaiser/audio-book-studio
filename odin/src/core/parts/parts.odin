// The parts of this program: which are there, and which of them fit together.
//
// Every part is a folder with part.json and its library. The ones that came with the program are in parts/ next to it.
// Newer ones the user added are in the data folder. The start program (start/start.odin) and the window "Parts and
// updates" both use this file.
package parts

import "../run"
import "core:encoding/json"
import "core:os"
import "core:slice"
import "core:strconv"
import "core:strings"
import "core:time"

SYSTEM :: "windows" when ODIN_OS == .Windows else "linux"
LIBRARY :: ".dll" when ODIN_OS == .Windows else ".so"

Part :: struct {
	id, name, about, version, system, kind: string, // kind: "" is program code, "tools" helper programs
	gives, uses: map[string]string, // what other parts can use, and what this one needs, each with the form it has
	folder:      string `json:"-"`,
	added:       bool `json:"-"`,
}

join :: proc(a: ..string) -> string {
	s, _ := os.join_path(a, context.allocator)
	return s
}

// The start program sets where the program is.
home :: proc() -> string {return os.get_env("ABS_HOME", context.allocator)}
added_dir :: proc() -> string {return join(run.data_dir(), "parts")}

// "1.10" is newer than "1.9".
newer :: proc(a, b: string) -> bool {
	x, y := strings.split(a, ".", context.temp_allocator), strings.split(b, ".", context.temp_allocator)
	for i in 0 ..< max(len(x), len(y)) {
		n, m: int
		if i < len(x) do n, _ = strconv.parse_int(x[i], 10)
		if i < len(y) do m, _ = strconv.parse_int(y[i], 10)
		if n != m do return n > m
	}
	return false
}

plain_name :: proc(s: string) -> bool {
	if len(s) == 0 || len(s) > 40 || s[0] == '.' do return false
	for c in s do switch c {
	case 'a' ..= 'z', '0' ..= '9', '-', '.':
	case: return false
	}
	return true
}

read :: proc(folder: string) -> (p: Part, ok: bool) {
	d, err := os.read_entire_file(join(folder, "part.json"), context.allocator)
	if err != nil || json.unmarshal(d, &p) != nil do return
	p.folder = folder
	return p, plain_name(p.id) && plain_name(p.version) && p.system == SYSTEM
}

in_folder :: proc(dir: string) -> []Part {
	out := make([dynamic]Part)
	list, _ := os.read_directory_by_path(dir, -1, context.allocator)
	for f in list do if f.type == .Directory && f.name[0] != '.' {
		if p, ok := read(join(dir, f.name)); ok do append(&out, p)
	}
	return out[:]
}

built_in :: proc() -> map[string]Part {
	out := make(map[string]Part)
	for p in in_folder(join(home(), "parts")) do out[p.id] = p
	return out
}

// Parts the user added, without the ones that were switched off.
added :: proc() -> []Part {
	out, off := make([dynamic]Part), switched_off()
	for p in in_folder(added_dir()) do if !slice.contains(off, full_name(p)) {
		p := p
		p.added = true
		append(&out, p)
	}
	return out[:]
}

full_name :: proc(p: Part) -> string {return strings.concatenate({p.id, "-", p.version})}

// Two parts that do not fit together: user needs something from owner that is not there or has another form.
misfit :: proc(mix: map[string]Part) -> (user, owner: string, bad: bool) {
	give := make(map[string]string, context.temp_allocator)
	whose := make(map[string]string, context.temp_allocator)
	for id, p in mix do for k, v in p.gives do give[k], whose[k] = v, id
	for id, p in mix do for k, v in p.uses do if give[k] != v do return id, whose[k], true
	return
}

// The newest copy of every part that fits with all others. What came with the program always fits together.
choose :: proc(base: map[string]Part, extra: []Part) -> map[string]Part {
	mix := make(map[string]Part)
	for id, p in base do mix[id] = p
	for p in extra do if p.id in base && newer(p.version, mix[p.id].version) do mix[p.id] = p
	for _ in 0 ..= len(base) {
		user, owner, bad := misfit(mix)
		if !bad do return mix
		// go back with the one that was added
		if mix[user].added do mix[user] = base[user]
		else if owner != "" && mix[owner].added do mix[owner] = base[owner]
		else do break // something that is gone, so nobody owns it
	}
	clear(&mix)
	for id, p in base do mix[id] = p
	return mix
}

in_use :: proc() -> map[string]Part {return choose(built_in(), added())}

// ---------------------------------------------------------------- going back
@(private = "file")
off_file :: proc() -> string {return join(added_dir(), "off.json")}

switched_off :: proc() -> []string {
	names: []string
	d, err := os.read_entire_file(off_file(), context.allocator)
	if err == nil do _ = json.unmarshal(d, &names)
	return names
}

// Not used any more from the next start, and not offered again.
switch_off :: proc(list: []Part) {
	names := make([dynamic]string)
	append(&names, ..switched_off())
	for p in list do if !slice.contains(names[:], full_name(p)) do append(&names, full_name(p))
	d, _ := json.marshal(names[:])
	_ = os.make_directory_all(added_dir())
	_ = os.write_entire_file(off_file(), d)
}

// A part the user chose again after going back.
switch_on :: proc(p: Part) {
	names := make([dynamic]string)
	for n in switched_off() do if n != full_name(p) do append(&names, n)
	d, _ := json.marshal(names[:])
	_ = os.write_entire_file(off_file(), d)
}

// Go back to what came with the program.
go_back :: proc(id: string) {
	list := make([dynamic]Part)
	for p in added() do if p.id == id do append(&list, p)
	switch_off(list[:])
}

// ---------------------------------------------------------------- a start that goes wrong
// This file is there while the program starts with added parts. If it is still there at the next start, that failed.
@(private = "file")
mark_file :: proc() -> string {return join(added_dir(), "starting")}

starting :: proc() {_ = os.write_entire_file(mark_file(), "")}
started :: proc() {if os.exists(mark_file()) do _ = os.remove(mark_file())}
failed_last_time :: proc() -> bool {
	i, err := os.stat(mark_file(), context.temp_allocator)
	// a very new one can also belong to a second window that is just opening
	return err == nil && time.since(i.modification_time) > 4 * time.Second
}

// Delete added parts that are no longer needed, and what a stopped download left. Only at the start: Windows keeps files in use locked.
tidy :: proc(mix: map[string]Part) {
	list, _ := os.read_directory_by_path(added_dir(), -1, context.allocator)
	for f in list do if strings.has_prefix(f.name, ".new-") && time.since(f.modification_time) > 24 * time.Hour do _ = os.remove_all(join(added_dir(), f.name))
	off := switched_off()
	for p in in_folder(added_dir()) {
		m, known := mix[p.id]
		if p.kind == "tools" && slice.contains(off, full_name(p)) { // these are large, and can be loaded again
			_ = os.remove_all(p.folder)
			continue
		}
		if known && !newer(p.version, m.version) && m.folder != p.folder do _ = os.remove_all(p.folder)
	}
}
