package run

import "core:os"
import win "core:sys/windows"
import "core:time"

// Windows hands every pipe to every program that is started. If the encoder also held our end of its own input,
// it would never see the end of the sound and wait for ever.
@(private)
keep :: proc(f: ^os.File) {
	if f != nil do win.SetHandleInformation(win.HANDLE(os.fd(f)), win.HANDLE_FLAG_INHERIT, 0)
}

@(private)
ERRORS :: os.File_Flags{.Read, .Write, .Create, .Trunc, .Inheritable} // or its messages are lost

@(private)
rest :: proc(f: [2]^os.File, open: [2]bool) {time.sleep(4 * time.Millisecond)} // pipes cannot be waited for here

foreign import kernel32 "system:Kernel32.lib"
@(default_calling_convention = "system")
foreign kernel32 {
	CreateJobObjectW :: proc(security: rawptr, name: win.LPCWSTR) -> win.HANDLE ---
	SetInformationJobObject :: proc(job: win.HANDLE, class: i32, info: rawptr, size: u32) -> win.BOOL ---
	AssignProcessToJobObject :: proc(job, process: win.HANDLE) -> win.BOOL ---
}

@(private = "file")
Limits :: struct { // JOBOBJECT_EXTENDED_LIMIT_INFORMATION
	process_time, job_time:   i64,
	flags:                    u32,
	least, most:              uint,
	processes:                u32,
	affinity:                 uint,
	priority, scheduling:     u32,
	io:                       [6]u64,
	memory:                   [4]uint,
}

@(private = "file")
job: win.HANDLE

// Windows ends the programs in a job when the last holder of the job is gone, even after a crash.
@(private)
tie :: proc(p: os.Process) {
	if job == nil {
		job = CreateJobObjectW(nil, nil)
		l := Limits{flags = 0x2000} // KILL_ON_JOB_CLOSE
		SetInformationJobObject(job, 9, &l, size_of(l))
	}
	AssignProcessToJobObject(job, win.HANDLE(p.handle))
}
