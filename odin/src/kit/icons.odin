package kit

// Small pictures made of lines.

import "core:math"

Icon :: enum {
	None, Plus, Minus, Open, Save, Undo, Redo, Export, Search, List, Sort, Gear, Play, Pause, Back, Forward, Close, Trash, Up, Down,
	Right, Left, Check, Warn, Info, Book, Tag, Flow, Folder, Wave, Cog,
}

draw_icon :: proc(i: Icon, r: Rect, col: Color) {
	at :: proc(r: Rect, x, y: f32) -> Vec {return {r.x + x * r.w, r.y + y * r.h}}
	W := max(1.5, r.w / 9)
	p :: proc(r: Rect, col: Color, w: f32, pts: ..f32) {
		v := make([]Vec, len(pts) / 2, context.temp_allocator)
		for &q, i in v do q = at(r, pts[2 * i], pts[2 * i + 1])
		path(v, col, w)
	}
	arc :: proc(r: Rect, col: Color, w, x, y, rad, from, to: f32) {
		v := make([]Vec, 20, context.temp_allocator)
		for &q, i in v {
			a := (from + (to - from) * f32(i) / 19) * 6.2831853
			q = at(r, x + rad * math.cos(a), y + rad * math.sin(a))
		}
		path(v, col, w)
	}
	switch i {
	case .None:
	case .Plus:
		p(r, col, W, .5, .08, .5, .92)
		p(r, col, W, .08, .5, .92, .5)
	case .Minus: p(r, col, W, .1, .5, .9, .5)
	case .Open, .Folder: p(r, col, W, .05, .85, .05, .15, .38, .15, .5, .3, .95, .3, .95, .85, .05, .85, .05, .7)
	case .Save:
		p(r, col, W, .5, .05, .5, .62)
		p(r, col, W, .25, .4, .5, .65, .75, .4)
		p(r, col, W, .08, .65, .08, .93, .92, .93, .92, .65)
	case .Export:
		p(r, col, W, .5, .65, .5, .08)
		p(r, col, W, .25, .32, .5, .07, .75, .32)
		p(r, col, W, .08, .6, .08, .93, .92, .93, .92, .6)
	case .Undo:
		p(r, col, W, .3, .1, .08, .32, .3, .54)
		p(r, col, W, .1, .32, .62, .32, .82, .4, .92, .58, .84, .78, .62, .88, .3, .88)
	case .Redo:
		p(r, col, W, .7, .1, .92, .32, .7, .54)
		p(r, col, W, .9, .32, .38, .32, .18, .4, .08, .58, .16, .78, .38, .88, .7, .88)
	case .Search:
		arc(r, col, W, .42, .42, .32, 0, 1)
		p(r, col, W, .66, .66, .95, .95)
	case .List:
		for y in ([]f32{.2, .5, .8}) {
			p(r, col, W, .3, y, .95, y)
			dot(at(r, .08, y), r.w * .07, col)
		}
	case .Sort:
		p(r, col, W, .08, .2, .92, .2)
		p(r, col, W, .08, .5, .68, .5)
		p(r, col, W, .08, .8, .42, .8)
	case .Gear:
		p(r, col, W, .05, .28, .95, .28)
		p(r, col, W, .05, .72, .95, .72)
		dot(at(r, .32, .28), r.w * .16, col)
		dot(at(r, .68, .72), r.w * .16, col)
	case .Cog:
		arc(r, col, W, .5, .5, .3, 0, 1)
		arc(r, col, W, .5, .5, .1, 0, 1)
		for k in 0 ..< 8 {
			a := f32(k) * 0.7853982
			p(r, col, W * 1.5, .5 + .32 * math.cos(a), .5 + .32 * math.sin(a), .5 + .46 * math.cos(a), .5 + .46 * math.sin(a))
		}
	case .Play:
		command(ui.atlas)
		a, b, d := vertex(at(r, .2, .08), col, WHITE), vertex(at(r, .92, .5), col, WHITE), vertex(at(r, .2, .92), col, WHITE)
		triangle(a, b, d)
		p(r, col, 1, .2, .08, .92, .5, .2, .92, .2, .08)
	case .Pause:
		box({r.x + r.w * .18, r.y + r.h * .1, r.w * .22, r.h * .8}, col, 1)
		box({r.x + r.w * .6, r.y + r.h * .1, r.w * .22, r.h * .8}, col, 1)
	case .Back:
		p(r, col, W, .5, .15, .15, .5, .5, .85)
		p(r, col, W, .9, .15, .55, .5, .9, .85)
	case .Forward:
		p(r, col, W, .1, .15, .45, .5, .1, .85)
		p(r, col, W, .5, .15, .85, .5, .5, .85)
	case .Close:
		p(r, col, W, .15, .15, .85, .85)
		p(r, col, W, .85, .15, .15, .85)
	case .Trash:
		p(r, col, W, .08, .22, .92, .22)
		p(r, col, W, .36, .2, .4, .06, .6, .06, .64, .2)
		p(r, col, W, .2, .24, .27, .94, .73, .94, .8, .24)
	case .Up: p(r, col, W, .12, .68, .5, .3, .88, .68)
	case .Down: p(r, col, W, .12, .32, .5, .7, .88, .32)
	case .Right: p(r, col, W, .32, .12, .7, .5, .32, .88)
	case .Left: p(r, col, W, .68, .12, .3, .5, .68, .88)
	case .Check: p(r, col, W, .1, .55, .38, .82, .92, .2)
	case .Warn:
		p(r, col, W, .5, .08, .96, .9, .04, .9, .5, .08, .6, .26)
		p(r, col, W, .5, .38, .5, .62)
		dot(at(r, .5, .76), W * .55, col)
	case .Info:
		arc(r, col, W, .5, .5, .45, 0, 1)
		p(r, col, W, .5, .46, .5, .74)
		dot(at(r, .5, .28), W * .6, col)
	case .Book:
		p(r, col, W, .5, .2, .3, .1, .05, .1, .05, .8, .3, .8, .5, .92, .7, .8, .95, .8, .95, .1, .7, .1, .5, .2)
		p(r, col, W, .5, .2, .5, .9)
	case .Tag:
		p(r, col, W, .5, .06, .94, .06, .94, .5, .5, .94, .06, .5, .5, .06, .6, .06)
		dot(at(r, .72, .28), r.w * .08, col)
	case .Flow:
		dot(at(r, .14, .25), r.w * .13, col)
		dot(at(r, .14, .75), r.w * .13, col)
		dot(at(r, .86, .5), r.w * .13, col)
		p(r, col, W, .14, .25, .45, .28, .6, .47, .86, .5)
		p(r, col, W, .14, .75, .45, .72, .6, .53, .86, .5)
	case .Wave:
		for h, k in ([]f32{.25, .6, .95, .45, .7, .25}) do p(r, col, W, .06 + f32(k) * .176, .5 - h / 2, .06 + f32(k) * .176, .5 + h / 2)
	}
}
