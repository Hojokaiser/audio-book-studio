package start

import "core:fmt"
import "core:os"

stop :: proc(why: string) -> ! {
	fmt.eprintln("Audio Book Studio could not start:", why)
	os.exit(1)
}
