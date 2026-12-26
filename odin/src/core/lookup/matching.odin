package lookup

// How well do the chapters found fit the user's files? Compares their lengths one by one.

import "../model"
import "core:slice"

// Is this the same chapter? Rips and shops differ by a few seconds.
near :: proc(a, b: int) -> bool {
	return a > 0 && b > 0 && abs(a - b) <= max(8000, max(a, b) / 25)
}

lengths :: proc(marks: []model.Mark, total: int, allocator := context.allocator) -> []int {
	out := make([]int, len(marks), allocator)
	for m, i in marks do out[i] = max(0, (i + 1 < len(marks) ? marks[i + 1].start : total) - m.start)
	return out
}

// Which found chapter belongs to each of mine (-1: none), keeping the order. What is left over, such as credits
// only one side has, is skipped where that makes the rest fit best.
align :: proc(mine, found: []int, allocator := context.allocator) -> []int {
	n, m := len(mine), len(found)
	out := make([]int, n, allocator)
	for &x in out do x = -1
	if n == 0 || m == 0 do return out
	w := m + 1
	cost := make([]int, (n + 1) * w, context.temp_allocator)
	for i in 0 ..= n do for j in 0 ..= m {
		if i == 0 && j == 0 do continue
		c := max(int)
		if i > 0 do c = min(c, cost[(i - 1) * w + j] + mine[i - 1] / 2)
		if j > 0 do c = min(c, cost[i * w + j - 1] + found[j - 1] / 2)
		if i > 0 && j > 0 do c = min(c, cost[(i - 1) * w + j - 1] + abs(mine[i - 1] - found[j - 1]))
		cost[i * w + j] = c
	}
	for i, j := n, m; i > 0 && j > 0; {
		c := cost[i * w + j]
		if c == cost[(i - 1) * w + j - 1] + abs(mine[i - 1] - found[j - 1]) {
			i, j = i - 1, j - 1
			out[i] = j
		} else if c == cost[(i - 1) * w + j] + mine[i - 1] / 2 do i -= 1
		else do j -= 1
	}
	return out
}

// How much of my sound has a chapter of the same length, in percent.
agree :: proc(mine, found, pairs: []int) -> int {
	good, all := 0, 0
	for n, i in mine {
		all += n
		if i < len(pairs) && pairs[i] >= 0 && pairs[i] < len(found) && near(n, found[pairs[i]]) do good += n
	}
	return all > 0 ? int(f64(good) * 100 / f64(all) + 0.5) : 0
}

// The same for whole recordings: a different length is a different reading.
alike_length :: proc(a, b: int) -> int {
	if a <= 0 || b <= 0 do return 0
	return clamp(100 - int(f64(abs(a - b)) * 500 / f64(max(a, b)) + 0.5), 0, 100)
}

// The order to begin with: one after the other, unless the lengths say something better.
// Mine come first; found chapters nobody took follow at the end, without credits.
arrange :: proc(mine: []int, marks: []model.Mark, found: []int, timed: bool, allocator := context.allocator) -> [dynamic]int {
	out := make([dynamic]int, allocator)
	plain := make([]int, max(len(mine), len(marks)), context.temp_allocator)
	for &x, i in plain do x = i < len(marks) ? i : -1
	if len(marks) > len(mine) { // credits are the first to go
		bare := make([dynamic]int, context.temp_allocator)
		for m, i in marks do if !is_credits(m.name) do append(&bare, i)
		if len(bare) >= len(mine) do plain = bare[:]
	}
	if timed {
		best := align(mine, found, context.temp_allocator)
		if agree(mine, found, best) > agree(mine, found, plain) {
			append(&out, ..best)
			for m, i in marks do if !slice.contains(best, i) && !is_credits(m.name) do append(&out, i)
			return out
		}
	}
	append(&out, ..plain)
	return out
}
