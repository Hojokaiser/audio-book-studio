package decls

// Lists every top-level declaration of the packages named on the command line, as JSON. split.py builds the parts from it.

import "core:encoding/json"
import "core:fmt"
import "core:odin/ast"
import "core:odin/parser"
import "core:os"
import "core:strings"

Decl :: struct {
	pkg, file, name:       string,
	kind:                  string, // proc, inline (generic procedures and groups), const, var
	private:               string, // "", "package" or "file"
	from, to:              int, // the whole declaration
	type_from, type_to:    int, // procedure: its signature; variable: its type
	init_from, init_to:    int, // variable: its first value
}
Import :: struct {
	pkg, file, name, path: string,
}
Head :: struct {
	pkg, file, name: string,
	to:              int, // end of the package line
}

main :: proc() {
	out: struct {
		decls:   [dynamic]Decl,
		imports: [dynamic]Import,
		files:   [dynamic]Head,
	}
	for dir in os.args[1:] {
		pkg, ok := parser.parse_package_from_path(dir)
		if !ok {
			fmt.eprintln("cannot read", dir)
			os.exit(1)
		}
		for path, f in pkg.files {
			file := path[strings.last_index_any(path, "/\\") + 1:]
			append(&out.files, Head{dir, file, f.pkg_name, f.pkg_decl.end.offset})
			for i in f.imports do append(&out.imports, Import{dir, file, i.name.text, strings.trim(i.relpath.text, "\"")})
			for s in f.decls {
				v, is_value := s.derived.(^ast.Value_Decl)
				if !is_value do continue
				d := Decl{pkg = dir, file = file, from = v.pos.offset, to = v.end.offset}
				for a in v.attributes {
					d.from = min(d.from, a.pos.offset)
					t := f.src[a.pos.offset:a.end.offset]
					if strings.contains(t, "private") do d.private = strings.contains(t, "\"file\"") ? "file" : "package"
				}
				for n, i in v.names {
					id, plain := n.derived.(^ast.Ident)
					if !plain do continue
					x := d
					x.name = id.name
					x.kind = v.is_mutable ? "var" : "const"
					if v.type != nil do x.type_from, x.type_to = v.type.pos.offset, v.type.end.offset
					if i < len(v.values) {
						x.init_from, x.init_to = v.values[i].pos.offset, v.values[i].end.offset
						if !v.is_mutable do #partial switch p in v.values[i].derived {
						case ^ast.Proc_Lit:
							x.kind = p.type.generic ? "inline" : "proc"
							x.type_from, x.type_to = p.type.pos.offset, p.type.end.offset
						case ^ast.Proc_Group: x.kind = "inline"
						}
					}
					append(&out.decls, x)
				}
			}
		}
	}
	data, err := json.marshal(out)
	if err != nil do os.exit(1)
	fmt.println(string(data))
}
