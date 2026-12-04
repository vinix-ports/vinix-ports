module main

import os

fn checked(args []string) string {
	r := os.exec(['vinix-run', './setxkbmap', ...args])
	assert r.exit_code == 0, r.output
	return r.output
}

fn main() {
	assert os.getenv('DISPLAY') != ''
	assert checked(['-version']).contains('1.3.5')
	for layout in ['us', 'de', 'us'] {
		checked(['-layout', layout, '-variant', '', '-option', ''])
		query := checked(['-query'])
		fields := query.split_into_lines().filter(it.starts_with('layout:'))
		assert fields.len == 1 && fields[0].fields() == ['layout:', layout], query
		printed := checked(['-print'])
		assert printed.contains('xkb_keymap') && printed.contains('xkb_symbols'), printed
	}
	println('Real target setxkbmap changed and queried US/German layouts through XKB on the hosted X server')
}
