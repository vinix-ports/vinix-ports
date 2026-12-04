module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('test-home/cache'), true)
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	for name in ['katetextbuffertest', 'range_test', 'undomanager_test', 'plaintextsearch_test'] {
		matches := os.walk_ext('build', '').filter(os.base(it) == name && os.is_file(it))
		assert matches.len == 1, 'expected one upstream target executable: ' + name
		result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen', 'QT_QUICK_BACKEND=software',
			'QT_QPA_FONTDIR=' + root + '/usr/share/fonts/dejavu', 'timeout', '180s', 'vinix-run',
			'--library-path', 'build/bin', os.abs_path(matches[0])])
		print(result.output)
		if result.exit_code != 0 || !result.output.contains('PASS   :') || result.output.contains('SKIP   :') {
			eprintln('upstream text editor test failed or skipped: ' + name)
			exit(1)
		}
	}
}
