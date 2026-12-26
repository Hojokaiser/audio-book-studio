// The programs the user can bring along, the notice about them, and small settings that outlive a project.
package encoders

import "../run"
import "core:encoding/json"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:time"

Tool :: struct {
	name, file, ask, maker, site: string,
}

TOOLS := [?]Tool{
	{"fdkaac", "fdkaac.exe", "-h", "the FDK AAC library by Fraunhofer IIS and the fdkaac program by nu774", "https://github.com/nu774/fdkaac"},
	{"exhale", "exhale.exe", "-V", "exhale by Christian R. Helmrich, project ecodis", "https://gitlab.com/ecodis/exhale"},
}

Choice :: struct {
	key, label, tool: string,
}

CHOICES := [?]Choice{
	{"ffmpeg", "AAC-LC (built in)", ""},
	{"fdk-lc", "fdkaac, AAC-LC", "fdkaac"},
	{"fdk-he", "fdkaac, HE-AAC", "fdkaac"},
	{"fdk-he2", "fdkaac, HE-AAC v2 (stereo)", "fdkaac"},
	{"exhale", "exhale, xHE-AAC", "exhale"},
}

// exhale's presets and their stereo bitrate; the others give a warning or refuse common sample rates
Preset :: struct {
	key:  string,
	kbps: int,
}
PRESETS := [?]Preset{
	{"b", 48}, {"c", 60}, {"d", 72}, {"e", 84}, {"f", 96}, {"g", 108}, {"2", 80}, {"3", 96}, {"4", 112}, {"5", 128},
	{"6", 144}, {"7", 160}, {"8", 176}, {"9", 192},
}

NOTICE :: `%s is separate software made by others: %s. It is not included with Audio Book Studio, not downloaded by it, and its makers have nothing to do with this app.

By choosing it you confirm that:

• You obtained %s yourself and may use it under its own licence.
• AAC, HE-AAC and xHE-AAC can be covered by patents. The licence of %s grants no patent rights. Whether you need a patent licence depends on your country and on what you do with the files, and getting one is up to you.
• You only choose a program file you trust. Audio Book Studio runs it on your computer with your rights.
• %s is used as it is, without any warranty from its makers or from Audio Book Studio.

This is a notice, not legal advice.`

RISK :: `The built-in AAC-LC plays on practically every device and is right for most books.

With this switch you can also use HE-AAC, HE-AAC v2 and xHE-AAC, which make smaller files. You do this at your own risk:

• The encoders are not included. You bring fdkaac or exhale yourself and follow their licences.
• These formats can be covered by patents. Whether you need a patent licence depends on your country and on what you do with the files, and getting one is up to you.
• Not every player can play these files, xHE-AAC least of all. Try one before you make a long book.
• There is no warranty for the programs or for the files they make.

This is a notice, not legal advice.`

notice :: proc(t: Tool, allocator := context.allocator) -> string {
	return fmt.aprintf(NOTICE, t.name, t.maker, t.name, t.name, t.name, allocator = allocator)
}

tool :: proc(name: string) -> Tool {
	for t in TOOLS do if t.name == name do return t
	return {}
}

choice :: proc(key: string) -> Choice {
	for c in CHOICES do if c.key == key do return c
	return CHOICES[0]
}

preset_kbps :: proc(key: string) -> int {
	for p in PRESETS do if p.key == key do return p.kbps
	return PRESETS[1].kbps
}

// ---------------------------------------------------------------- settings
@(private)
load :: proc() -> json.Object {
	f, _ := os.join_path({run.data_dir(), "settings.json"}, context.temp_allocator)
	d, err := os.read_entire_file(f, context.temp_allocator)
	if err != nil do return make(json.Object)
	v, bad := json.parse_string(string(d))
	if o, ok := v.(json.Object); ok && bad == nil do return o
	return make(json.Object)
}

