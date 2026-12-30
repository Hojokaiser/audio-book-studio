#!/usr/bin/env python3
"""Splits the program into parts that can be updated one by one, and builds them.

  split.py linux|windows [--record]     --record: these versions go out to people, so remember what they contain

The sources know nothing about parts: parts.json says which files make up which part. Every part gets a source tree of its own
(build/<system>/tree/<part>) with its files in full. From all other files it gets only what it uses: types and constants as they are,
procedures as variables that the start program fills in when it loads the parts. So a fix inside a procedure changes one part.
If something others use changes its form, those parts change too, and this script notices by itself.

A part whose tree is the same as in the last release keeps its version. Any other gets the next one.
"""
import concurrent.futures as cf, fnmatch, hashlib, json, os, pathlib, re, shutil, subprocess, sys
import memory

ROOT = pathlib.Path(__file__).resolve().parent.parent
NO_PATHS = "-source-code-locations:filename"  # or the folders of this computer would be in every library
BUILD, SRC = ROOT / "build", ROOT / "src"
ODIN = os.environ.get("ODIN") or os.path.realpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../../../../../tools/odin/odin"))
CACHE = pathlib.Path(os.environ.get("XDG_CACHE_HOME") or pathlib.Path.home() / ".cache") / "audio-book-studio-build"
CREDIT = ROOT.parent / "credit"                               # who made this app, see core/credit
INLINE = {("src/kit", "hex"), ("src/core/run", "here")}     # has to be in every part: used before linking / about the part itself
WHOLE = {"src/whole.odin"}                                   # only for the program in one piece


def sdk(*cmd, env=()):
    return ["flatpak", "run", "--user", "--no-documents-portal", f"--filesystem={ROOT}", f"--filesystem={CREDIT}:ro", f"--filesystem={pathlib.Path(ODIN).parent}",
            f"--filesystem={CACHE}", *[f"--env={e}" for e in env], "--command=sh", "org.freedesktop.Sdk//26.08", "-c",
            "export PATH=/usr/lib/sdk/llvm22/bin:$PATH; " + " ".join(map(str, cmd))]


def plain(s):
    """Source text without comments and strings."""
    return re.sub(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\\n])*"|`[^`]*`|\'(?:\\.|[^\'\\\n])+\'',
                  lambda m: " " if m[0][0] == "/" else '""', s, flags=re.S)


def short(s):
    s = re.sub(r'("(?:\\.|[^"\\\n])*"|`[^`]*`)|//[^\n]*|/\*.*?\*/', lambda m: m[1] or " ", s, flags=re.S)
    return hashlib.sha256(" ".join(s.split()).encode()).hexdigest()[:10]


class Source:
    def __init__(self):
        dirs = sorted({str(p.parent.relative_to(ROOT)) for p in SRC.rglob("*.odin")})
        self.dirs = dirs
        d = json.loads(subprocess.run(sdk(f"cd {ROOT} && build/decls", *dirs), capture_output=True, text=True, check=True).stdout)
        self.text = {(f["pkg"], f["file"]): (ROOT / f["pkg"] / f["file"]).read_bytes() for f in d["files"]}
        self.head = {(f["pkg"], f["file"]): f for f in d["files"] if f"{f['pkg']}/{f['file']}" not in WHOLE}
        self.imports, self.shared, self.local = {k: {} for k in self.head}, {}, {}
        for i in d["imports"]:
            k = i["pkg"], i["file"]
            if k in self.head:
                alias = i["name"] or re.split("[/:]", i["path"])[-1]
                where = None if ":" in i["path"] else os.path.normpath(f"{i['pkg']}/{i['path']}")
                self.imports[k][alias] = (where, i)
        for x in d["decls"]:
            k = x["pkg"], x["file"]
            if k not in self.head or x["name"] == "_":
                continue
            t = lambda a, b: self.text[k][x[a]:x[b]].decode()
            x["all"], x["type"], x["init"] = t("from", "to"), t("type_from", "type_to"), t("init_from", "init_to")
            if x["kind"] == "var":
                x["kind"] = "state" if x["type"].startswith("^") or not x["init"] else "table"
            if x["kind"] == "proc" and (x["pkg"], x["name"]) in INLINE:
                x["kind"] = "inline"
            (self.local.setdefault((*k, x["name"]), []) if x["private"] == "file" else self.shared.setdefault((x["pkg"], x["name"]), [])).append(x)

    def names(self, key, text):
        """Every declaration a piece of a file mentions."""
        text, out = plain(text), []
        for m in re.finditer(r"(?:(?<=\.\.)|(?<![\w.]))([A-Za-z_]\w*)(?:\s*\.\s*([A-Za-z_]\w*))?", text):
            a, b = m[1], m[2]
            if a in self.imports[key]:
                where = self.imports[key][a][0]
                if where and b:
                    out += self.shared.get((where, b), [])
            else:
                out += self.local.get((*key, a)) or self.shared.get((key[0], a), [])
        return out


