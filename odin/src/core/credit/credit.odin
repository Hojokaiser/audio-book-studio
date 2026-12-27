// Who made this app: the words, the page with its QR code, and the coffee link. They come only from credit/credit.txt, whose first
// line is a seal (RSA-4096 with SHA-512) over all the rest. Only the maker's private key can make one; the app has the public half.
package credit

import "core:crypto/rsa"
import "core:encoding/hex"
import "core:encoding/json"

Credit :: struct {
	app, maker, page, coffee: string,
	words, code:              []string, // "Made with", in two rows; the dots of the QR code that leads to the page
}

// Without the files the program can be built, but it does not start.
@(private = "file")
FILE := #load("../../../../credit/credit.txt", string) or_else ""
@(private = "file")
KEY := #load("../../../../credit/credit.key", string) or_else ""

SIGN :: 1024 // hex digits

@(private = "file")
state: enum {New, Changed, Genuine}
@(private = "file")
says: Credit

// Whether the credit is as its maker sealed it.
genuine :: proc() -> bool {
	if state == .New do state = check() ? .Genuine : .Changed
	return state == .Genuine
}

// Empty in a changed copy.
read :: proc() -> Credit {return genuine() ? says : {}}

@(private = "file")
check :: proc() -> bool {
	if len(FILE) < SIGN + 5 || len(KEY) < SIGN || FILE[:3] != "// " || FILE[SIGN + 3] != '\n' do return false
	sign, a := hex.decode(transmute([]u8)FILE[3:][:SIGN], context.temp_allocator)
	n, b := hex.decode(transmute([]u8)KEY[:SIGN], context.temp_allocator)
	if a != nil || b != nil do return false
	body := transmute([]u8)FILE[SIGN + 4:]
	key: rsa.Public_Key
	if !rsa.public_key_set_bytes(&key, n, {1, 0, 1}) || !rsa.verify_pkcs1(&key, .SHA512, body, sign) do return false
	return json.unmarshal(body, &says) == nil && says.page != ""
}
