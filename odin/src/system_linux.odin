package main

import "core:sys/posix"

// A program that stops early must not take this one with it.
system_start :: proc() {
	posix.signal(.SIGPIPE, auto_cast posix.SIG_IGN)
}