def form(x):
    """What others rely on."""
    return {"proc": x["type"], "state": x["type"]}.get(x["kind"], x["all"])


def label(x):
    return ("main" if x["pkg"] == "src" else x["pkg"].split("/")[-1]) + "." + x["name"]


def tree(s, system, ident, own):
    """Write the source tree of one part. Returns what it gives and uses."""
    out = BUILD / system / "tree" / ident
    files, need, todo = {}, {}, []
    for k in own:
        files[f"{k[0]}/{k[1]}"] = s.text[k]
        todo += s.names(k, s.text[k].decode())
    while todo:
        x = todo.pop()
        k = x["pkg"], x["file"]
        if k in own or (*k, x["name"]) in need:
            continue
        need[(*k, x["name"])] = x
        todo += s.names(k, form(x))
    split = {k[0] for k in own}
    takes, gives = {}, {}
    for k in s.head:
        mine = sorted((x for x in need.values() if (x["pkg"], x["file"]) == k), key=lambda x: x["from"])
        if not mine:
            continue
        body = ""
        for x in mine:
            if x["kind"] == "proc":
                body += f"{x['name']}: {x['type']}\n"
            elif x["kind"] == "state":
                if not x["type"].startswith("^"):
                    sys.exit(f"error: {ident} shares {x['name']} of {k[1]}: a shared variable has to be a pointer")
                body += f"{x['name']}: {x['type']}\n"
            else:
                body += x["all"] + "\n"
            if x["kind"] in ("proc", "state"):
                if x["private"] == "file":
                    sys.exit(f"error: {ident} needs {x['name']}, which is private in {k[1]}")
                takes.setdefault(k[0], {})[x["name"]] = 1
        seen = plain(body)
        use = "".join(f"import {i['name']} \"{i['path']}\"\n" for a, (_, i) in sorted(s.imports[k].items()) if re.search(rf"(?:(?<=\.\.)|(?<![\w.])){a}\s*\.", seen))
        files[f"{k[0]}/{k[1]}"] = (s.text[k][:s.head[k]["to"]].decode() + "\n" + use + "\n" + body).encode()
    offer = {}
    for (pkg, name), xs in s.shared.items():
        for x in xs:
            if (pkg, x["file"]) in own:
                gives[label(x)] = short(form(x))
                if x["kind"] in ("proc", "state"):
                    if x["kind"] == "proc" or x["type"].startswith("^"):
                        offer.setdefault(pkg, {})[name] = 1
    # every package that is there, or imported by a file of this part, gets the code that connects it
    pkgs = {f.rsplit("/", 1)[0] for f in files} | {w for k in own for w, _ in s.imports[k].values() if w} | {"src"}
    pkgname = {k[0]: h["name"] for k, h in s.head.items()}
    for p in sorted(pkgs):
        tag = "main" if p == "src" else p.split("/")[-1]
        t = "".join(f'\tif at = get("{tag}.{n}"); at == nil do return "{tag}.{n}"\n\t{n} = auto_cast at\n' for n in sorted(takes.get(p, {})))
        g = "".join(f'\tgive("{tag}.{n}", rawptr({n}))\n' for n in sorted(offer.get(p, {})))
        files[f"{p}/zz_connect.odin"] = (f"package {pkgname[p]}\n\n// Made by tools/split.py\n\nzz_take :: proc(get: proc(name: string) -> rawptr) -> string {{\n"
                                        f"\tat: rawptr\n{t}\t_ = at\n\treturn \"\"\n}}\n\nzz_give :: proc(give: proc(name: string, at: rawptr)) {{\n{g}}}\n").encode()
    rest = [p for p in sorted(pkgs) if p != "src"]
    files["src/zz_part.odin"] = ("package main\n\n// Made by tools/split.py\n\nimport \"base:runtime\"\n" + "".join(f'import zz_{i} "{os.path.relpath(p, "src")}"\n' for i, p in enumerate(rest)) + '''
@(export)
part_begin :: proc "c" () {
	context = runtime.default_context()
	when ODIN_BUILD_MODE == .Object do runtime._startup_runtime() // a Windows library made from an object file does not do it itself
}

@(export)
part_give :: proc(give: proc(name: string, at: rawptr)) {
	zz_give(give)
''' + "".join(f"\tzz_{i}.zz_give(give)\n" for i in range(len(rest))) + '''}

// The short-lived memory this part has for the thread that ends now.
part_leave :: proc() {
	runtime.run_thread_local_cleaners()
	runtime.default_temp_allocator_destroy(&runtime.global_default_temp_allocator_data)
}

@(export)
part_take :: proc(get: proc(name: string) -> rawptr) -> string {
	if on := get("run.on_leave"); on != nil do (proc(p: proc()))(on)(part_leave)
	if s := zz_take(get); s != "" do return s
''' + "".join(f'\tif s := zz_{i}.zz_take(get); s != "" do return s\n' for i in range(len(rest))) + '''	return ""
}

main :: proc() {}
''').encode()
    if out.exists():
        shutil.rmtree(out)
    h = hashlib.sha256()
    for name in sorted(files):
        p = out / name
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(files[name])
        h.update(name.encode() + b"\0" + files[name] + b"\0")
    (out / "assets").symlink_to(os.path.relpath(ROOT / "assets", out))   # relative, so the project can be moved
    link = BUILD / system / "tree/credit"
    if not link.is_symlink():
        link.symlink_to(os.path.relpath(CREDIT, link.parent))
    if any(b"/credit/credit.txt" in s.text[k] for k in own):
        for a in ("credit.txt", "credit.key"):
            h.update((CREDIT / a).read_bytes() if (CREDIT / a).exists() else b"")
    if any(b"/assets/" in files[f"{k[0]}/{k[1]}"] for k in own):
        for a in sorted((ROOT / "assets").iterdir()):
            h.update(a.read_bytes())
    uses = {label(x): short(form(x)) for x in need.values() if x["private"] != "file" and x["kind"] != "inline"}
    return h.hexdigest(), gives, uses