@(private)
store :: proc(o: json.Object) {
	dir := run.data_dir()
	_ = os.make_directory_all(dir)
	f, _ := os.join_path({dir, "settings.json"}, context.temp_allocator)
	d, err := json.marshal(o, {pretty = true, use_spaces = true, spaces = 1, sort_maps_by_key = true}, context.temp_allocator)
	if err != nil do return
	part := strings.concatenate({f, ".tmp"}, context.temp_allocator)
	if os.write_entire_file(part, d) == nil do _ = os.rename(part, f)
}

setting :: proc(name: string, otherwise := "") -> string {
	if s, ok := load()[name].(json.String); ok do return s
	return otherwise
}

keep_setting :: proc(name, value: string) {
	o := load()
	o[name] = json.String(value)
	store(o)
}

// ---------------------------------------------------------------- programs
// The program the user chose, or "" if there is none or it is gone.
path :: proc(name: string) -> string {
	d, ok := load()[name].(json.Object)
	if !ok do return ""
	agreed, _ := d["agreed"].(json.String)
	p, _ := d["path"].(json.String)
	p = run.moved(p)
	return agreed != "" && os.is_file(p) ? p : ""
}

// Start the program once and return its version, or what is wrong.
test :: proc(name, file: string) -> (version: string, err: run.Err) {
	t := tool(name)
	when ODIN_OS != .Windows {
		head: [2]u8
		if f, e := os.open(file); e == nil {
			_, _ = os.read(f, head[:])
			os.close(f)
		}
		if string(head[:]) == "MZ" do return "", fmt.aprintf("This is the Windows version of %s. Linux cannot run an EXE file, so please choose the Linux version.", name)
	}
	out, errors, _, bad := run.capture({file, t.ask})
	if bad != "" do return "", bad
	if strings.contains(errors, "error while loading shared libraries") {
		return "", fmt.aprintf("%s needs a library that is not here. In the Flatpak version, choose a %s that brings its libraries along (a static build).", name, name)
	}
	text := strings.concatenate({out, "\n", errors}, context.temp_allocator)
	for l in strings.split_lines(text, context.temp_allocator) {
		w := strings.fields(l, context.temp_allocator)
		if len(w) > 1 && w[0] == name do return strings.clone(w[1]), ""
	}
	return "", fmt.aprintf("This does not seem to be %s.", name)
}

// Remember a program. Call only after the user agreed to the notice.
choose :: proc(name, file: string) -> (version: string, err: run.Err) {
	version, err = test(name, file)
	if err != "" do return
	full, _ := os.get_absolute_path(file, context.allocator)
	y, m, d := time.date(time.now())
	e := make(json.Object)
	e["path"], e["version"] = json.String(full), json.String(version)
	e["agreed"] = json.String(fmt.aprintf("%d-%02d-%02d", y, int(m), d))
	o := load()
	o[name] = e
	store(o)
	return
}

forget :: proc(name: string) {
	o := load()
	delete_key(&o, name)
	store(o)
}

// ---------------------------------------------------------------- how they are called
// Reads raw 16-bit sound from its input.
fdkaac :: proc(kind: string, rate, channels, kbps: int, out: string) -> []string {
	c := make([dynamic]string)
	append(&c, path("fdkaac"), "-S", "-R", "--raw-channels", fmt.aprint(channels), "--raw-rate", fmt.aprint(rate), "--raw-format", "S16L")
	append(&c, "-p", kind == "fdk-he" ? "5" : kind == "fdk-he2" ? "29" : "2", "-b", fmt.aprint(kbps * 1000))
	if strings.has_suffix(out, ".aac") do append(&c, "-f", "2")
	else do append(&c, "-G", "1")
	append(&c, "-o", out, "-")
	return c[:]
}

exhale :: proc(preset, wav, out: string) -> []string {
	c := make([]string, 4)
	c[0], c[1], c[2], c[3] = path("exhale"), preset, wav, out
	return c
}
