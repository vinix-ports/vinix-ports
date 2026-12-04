module main

import os

fn tool(name string, args []string) string {
	r := os.exec(['timeout', '60s', 'vinix-run', '--library-path', 'build/libdjvu/.libs',
		'build/tools/.libs/' + name, ...args])
	print(r.output)
	assert r.exit_code == 0, 'DjVu tool failed: ' + name
	return r.output
}

fn main() {
	pattern := [u8(0x81), 0x42, 0x24, 0x18, 0x18, 0x24, 0x42, 0x81]
	os.write_file_array('input.pbm', 'P4\n8 8\n'.bytes())!
	mut input := os.open_append('input.pbm')!
	input.write(pattern)!
	input.close()
	tool('cjb2', ['-lossless', 'input.pbm', 'image.djvu'])
	encoded := os.read_bytes('image.djvu')!
	assert encoded.len > 16 && encoded[..8].bytestr() == 'AT&TFORM'
	assert tool('djvused', ['image.djvu', '-e', 'n']).trim_space() == '1'
	tool('ddjvu', ['-format=pbm', '-page=1', 'image.djvu', 'output.pbm'])
	decoded := os.read_bytes('output.pbm')!
	mut cursor := 0
	for expected in ['P4', '8', '8'] {
		for cursor < decoded.len {
			if decoded[cursor] == `#` {
				for cursor < decoded.len && decoded[cursor] != `\n` { cursor++ }
			} else if decoded[cursor].is_space() {
				cursor++
			} else {
				break
			}
		}
		start := cursor
		for cursor < decoded.len && !decoded[cursor].is_space() { cursor++ }
		assert decoded[start..cursor].bytestr() == expected, 'wrong PBM header or dimensions'
	}
	assert cursor < decoded.len && decoded[cursor].is_space()
	if decoded[cursor] == `\r` && cursor + 1 < decoded.len && decoded[cursor + 1] == `\n` {
		cursor += 2
	} else {
		cursor++
	}
	assert decoded[cursor..] == pattern, 'lossless DjVu decode changed the image pixels'
	println('DJVU LOSSLESS IMAGE PIXELS AND PAGE COUNT PASS')
}