def following(v):
    a = v.split(".")
    return ".".join(a[:-1] + [str(int(a[-1]) + 1)])


def compile_part(system, ident, key):
    out = BUILD / system / "parts" / ident
    lib = out / (ident + (".dll" if system == "windows" else ".so"))
    mark, key = BUILD / system / "keys" / ident, key + NO_PATHS
    if lib.exists() and mark.exists() and mark.read_text() == key:
        return False
    if out.exists():
        shutil.rmtree(out)
    out.mkdir(parents=True)
    src = BUILD / system / "tree" / ident / "src"
    if system == "linux":
        cmd = sdk(ODIN, "build", src, "-build-mode:dll", f"-out:{lib}", "-o:speed", NO_PATHS, "-thread-count:2", '"-extra-linker-flags:-s -Wl,-Bsymbolic"')
        r = subprocess.run(cmd, capture_output=True, text=True)
    else:
        r = subprocess.run([ROOT / "build-windows.sh", "part", src, lib], capture_output=True, text=True)
    if r.returncode or not lib.exists():
        shutil.rmtree(out)
        raise RuntimeError(f"{ident}: {(r.stdout + r.stderr)[-3000:]}")
    mark.parent.mkdir(exist_ok=True)
    mark.write_text(key)
    return True


def compile_start(system, compiler):
    h = hashlib.sha256((compiler + NO_PATHS).encode())
    for p in [*sorted((ROOT / "start").glob("*.odin")), *sorted((SRC / "core/parts").glob("*.odin")), *sorted((SRC / "core/run").glob("*.odin"))]:
        h.update(p.read_bytes())
    out, mark = BUILD / system / ("AudioBookStudio.exe" if system == "windows" else "audio-book-studio"), BUILD / system / "keys/start"
    if out.exists() and mark.exists() and mark.read_text() == h.hexdigest():
        return False
    cmd = [ROOT / "build-windows.sh", "start", out] if system == "windows" else sdk(ODIN, "build", ROOT / "start", f"-out:{out}", "-o:speed", NO_PATHS, "-extra-linker-flags:-s")
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode or not out.exists():
        raise RuntimeError(f"start: {(r.stdout + r.stderr)[-3000:]}")
    mark.parent.mkdir(exist_ok=True)
    mark.write_text(h.hexdigest())
    return True


