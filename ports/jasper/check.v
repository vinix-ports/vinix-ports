module main

import os

fn checked(program string, args []string) string {
	mut process := os.new_process('timeout')
	process.set_args(['120s', 'vinix-run', '--library-path', 'build/src/libjasper',
		'build/src/app/' + program, ...args])
	process.set_redirect_stdio()
	process.run()
	stdout := process.stdout_slurp()
	stderr := process.stderr_slurp()
	process.wait()
	defer { process.close() }
	print(stdout)
	eprint(stderr)
	assert process.code == 0
	return stdout
}

fn main() {
	for args in [['alloc'], ['string'], ['test', '331']] {
		checked('test_1', ['--memory-limit', '67108864', ...args])
	}
	checked('test_2', [])
	// An asymmetric RGB image checks actual lossless JPEG 2000 encoding and decoding.
	mut image := 'P6\n32 24\n255\n'.bytes()
	for y in 0 .. 24 {
		for x in 0 .. 32 { image << [u8(x * 7), u8(y * 9), u8((x * 3 + y * 5) % 256)] }
	}
	os.write_file_array('roundtrip-input.ppm', image)!
	checked('jasper', ['--input', 'roundtrip-input.ppm', '--output', 'roundtrip.jp2', '--output-format', 'jp2'])
	checked('jasper', ['--input', 'roundtrip.jp2', '--output', 'roundtrip-output.ppm', '--output-format', 'pnm'])
	info := checked('imginfo', ['-f', 'roundtrip.jp2'])
	assert info.contains('jp2') && info.contains('32') && info.contains('24')
	comparison := checked('imgcmp', ['-f', 'roundtrip-input.ppm', '-F', 'roundtrip-output.ppm', '-m', 'rmse'])
	values := comparison.fields()
	assert values.len == 3 && values.all(it == '0.000000')
	println('JasPer allocator, strings, thread lifecycle, C++ API and lossless JP2 roundtrip passed')
}
