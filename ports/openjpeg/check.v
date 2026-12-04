module main

import os

fn program(name string) string {
	matches := os.walk_ext('build', '').filter(os.base(it) == name && os.is_file(it))
	assert matches.len == 1, 'expected one upstream target executable: ' + name
	return os.abs_path(matches[0])
}

fn checked(name string, args []string) {
	libraries := os.walk_ext('build', '').filter(os.base(it).starts_with('libopenjp2.so') && os.is_file(it))
	assert libraries.len > 0
	result := os.exec(['timeout', '120s', 'vinix-run', '--library-path',
		os.dir(os.abs_path(libraries[0])), program(name), ...args])
	print(result.output)
	assert result.exit_code == 0, 'upstream target failed: ' + name
}

fn rgb_pixels(path string) ![]u8 {
	bytes := os.read_bytes(path)!
	mut offset := 0
	mut header := []string{}
	for header.len < 4 {
		for offset < bytes.len && bytes[offset].is_space() { offset++ }
		if offset < bytes.len && bytes[offset] == `#` {
			for offset < bytes.len && bytes[offset] != `\n` { offset++ }
			continue
		}
		start := offset
		for offset < bytes.len && !bytes[offset].is_space() { offset++ }
		assert offset > start, 'incomplete PPM header'
		header << bytes[start..offset].bytestr()
	}
	assert header == ['P6', '32', '24', '255']
	assert offset < bytes.len && bytes[offset].is_space()
	if bytes[offset] == `\r` && offset + 1 < bytes.len && bytes[offset + 1] == `\n` { offset++ }
	offset++
	assert bytes.len - offset == 32 * 24 * 3
	return bytes[offset..]
}

fn main() {
	for unit in ['testempty1', 'testempty2'] { checked(unit, []) }
	for extension in ['j2k', 'jp2'] {
		path := 'tiles.' + extension
		checked('test_tile_encoder', ['3', '256', '192', '64', '64', '8', '0', path])
		checked('test_tile_decoder', ['0', '0', '256', '192', path])
		checked('j2k_random_tile_access', [path])
	}
	mut image := 'P6\n32 24\n255\n'.bytes()
	for y in 0 .. 24 {
		for x in 0 .. 32 { image << [u8(x * 7), u8(y * 9), u8((x * 3 + y * 5) % 256)] }
	}
	os.write_file_array('roundtrip-input.ppm', image)!
	checked('opj_compress', ['-i', 'roundtrip-input.ppm', '-o', 'roundtrip.jp2', '-n', '3', '-r',
		'1'])
	checked('opj_decompress', ['-i', 'roundtrip.jp2', '-o', 'roundtrip-output.ppm'])
	// Upstream compare_images expects separate PNM files for multiple channels.
	// Compare the complete interleaved RGB payload instead, ignoring PPM comments.
	assert rgb_pixels('roundtrip-input.ppm')! == rgb_pixels('roundtrip-output.ppm')!
	println('OpenJPEG upstream API, tiled J2K/JP2, random tile access and lossless RGB roundtrip passed')
}
