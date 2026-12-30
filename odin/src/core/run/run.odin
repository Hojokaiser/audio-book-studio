// Starting other programs, with progress and cancel.
package run

import "base:runtime"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:time"

Err :: string // "" is fine, CANCELLED was the user, anything else is a message for them
CANCELLED :: "\x00cancelled"

// Tells how far the work is. Returns false when the user cancelled.
Progress :: struct {
	data: rawptr,
	tell: proc(data: rawptr, fraction: f64, text: string) -> bool,
	file: proc(data: rawptr, id: string, share: f64), // how far one file is; may be missing
}

file :: proc(p: Progress, id: string, share: f64) {if p.file != nil do p.file(p.data, id, share)}

report :: proc(p: Progress, fraction: f64, text: string) -> Err {
	return p.tell == nil || p.tell(p.data, fraction, text) ? "" : CANCELLED
}

// The context for a new thread: everything as here, but with memory of its own for short-lived things.
here :: proc() -> runtime.Context {
	c := context
	c.temp_allocator = runtime.default_context().temp_allocator
	return c
}

last_line :: proc(text: string) -> string {
	t := strings.trim_space(text)
	if t == "" do return "The encoder stopped without a message."
	return strings.trim_space(t[strings.last_index_byte(t, '\n') + 1:])
}

// Run to the end and keep what it prints.
capture :: proc(cmd: []string, allocator := context.allocator) -> (out, errors: string, code: int, err: Err) {
	from, to: [2]^os.File
	sync.mutex_lock(&starting)
	e: os.Error
	for i in 0 ..< 2 do if e == nil {
		from[i], to[i], e = os.pipe()
		keep(from[i])
	}
	p: os.Process
	if e == nil do p, e = launch({command = cmd, stdout = to[0], stderr = to[1]})
	for f in to do if f != nil do os.close(f)
	sync.mutex_unlock(&starting)
	defer for f in from do if f != nil do os.close(f)
	if e != nil do return "", "", -1, fmt.aprintf("%s could not be started.", os.base(cmd[0]))
	said: [2][dynamic]u8
	for &s in said do s.allocator = allocator
	open, buf := [2]bool{true, true}, [16384]u8{}
	for open[0] || open[1] {
		rest(from, open) // os.process_exec would ask again and again without a pause
		for f, i in from do if open[i] {
			has, gone := os.pipe_has_data(f)
			if !has && gone == nil do continue
			n, bad := os.read(f, buf[:])
			append(&said[i], ..buf[:max(n, 0)])
			if bad != nil || n <= 0 do open[i] = false
		}
	}
	return string(said[0][:]), string(said[1][:]), wait(p), ""
}

// A program whose output is read or whose input is written, piece by piece.
Child :: struct {
	process: os.Process,
	input:   ^os.File, // write here if asked for
	output:  ^os.File, // read here if asked for
	errors:  ^os.File, // a file on disk, so a talkative program never gets stuck
	name:    string,
}

@(private = "file")
starting: sync.Mutex

// Start a program that writes into a pipe and give our end of it. One at a time, so that no other program holds the pipe open.
reading :: proc(cmd: []string, errors := false) -> (p: os.Process, from: ^os.File, err: os.Error) {
	sync.mutex_lock(&starting)
	defer sync.mutex_unlock(&starting)
	w: ^os.File
	from, w = os.pipe() or_return
	keep(from)
	p, err = launch(errors ? {command = cmd, stderr = w} : {command = cmd, stdout = w})
	os.close(w)
	if err != nil {
		os.close(from)
		from = nil
	}
	return
}

start :: proc(cmd: []string, tmp: string, input := false, output := false) -> (c: Child, err: Err) {
	c.name, _ = os.join_path({tmp, fmt.tprintf("errors-%d.txt", time.now()._nsec)}, context.allocator)
	e: os.Error
	c.errors, e = os.open(c.name, ERRORS)
	if e != nil do return c, "Could not write a temporary file."
	desc := os.Process_Desc{command = cmd, stderr = c.errors}
	in_read, out_write: ^os.File
	sync.mutex_lock(&starting)
	if input do in_read, c.input, _ = os.pipe()
	if output do c.output, out_write, _ = os.pipe()
	keep(c.input)
	keep(c.output)
	desc.stdin, desc.stdout = in_read, out_write
	c.process, e = launch(desc)
	if in_read != nil do os.close(in_read)
	if out_write != nil do os.close(out_write)
	sync.mutex_unlock(&starting)
	if e != nil {
		finish(&c, true)
		return c, fmt.aprintf("%s could not be started.", os.base(cmd[0]))
	}
	return c, ""
}

// Wait for the end and give its last message if it failed. kill: stop it now.
finish :: proc(c: ^Child, kill := false) -> Err {
	if c.input != nil do os.close(c.input)
	if c.output != nil do os.close(c.output)
	c.input, c.output = nil, nil
	bad: Err
	if c.process.handle != 0 || c.process.pid != 0 {
		if code := wait(c.process, kill); !kill && code != 0 {
			d, _ := os.read_entire_file(c.name, context.temp_allocator)
			bad = strings.clone(last_line(string(d)))
		}
	}
	c.process = {}
	if c.errors != nil do os.close(c.errors)
	c.errors = nil
	os.remove(c.name)
	return bad
}

// Run a command to its end while still allowing Cancel.
watch :: proc(cmd: []string, tmp: string, p: Progress, fraction: f64, text: string) -> Err {
	c, bad := start(cmd, tmp)
	if bad != "" do return bad
	for {
		state, _ := os.process_wait(c.process, 100 * time.Millisecond)
		if state.exited {
			d, _ := os.read_entire_file(c.name, context.temp_allocator)
			ended(c.process)
			c.process = {}
			finish(&c)
			return state.exit_code == 0 ? "" : strings.clone(last_line(string(d)))
		}
		if e := report(p, fraction, text); e != "" {
			finish(&c, true)
			return e
		}
	}
}

// The portable version travels, and its drive may have another letter on the next computer. Finds such a file again.
moved :: proc(path: string) -> string {
	d := os.get_env("ABS_DATA", context.temp_allocator)
	if len(d) < 3 || d[1] != ':' || len(path) < 3 || path[1] != ':' || os.is_file(path) do return path
	there := strings.concatenate({d[:1], path[1:]})
	return os.is_file(there) ? there : path
}

// Where settings and added parts are kept.
data_dir :: proc(allocator := context.temp_allocator) -> string {
	if d := os.get_env("ABS_DATA", context.temp_allocator); d != "" do return strings.clone(d, allocator) // the portable version says where
	base: string
	when ODIN_OS == .Windows do base = os.get_env("APPDATA", context.temp_allocator)
	if base == "" do base = os.get_env("XDG_DATA_HOME", context.temp_allocator)
	if base == "" {
		home, _ := os.user_home_dir(context.temp_allocator)
		base, _ = os.join_path({home, ".local", "share"}, context.temp_allocator)
	}
	d, _ := os.join_path({base, "audio-book-studio"}, allocator)
	return d
}
