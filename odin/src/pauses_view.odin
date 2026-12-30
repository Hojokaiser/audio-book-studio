package main

// Finding chapters inside one file.

import "core/audio"
import "core/model"
import "core:fmt"
import "kit"

@(private = "file")
file: string
@(private = "file")
pause: f64 = 2
@(private = "file")
apart: f64 = 5

find_pauses :: proc(id: string) {
	file = id
	open_modal(draw_pauses)
}

@(private = "file")
draw_pauses :: proc() {
	r, closed := window("Find pauses", 460, 270)
	c := kit.Col{r.x, r.y, r.w}
	kit.heading(&c, "", "Listens to the file and starts a chapter after each long pause.")
	kit.gap(&c, 4)
	kit.row_number(&c, "Pause of at least", "Seconds", &pause, 0.5, 10, 0.5)
	kit.row_number(&c, "Chapters of at least", "Minutes", &apart, 0, 120, 1)
	w := kit.button_width("Find")
	if closed do close_modal(draw_pauses)
	else if kit.button({r.x + r.w - w, r.y + r.h - 32, w, 34}, "Find", style = .Main) {
		close_modal(draw_pauses)
		i := model.file_at(&app.p, file)
		if i < 0 do return
		j := new_job({title = "Finding pauses", n = i, book = file, x = pause, number = max(1000, int(apart * 60000)), work = proc(j: ^Job) {
			f := j.p.files[j.n]
			j.places, j.err = audio.silences(f.path, f.duration, j.x, j.number, progress(j))
		}, done = proc(j: ^Job) {
			if len(j.places) == 0 {
				toast("No pauses that long. Try a shorter pause.")
				return
			}
			push()
			n := 0
			for at in j.places do if model.split(&app.p, j.book, at) != "" do n += 1
			changed()
			toast(fmt.tprintf("%d chapter%s added", n, plural(n)), "Undo", do_undo)
		}})
		context.allocator = job_memory(j)
		j.p = copy_project()
		run_job(j)
	}
}
