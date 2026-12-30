package main

// The bar at the bottom that plays a file, to find where a chapter starts. FFmpeg decodes, SDL plays.

import "core/audio"
import "core/model"
import "core/run"
import "core:c"
import "core:fmt"
import "core:os"
import "core:strings"
import "core:sync"
import "core:thread"
import "core:time"
import "kit"
import sdl "vendor:sdl3"

PLAY_RATE :: 48000
PLAYER_H :: 56

Player :: struct {
	file:            string, // id
	path, name:      string,
	duration, from:  int,
	stream:          ^sdl.AudioStream,
	thread:          ^thread.Thread,
	process:         os.Process,
	pipe:            ^os.File,
	stop, ended:     bool,
	sent:            int, // bytes
	paused, dragged: bool,
	at:              f32,
}
@(private = "file")
the_player: Player
player: ^Player = &the_player

play :: proc(f: model.File, ms := 0) {
	player_stop()
	if player.stream == nil {
		spec := sdl.AudioSpec{.S16LE, 2, PLAY_RATE}
		player.stream = sdl.OpenAudioDeviceStream(sdl.AUDIO_DEVICE_DEFAULT_PLAYBACK, &spec, nil, nil)
		if player.stream == nil {
			message("Could not play this file", fmt.tprintf("No sound output was found (%s).", sdl.GetError()))
			return
		}
	}
	player.file, player.path, player.name = strings.clone(f.id), strings.clone(f.path), model.file_name(f.path)
	player.duration, player.paused = f.duration, false
	play_from(ms)
}

@(private = "file")
play_from :: proc(ms: int) {
	p := player
	halt()
	p.from, p.sent, p.stop, p.ended = clamp(ms, 0, max(0, p.duration - 200)), 0, false, false
	cmd: [dynamic]string
	{
		context.allocator = context.temp_allocator
		cmd = audio.ff("-ss", fmt.tprintf("%.3f", f64(p.from) / 1000), "-i", audio.local(p.path), "-map", "0:a:0", "-ac", "2", "-ar", fmt.tprint(PLAY_RATE), "-f", "s16le", "pipe:1")
	}
	r: ^os.File
	err: os.Error
	p.process, r, err = run.reading(cmd[:])
	if err != nil {
		player_stop()
		message("Could not play this file", "FFmpeg could not be started.")
		return
	}
	p.pipe = r
	p.thread = thread.create_and_start_with_data(p, proc(d: rawptr) {
		defer run.leave()
		p := (^Player)(d)
		buf: [19200]u8 // a tenth of a second
		for !sync.atomic_load(&p.stop) {
			if sdl.GetAudioStreamQueued(p.stream) > PLAY_RATE * 4 {
				time.sleep(20 * time.Millisecond)
				continue
			}
			n, e := os.read(p.pipe, buf[:])
			if n > 0 {
				_ = sdl.PutAudioStreamData(p.stream, &buf, c.int(n))
				sync.atomic_add(&p.sent, n)
			}
			if e != nil || n <= 0 do break
		}
		_ = sdl.FlushAudioStream(p.stream)
		sync.atomic_store(&p.ended, true)
	}, run.here())
	if !p.paused do _ = sdl.ResumeAudioStreamDevice(p.stream)
}

@(private = "file")
halt :: proc() {
	p := player
	if p.thread != nil {
		sync.atomic_store(&p.stop, true)
		_ = os.process_kill(p.process)
		thread.join(p.thread)
		thread.destroy(p.thread)
		_ = run.wait(p.process)
		os.close(p.pipe)
		p.thread = nil
	}
	if p.stream != nil {
		_ = sdl.PauseAudioStreamDevice(p.stream)
		_ = sdl.ClearAudioStream(p.stream)
	}
}

player_stop :: proc() {
	halt()
	p := player
	if p.stream != nil do sdl.DestroyAudioStream(p.stream) // lets go of the loudspeaker
	delete(p.file)
	delete(p.path)
	delete(p.name)
	p.stream, p.file, p.path, p.name = nil, "", "", ""
}

playing :: proc() -> bool {return player.file != "" && !player.paused}

player_now :: proc() -> int {
	p := player
	left := p.stream != nil ? int(sdl.GetAudioStreamQueued(p.stream)) : 0
	return clamp(p.from + max(0, sync.atomic_load(&p.sent) - left) * 1000 / (PLAY_RATE * 4), 0, p.duration)
}

play_pause :: proc() {
	p := player
	if p.file == "" do return
	if !p.paused && sync.atomic_load(&p.ended) && sdl.GetAudioStreamQueued(p.stream) == 0 {
		play_from(0) // once more from the start
		return
	}
	p.paused = !p.paused
	if p.paused do _ = sdl.PauseAudioStreamDevice(p.stream)
	else do _ = sdl.ResumeAudioStreamDevice(p.stream)
}

draw_player :: proc(r: kit.Rect) {
	p := player
	kit.box(r, kit.PANEL)
	kit.box({r.x, r.y, r.w, 1}, kit.EDGE)
	over := sync.atomic_load(&p.ended) && sdl.GetAudioStreamQueued(p.stream) == 0
	x, y := r.x + 12, r.y + 11
	if kit.button({x, y, 34, 34}, "", p.paused || over ? .Play : .Pause, .Main, "Play or pause (Space)") do play_pause()
	now := player_now()
	if kit.button({x + 40, y, 34, 34}, "", .Back, .Flat, "Back 5 seconds") do play_from(now - 5000)
	if kit.button({x + 76, y, 34, 34}, "", .Forward, .Flat, "Forward 15 seconds") do play_from(now + 15000)
	kit.text(p.name, x + 122, r.y + r.h / 2, kit.FG, 13, w = 170)
	w := kit.button_width("Start chapter here", .Plus)
	right := r.x + r.w - 12
	if kit.button({right - 34, y, 34, 34}, "", .Close, .Flat, "Close player") {
		player_stop()
		return
	}
	if kit.button({right - 42 - w, y, w, 34}, "Start chapter here", .Plus, tip = "Start a new chapter at this position") do split_at(p.file, now)
	time_x := right - 52 - w - 150
	bar := kit.Rect{x + 302, r.y + r.h / 2 - 12, time_x - x - 316, 24}
	at := p.dragged ? p.at : f32(now) / f32(max(1, p.duration))
	v, moving, done := kit.slider(bar, at)
	p.dragged = moving && !done
	if moving {
		p.at = v
		if done do play_from(int(f64(v) * f64(p.duration)))
	}
	kit.text(fmt.tprintf("%s / %s", model.clock(moving ? int(f64(v) * f64(p.duration)) : now, true), model.clock(p.duration)), time_x, r.y + r.h / 2, kit.DIM, 12.5, w = 150, align = .Right)
}
