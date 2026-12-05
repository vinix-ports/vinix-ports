module main

import os

fn main() {
	base := os.abs_path('giflib-6.1.3')
	mut fixtures := os.ls(base + '/pic')!.filter(it.ends_with('.gif'))
	fixtures.sort()
	assert fixtures.len > 0, 'upstream GIF fixtures are missing'
	for fixture in fixtures {
		stem := fixture.all_before_last('.')
		expected := os.read_bytes(base + '/tests/' + stem + '.rgb')!
		output := os.abs_path('giflib-' + stem + '-decoded.rgb')
		result := os.exec(['timeout', '120s', 'vinix-run', '--library-path', base, base + '/gif2rgb',
			'-1', '-o', output, base + '/pic/' + fixture])
		assert result.exit_code == 0, 'target decoder failed: ' + result.output
		assert os.read_bytes(output)! == expected, 'RGB pixels differ from upstream reference: ' + fixture
		println('PASS target GIF decode matches upstream RGB reference: ' + fixture)
	}
	println('All supplied upstream GIF images decoded byte-for-byte, including animation and interlacing fixtures; native Vinix execution remains to be qualified')
}
