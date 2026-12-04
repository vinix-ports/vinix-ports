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
	os.setenv('QT_QUICK_CONTROLS_STYLE', 'Basic', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	os.setenv('QML_IMPORT_PATH', os.abs_path('build/bin') + ':' + root + '/usr/lib/qt6/qml', true)
	matches := os.walk_ext('build', '').filter(os.base(it) == 'qmltest' && os.is_file(it))
	assert matches.len == 1, 'expected the actual upstream qmltest executable'
	for name in ['tst_album_qmllistmodel.qml', 'tst_album_abstractlistmodel.qml',
		'tst_album_qmlqobjectmodel.qml'] {
		r := os.exec(['timeout', '180s', 'vinix-run', '--library-path', 'build/bin',
			os.abs_path(matches[0]), '-import', os.abs_path('build/bin'), '-input',
			os.abs_path('kirigami-addons-1.15.0/autotests/' + name)])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'upstream Kirigami album-model check failed or skipped: ' + name
	}
}
