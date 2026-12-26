package main

// The program in one piece, for trying things out. What people get is put together by start/start.odin.

import "core:os"

main :: proc() {run_app(os.args[1:], "dev")}
