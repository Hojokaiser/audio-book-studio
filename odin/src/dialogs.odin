package main

// The system's windows for choosing files.

import "base:runtime"
import "core:c"
import "core:strings"
import "core:sync"
import "kit"
import sdl "vendor:sdl3"

@(private = "file")
Dialog :: struct {
	fn:       proc(paths: []string),
	paths:    [dynamic]string,
	ready:    bool,
	open:     bool,
	lock:     sync.Mutex,
	filter:   [1]sdl.DialogFileFilter,
	start:    cstring,
	failed:   bool,
}
@(private = "file")
d: Dialog
@(private = "file")
dialog_answers: [dynamic]string // given by a test script instead of a window
answer_next :: proc(paths: string) {append(&dialog_answers, paths)}

heap :: proc() -> runtime.Allocator {return runtime.heap_allocator()}

@(private = "file")
answered :: proc "c" (_: rawptr, list: [^]cstring, _: c.int) {
	context = runtime.default_context()
	sync.lock(&d.lock)
	if list == nil do d.failed = true
	else do for i := 0; list[i] != nil; i += 1 do append(&d.paths, strings.clone(string(list[i])))
	d.ready = true
	sync.unlock(&d.lock)
	kit.wake()
}

Way :: enum {
	One,
	Many,
	Folder,
	Save,
}

// name: what the files are; exts: "mp3;ogg" or "" for all; at: folder or file name to start with
choose :: proc(way: Way, name, exts: string, fn: proc(paths: []string), at := "") {
	if d.open do return
	for p in d.paths do delete(p)
	clear(&d.paths)
	d.fn, d.ready, d.open, d.failed = fn, false, true, false
	if len(dialog_answers) > 0 {
		for s in strings.split(dialog_answers[0], "|", context.temp_allocator) do append(&d.paths, strings.clone(s))
		ordered_remove(&dialog_answers, 0)
		d.ready = true
		kit.ui.again = 2
		return
	}
	d.filter[0] = {strings.clone_to_cstring(name), strings.clone_to_cstring(exts != "" ? exts : "*")}
	d.start = at != "" ? strings.clone_to_cstring(at) : nil
	start := d.start
	switch way {
	case .One, .Many: sdl.ShowOpenFileDialog(answered, nil, kit.ui.window, &d.filter[0], 1, start, way == .Many)
	case .Folder: sdl.ShowOpenFolderDialog(answered, nil, kit.ui.window, start, false)
	case .Save: sdl.ShowSaveFileDialog(answered, nil, kit.ui.window, &d.filter[0], 1, start)
	}
}

poll_dialog :: proc() {
	if !d.open do return
	sync.lock(&d.lock)
	ready := d.ready
	sync.unlock(&d.lock)
	if !ready do return
	d.open = false
	delete(d.filter[0].name)
	delete(d.filter[0].pattern)
	delete(d.start)
	d.filter, d.start = {}, nil
	if d.failed do message("Could not open the file window", string(sdl.GetError()))
	else if len(d.paths) > 0 do d.fn(d.paths[:])
}
