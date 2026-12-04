module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	for name in ['kfindtest', 'kreplacetest', 'krichtextedittest', 'ktextedit_unittest',
		'kpluralhandlingspinboxtest'] {
		result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen',
			'QT_QPA_FONTDIR=' + root + '/usr/share/fonts/dejavu', 'timeout', '120s', 'vinix-run',
			'--library-path', 'build/bin', 'build/bin/ktextwidgets-' + name])
		print(result.output)
		// kreplacetest is an upstream standalone demonstration rather than a
		// QtTest executable. Check its actual replacement results explicitly.
		passed := if name == 'kreplacetest' {
			['"aKDE"', '"*free*"', '"THIS*THIS* THIS*, THIS*. THIS*"'].all(result.output.contains(it))
		} else {
			result.output.contains('PASS   :')
		}
		if result.exit_code != 0 || result.output.contains('SKIP   :') || !passed {
			eprintln('upstream target text widget test failed or skipped: ' + name)
			exit(1)
		}
	}
}
