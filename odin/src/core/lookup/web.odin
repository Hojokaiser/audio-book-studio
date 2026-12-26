// Looks a book up online: title, author, reader, cover and chapters.
//
// Audible's public catalogue has the chapters of each edition with their lengths, LibriVox those of its free
// recordings, MusicBrainz the tracks of many more, and Open Library the chapter names printed in the book, for
// editions that only say "Chapter 1".
// Only the words typed into the search are sent. A project never holds anything but plain text and a picture.
package lookup

// Secure connections and cleaning up what comes back.

import "../run"
import "../tags"
import "core:encoding/entity"
import "core:encoding/json"
import "core:fmt"
import "core:strconv"
import "core:strings"

MOST :: "20000000" // bytes in one answer

Err :: string
NOT_FOUND :: "answered with error 404"
NO_CONNECTION :: "no connection"
STRANGE :: "gave an answer this app does not understand"

Recorded :: struct {
	has, text: string, // text "404" or "-" (no connection) are errors
}
@(private = "file")
recorded: []Recorded // answers for the tests, used instead of the internet
use_recorded :: proc(r: []Recorded) {recorded = r}

Query :: struct {
	name, value: string,
}

address :: proc(url: string, query: ..Query) -> string {
	b := strings.builder_make()
	strings.write_string(&b, url)
	esc :: proc(b: ^strings.Builder, s: string) {
		for i in 0 ..< len(s) {
			switch c := s[i]; c {
			case 'a' ..= 'z', 'A' ..= 'Z', '0' ..= '9', '-', '_', '.', '~': strings.write_byte(b, c)
			case: fmt.sbprintf(b, "%%%02X", c)
			}
		}
	}
	for q, i in query {
		strings.write_byte(&b, i == 0 ? '?' : '&')
		esc(&b, q.name)
		strings.write_byte(&b, '=')
		esc(&b, q.value)
	}
	return strings.to_string(b)
}

get :: proc(url: string) -> (data: string, err: Err) {
	if recorded != nil {
		for r in recorded do if strings.contains(url, r.has) {
			switch r.text {
			case "404": return "", NOT_FOUND
			case "-": return "", NO_CONNECTION
			}
			return r.text, ""
		}
		return "", NO_CONNECTION
	}
	out, _, code, bad := run.capture({"curl", "-sS", "-L", "--globoff", "--proto", "=https", "--proto-redir", "=https", "--max-time", "20",
		"--max-filesize", MOST, "-A", "AudioBookStudio/2.0", "-w", "\n%{http_code}", "--", url})
	if bad != "" do return "", "needs the program curl, which was not found"
	if code == 63 do return "", STRANGE
	if code != 0 do return "", NO_CONNECTION
	i := strings.last_index_byte(out, '\n')
	if i < 0 do return "", STRANGE
	if out[i + 1:] != "200" do return "", fmt.aprintf("answered with error %s", out[i + 1:])
	return out[:i], ""
}

fetch :: proc(url: string, query: ..Query) -> (v: json.Value, err: Err) {
	d: string
	d, err = get(address(url, ..query))
	if err != "" do return
	bad: json.Error
	v, bad = json.parse_string(d)
	return v, bad == nil ? "" : STRANGE
}

obj :: proc(v: json.Value) -> json.Object {o, _ := v.(json.Object); return o}
arr :: proc(v: json.Value) -> json.Array {a, _ := v.(json.Array); return a}
str :: proc(v: json.Value) -> string {
	#partial switch x in v {
	case json.String: return x
	case json.Float: return fmt.aprintf("%v", x)
	case json.Integer: return fmt.aprintf("%v", x)
	}
	return ""
}
num :: proc(v: json.Value) -> int {
	#partial switch x in v {
	case json.String:
		n, _ := strconv.parse_f64(x)
		return int(n)
	case json.Float: return int(x)
	case json.Integer: return int(x)
	}
	return 0
}

// HTML to plain text with paragraphs.
text :: proc(s: string) -> string {
	b := strings.builder_make(context.temp_allocator)
	for i := 0; i < len(s); {
		if s[i] == '<' {
			if n := strings.index_byte(s[i:], '>'); n > 1 {
				t := strings.to_lower(strings.trim(s[i + 1:][:n - 1], " /"), context.temp_allocator)
				if t == "br" do strings.write_byte(&b, '\n')
				if t == "p" && s[i + 1] == '/' do strings.write_string(&b, "\n\n")
				i += n + 1
				continue
			}
		}
		if s[i] == '&' {
			if n := strings.index_byte(s[i:], ';'); n > 1 && n < 12 {
				name := s[i + 1:][:n - 1]
				if name[0] == '#' {
					hex := len(name) > 1 && (name[1] == 'x' || name[1] == 'X')
					v, ok := strconv.parse_int(name[hex ? 2 : 1:], hex ? 16 : 10)
					if ok && v > 0 && v < 0x110000 {
						strings.write_rune(&b, rune(v))
						i += n + 1
						continue
					}
				} else if r, k, ok := entity.named_xml_entity_to_rune(name); ok {
					for x in r[:k] do strings.write_rune(&b, x)
					i += n + 1
					continue
				}
			}
		}
		if s[i] != '\r' do strings.write_byte(&b, s[i])
		i += 1
	}
	out := strings.builder_make()
	blanks := 0
	for l in strings.split_lines(strings.to_string(b), context.temp_allocator) {
		w := strings.join(strings.fields(l, context.temp_allocator), " ", context.temp_allocator)
		if w == "" {
			blanks += 1
			continue
		}
		if strings.builder_len(out) > 0 do strings.write_string(&out, blanks > 0 ? "\n\n" : "\n")
		strings.write_string(&out, w)
		blanks = 0
	}
	return strings.to_string(out)
}

line :: proc(s: string) -> string {
	return strings.join(strings.fields(text(s), context.temp_allocator), " ")
}

// Without the translators and others that Audible lists as "Name - translator".
people :: proc(list: json.Array) -> string {
	all, some := make([dynamic]string), make([dynamic]string)
	for a in list {
		n := line(str(obj(a)["name"]))
		append(&all, n)
		if !strings.contains(n, " - ") && !strings.contains(n, " – ") && !strings.contains(n, " — ") do append(&some, n)
	}
	return strings.join(len(some) > 0 ? some[:] : all[:], ", ")
}

// A cover, or nothing if it is neither JPEG nor PNG.
picture :: proc(url: string) -> []u8 {
	if !strings.has_prefix(url, "https://") do return nil
	d, err := get(url)
	b := transmute([]u8)d
	return err == "" && tags.picture_kind(b) != "" ? b : nil
}
