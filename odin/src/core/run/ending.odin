package run

// Nothing stays behind: threads give back the memory they worked with, and programs started here end with this one.

import "base:runtime"
import "core:os"
import "core:sync"

@(private = "file")
leavers: [dynamic]proc()

// Every part keeps short-lived memory of its own for each thread, and only it can give that back. It registers here when it is loaded.
on_leave :: proc(p: proc()) {
	context.allocator = runtime.heap_allocator()
	append(&leavers, p)
}

// The last thing a thread does. Nothing from context.temp_allocator may be used after it.
leave :: proc() {
	for p in leavers do p()
	runtime.run_thread_local_cleaners()
	runtime.default_temp_allocator_destroy(&runtime.global_default_temp_allocator_data)
}

@(private = "file")
living: [dynamic]os.Process
@(private = "file")
closing: bool
@(private = "file")
lock: sync.Mutex

// Start a program and remember it until ended().
@(private)
launch :: proc(d: os.Process_Desc) -> (p: os.Process, err: os.Error) {
	sync.guard(&lock)
	if closing do return {}, .Not_Exist
	p = os.process_start(d) or_return
	tie(p)
	context.allocator = runtime.heap_allocator()
	append(&living, p)
	return
}

ended :: proc(p: os.Process) {
	sync.guard(&lock)
	for x, i in living do if x.pid == p.pid {
		unordered_remove(&living, i)
		return
	}
}

// Wait for its end.
wait :: proc(p: os.Process, kill := false) -> (code: int) {
	if kill do _ = os.process_kill(p)
	state, _ := os.process_wait(p)
	ended(p)
	return state.exit_code
}

// This program closes: end all others it started, and start no more.
end_all :: proc() {
	sync.guard(&lock)
	closing = true
	for p in living do _ = os.process_kill(p)
}
