package start

// The start program. It is small on purpose: it picks the parts, loads them, connects them and hands over.
// If added parts do not work, it goes back to the ones that came with the program.

import "core:dynlib"
import "core:fmt"
import "core:os"
import "core:strings"
import "../src/core/parts"

version: string // of the whole package, from the file "version"

Begin :: #type proc "c" ()
Give :: #type proc(give: proc(name: string, at: rawptr))
Take :: #type proc(get: proc(name: string) -> rawptr) -> string
Run :: #type proc(args: []string, version: string) -> bool

things: map[string]rawptr // everything the parts give each other, by name

connect :: proc(mix: map[string]parts.Part) -> (err: string) {
	clear(&things)
	takes := make([dynamic]Take)
	for id, p in mix do if p.kind != "tools" {
		lib, ok := dynlib.load_library(parts.join(p.folder, strings.concatenate({id, parts.LIBRARY})))
		if !ok do return fmt.aprintf("%s: %s", p.name, dynlib.last_error())
		begin, a := dynlib.symbol_address(lib, "part_begin")
		give, b := dynlib.symbol_address(lib, "part_give")
		take, c := dynlib.symbol_address(lib, "part_take")
		if !a || !b || !c do return fmt.aprintf("%s: not a part", p.name)
		when ODIN_OS == .Windows do (Begin(begin))()
		(Give(give))(proc(name: string, at: rawptr) {things[strings.clone(name)] = at})
		append(&takes, Take(take))
	}
	for take in takes {
		if miss := take(proc(name: string) -> rawptr {return things[name]}); miss != "" {
			if strings.has_prefix(miss, "credit.") do return "This copy was changed. The real app is free, for everyone: hojokaiser.github.io/audio-book-studio"
			return fmt.aprintf("%s is missing", miss)
		}
	}
	return things["main.run_app"] == nil ? "the window is missing" : ""
}

// Helper programs that come as a part are found before the ones of the computer.
use_tools :: proc(mix: map[string]parts.Part) {
	for _, p in mix do if p.kind == "tools" {
		_ = os.set_env("PATH", strings.concatenate({parts.join(p.folder, "bin"), ODIN_OS == .Windows ? ";" : ":", os.get_env("PATH", context.allocator)}))
	}
}

only_added :: proc(mix: map[string]parts.Part) -> []parts.Part {
	out := make([dynamic]parts.Part)
	for _, p in mix do if p.added do append(&out, p)
	return out[:]
}

// Can these new parts be used with the others? Nothing is shown.
try :: proc(dir: string) -> int {
	extra := make([dynamic]parts.Part)
	append(&extra, ..parts.added())
	for p in parts.in_folder(dir) {
		p := p
		p.added = true
		append(&extra, p)
	}
	mix := parts.choose(parts.built_in(), extra[:])
	if err := connect(mix); err != "" {
		fmt.eprintln(err)
		return 1
	}
	for _, p in mix do if p.kind == "tools" {
		for t in ([]string{"ffmpeg", "ffprobe"}) {
			state, _, _, err := os.process_exec({command = {parts.join(p.folder, "bin", strings.concatenate({t, ODIN_OS == .Windows ? ".exe" : ""})), "-version"}}, context.allocator)
			if err != nil || state.exit_code != 0 do return 1
		}
	}
	return 0
}

main :: proc() {
	args := os.args[1:]
	here, _ := os.get_executable_directory(context.allocator)
	self, _ := os.get_executable_path(context.allocator)
	if app := os.get_env("APPDIR", context.allocator); app != "" && !os.is_directory(parts.join(here, "parts")) {
		here, self = parts.join(app, "bin"), parts.join(app, "AppRun") // in an AppImage the running file is its own ld.so
	}
	restart := self
	if img := os.get_env("APPIMAGE", context.allocator); img != "" && strings.has_suffix(self, "AppRun") do restart = img // its folder is gone when this ends
	_ = os.set_env("ABS_HOME", here)
	_ = os.set_env("ABS_START", self)
	text, _ := os.read_entire_file(parts.join(here, "version"), context.allocator)
	version = strings.trim_space(string(text))
	if len(args) > 0 do switch args[0] {
	case "--version":
		fmt.println("Audio Book Studio", version)
		return
	case "--try":
		os.exit(len(args) > 1 ? try(args[1]) : 1)
	}
	base := parts.built_in()
	if len(base) == 0 do stop("Some files are missing. Unpack the whole download into one folder and start the program there.")
	safe := len(args) > 0 && args[0] == "--built-in"
	if safe do args = args[1:]
	mix := safe ? base : parts.in_use()
	new := only_added(mix)
	back := false
	if len(new) > 0 && parts.failed_last_time() {
		parts.switch_off(new)
		parts.started()
		mix, back = base, true
	}
	if !safe do parts.tidy(mix)
	if len(only_added(mix)) > 0 do parts.starting()
	err := connect(mix)
	if err != "" && len(only_added(mix)) > 0 {
		parts.switch_off(new)
		parts.started()
		mix, back = base, true
		err = connect(mix)
	}
	if err != "" do stop(err)
	use_tools(mix)
	if back do _ = os.set_env("ABS_WENT_BACK", "1")
	again := Run(things["main.run_app"])(args, version)
	parts.started()
	if again {
		_ = os.unset_env("ABS_WENT_BACK")
		cmd := make([dynamic]string)
		append(&cmd, restart)
		if f := os.get_env("ABS_OPEN", context.allocator); f != "" do append(&cmd, f)
		_, _ = os.process_start({command = cmd[:]})
	}
}