def main():
    system, record = sys.argv[1], "--record" in sys.argv
    BUILD.mkdir(exist_ok=True)
    tool = BUILD / "decls"
    if not tool.exists() or tool.stat().st_mtime < (ROOT / "tools/decls/decls.odin").stat().st_mtime:
        subprocess.run(sdk(ODIN, "build", ROOT / "tools/decls", f"-out:{tool}"), check=True)
    s = Source()
    parts, left = json.loads((ROOT / "parts.json").read_text()), set(s.head)
    own = {}
    for ident, (_, _, pats) in parts.items():
        own[ident] = {k for k in left for p in pats if fnmatch.fnmatch(f"{k[0]}/{k[1]}", f"src/{p}.odin")}
        left -= own[ident]
    if left:
        sys.exit(f"error: in no part: {left}")
    old = memory.read()
    compiler = subprocess.run(sdk(ODIN, "version"), capture_output=True, text=True).stdout.strip()
    info = {}
    for ident, (name, about, _) in parts.items():
        content, gives, uses = tree(s, system, ident, own[ident])
        content = hashlib.sha256((content + compiler).encode()).hexdigest()
        was = old.get(ident)
        version = "1.0" if not was else was["version"] if was["content"] == content else following(was["version"])
        info[ident] = {"id": ident, "name": name, "about": about, "version": version, "system": system, "gives": gives, "uses": uses, "content": content}
    # what the parts use of each other has to be there, in the same form
    every = {k: v for i in info.values() for k, v in i["gives"].items()}
    for i in info.values():
        for k, v in i["uses"].items():
            if every.get(k) != v:
                sys.exit(f"error: {i['id']} uses {k}, which no part gives")
    if system == "windows":
        subprocess.run([ROOT / "build-windows.sh", "prepare"], check=True)
    with cf.ThreadPoolExecutor(int(os.environ.get("JOBS", 4))) as pool:
        jobs = {pool.submit(compile_part, system, i, x["content"]): i for i, x in info.items()}
        jobs[pool.submit(compile_start, system, compiler)] = "start"
        made, bad = [], []
        for j in cf.as_completed(jobs):
            try:
                if j.result():
                    made.append(jobs[j])
            except RuntimeError as e:
                bad.append(str(e))
    if bad:
        sys.exit("\n\n".join(bad))
    for i, x in info.items():
        (BUILD / system / "parts" / i / "part.json").write_text(json.dumps({k: v for k, v in x.items() if k != "content"}))
    for d in (BUILD / system / "parts").iterdir():
        if d.name not in info:
            shutil.rmtree(d)
    changed = [i for i in info if i in old and old[i]["version"] != info[i]["version"]]
    if record:
        with memory.change() as known:
            known.update({i: {"version": x["version"], "content": x["content"]} for i, x in info.items()})
    print(f"{system}: {len(info)} parts, {len(made)} compiled" + (f"; new versions: {', '.join(changed)}" if changed else ""))


main()
