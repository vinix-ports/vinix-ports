module main

import os

fn executable(name string) string {
	matches := os.walk_ext('build', '').filter(os.base(it) == name && os.is_file(it))
	assert matches.len == 1, 'expected one upstream executable: ' + name
	return os.abs_path(matches[0])
}

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('test-home/cache'), true)
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_QUICK_BACKEND', 'software', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	os.setenv('QT_PLUGIN_PATH', root + '/usr/lib/qt6/plugins', true)
	for name in ['json_utils_test', 'urlinfo_test', 'bytearraysplitter_tests', 'session_test'] {
		r := os.exec(['timeout', '180s', 'vinix-run', '--library-path', 'build/bin', executable(name)])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'upstream Kate test failed or skipped: ' + name
	}
	for name in ['kate', 'kwrite'] {
		r := os.exec(['timeout', '30s', 'vinix-run', '--library-path', 'build/bin', executable(name),
			'--version'])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('26.08.3'), 'editor version probe failed: ' + name
	}
}
