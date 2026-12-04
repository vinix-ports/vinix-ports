module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('test-home/cache'), true)
	os.setenv('XDG_CONFIG_HOME', os.abs_path('test-home/config'), true)
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_QUICK_BACKEND', 'software', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	files := os.walk_ext('build', '').filter(os.is_file(it))
	for name in ['khintssettings_unittest6', 'kfontsettingsdata_unittest6'] {
		matches := files.filter(os.base(it) == name)
		assert matches.len == 1, 'expected actual upstream integration test: ' + name
		r := os.exec(['timeout', '120s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
			'build/bin', os.abs_path(matches[0])])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'upstream font/hint integration check failed or skipped: ' + name
	}
	println('Upstream font settings, font-change signals and platform hints passed; native dialogs and tray UI remain unqualified')
}
