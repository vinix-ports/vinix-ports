module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('test-home/cache'), true)
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_QUICK_BACKEND', 'software', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	os.setenv('QT_PLUGIN_PATH', os.abs_path('build/bin') + ':' + root + '/usr/lib/qt6/plugins', true)
	os.setenv('QML_IMPORT_PATH', os.abs_path('build/bin') + ':' + root + '/usr/lib/qt6/qml', true)
	// Upstream's loader test silently succeeds when no data engines are found.
	// Require the real QML binding and time plugin to produce UTC clock data.
	r := os.exec(['timeout', '120s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', root + '/usr/lib/qt6/bin/qmltestrunner', '-input', os.abs_path('tst_clock.qml')])
	print(r.output)
	assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'actual Plasma time data engine did not provide UTC clock data'
}
