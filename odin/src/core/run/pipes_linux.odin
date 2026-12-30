package run

import "core:os"
import "core:sys/linux"

@(private)
keep :: proc(f: ^os.File) {} // Linux hands on only what is asked for

@(private)
ERRORS :: os.File_Flags{.Read, .Write, .Create, .Trunc}

// Sleep until one of these has something to read.
@(private)
rest :: proc(f: [2]^os.File, open: [2]bool) {
	fds: [2]linux.Poll_Fd
	for x, i in f do fds[i] = {fd = open[i] ? linux.Fd(os.fd(x)) : -1, events = {.IN}}
	_, _ = linux.poll(fds[:], 1000)
}

@(private)
tie :: proc(p: os.Process) {}
