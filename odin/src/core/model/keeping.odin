package model

// Memory of a project. Undo makes a new one from text each time, and the old one goes away as a whole. Its texts are not
// part of that: they are kept once each, because a selected card or an open window may still name them.

import "base:intrinsics"
import "base:runtime"
import "core:strings"

@(private = "file")
known: map[string]string

// The one copy of this text that stays. Only for the main thread.
kept :: proc(s: string) -> string {
	if s == "" do return ""
	if k, ok := known[s]; ok do return k
	context.allocator = runtime.heap_allocator()
	if known == nil do known = make(map[string]string)
	k := strings.clone(s)
	known[k] = k
	return k
}

// A new text in one of these has to be kept below too.
#assert(intrinsics.type_struct_field_count(Project) == 8 && intrinsics.type_struct_field_count(File) == 14)
#assert(intrinsics.type_struct_field_count(Book) == 7 && intrinsics.type_struct_field_count(Out) == 8)

// Keep all texts of a project.
keep :: proc(p: ^Project) {
	one :: proc(s: ^string) {s^ = kept(s^)}
	all :: proc(t: ^Tags) {
		n := make(Tags)
		for k, v in t do n[kept(k)] = kept(v)
		t^ = n
	}
	settings :: proc(o: ^Out) {
		one(&o.format)
		one(&o.names)
		one(&o.encoder)
		one(&o.preset)
	}
	all(&p.tags)
	for &m in p.more do m = {kept(m.name), kept(m.value)}
	one(&p.cover)
	settings(&p.out)
	for &b in p.books {
		one(&b.id)
		one(&b.name)
		all(&b.tags)
		for &m in b.more do m = {kept(m.name), kept(m.value)}
		one(&b.cover)
		settings(&b.out)
	}
	for &f in p.files {
		for s in ([]^string{&f.id, &f.path, &f.codec, &f.profile, &f.cover, &f.book}) do one(s)
		all(&f.tags)
		for &m in f.marks do one(&m.name)
		for &a in f.parts {
			one(&a.id)
			one(&a.chapter)
		}
	}
	for &c in p.chapters {
		one(&c.id)
		one(&c.name)
	}
}
