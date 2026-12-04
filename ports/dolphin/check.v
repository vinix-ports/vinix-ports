module main

import os

fn checked(path string, arguments []string, unit bool) ! {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen',
		'QT_QPA_FONTDIR=' + root + '/usr/share/fonts/dejavu', 'timeout', '120s', 'vinix-run',
		'--library-path', 'build/bin:build/lib', path, ...arguments])
	print(result.output)
	if result.exit_code != 0 || result.output.contains('SKIP   :')
		|| (unit && !result.output.contains('PASS   :'))
		|| (!unit && !result.output.contains('26.08.3')) {
		return error('target Dolphin check failed or skipped: ' + path)
	}
}

fn main() {
	checked('build/bin/dolphin', ['--version'], false) or { panic(err) }
	for name in ['kitemsettest', 'kitemrangetest', 'kitemlistselectionmanagertest',
		'kitemlistkeyboardsearchmanagertest'] {
		checked('build/src/tests/' + name, [], true) or { panic(err) }
	}
}
