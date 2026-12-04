// Exercise the target CLI against upstream UTF-8 morphology fixtures.
import os

fn check() ! {
	base := os.abs_path('hunspell-1.7.3/tests/base_utf')
	for kind in ['good', 'wrong'] {
		result := os.exec(['vinix-run', '--library-path', 'src/hunspell/.libs',
			'src/tools/.libs/hunspell', '-l', '-i', 'UTF-8', '-d', base, base + '.' + kind])
		if result.exit_code != 0 { return error('target Hunspell failed: ' + result.output) }
		expected := if kind == 'good' { '' } else { os.read_file(base + '.wrong')! }
		if result.output.split_into_lines().filter(it != '') != expected.split_into_lines().filter(it != '') {
			return error('target Hunspell disagrees with upstream ' + kind + ' words: ' + result.output)
		}
	}
	println('Target Hunspell accepted upstream UTF-8 good words and rejected the wrong words')
}

fn main() {
	check() or {
		eprintln(err)
		exit(1)
	}
}
