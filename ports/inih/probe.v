module main

#flag -linih
#include <ini.h>

struct Parsed {
mut:
	count int
	valid bool = true
}

fn C.ini_parse_string(text &char, handler fn (voidptr, &char, &char, &char) i32, user voidptr) i32

fn record(user voidptr, section &char, key &char, value &char) i32 {
	mut parsed := unsafe { &Parsed(user) }
	valid := unsafe {
		section.vstring() == 'Desktop'
			&& ((key.vstring() == 'Name' && value.vstring() == 'Vinix')
				|| (key.vstring() == 'Enabled' && value.vstring() == 'true'))
	}
	parsed.valid = parsed.valid && valid
	parsed.count++
	return 1
}

fn main() {
	mut parsed := Parsed{}
	assert C.ini_parse_string(c'; comment\n[Desktop]\nName=Vinix\nEnabled=true ; inline\n', record, &parsed) == 0
	assert parsed.valid && parsed.count == 2
	assert C.ini_parse_string(c'[unterminated\n', record, &parsed) == 1
	assert parsed.count == 2
	println('Target inih sections, values, comments and malformed-input rejection passed')
}
