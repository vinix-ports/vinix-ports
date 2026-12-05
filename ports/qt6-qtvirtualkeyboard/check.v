module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root)
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('test-home/cache'), true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_QUICK_BACKEND', 'software', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	os.setenv('QT_PLUGIN_PATH', os.abs_path('build/plugins') + ':' +
		os.abs_path('build/lib/qt6/plugins') + ':' + root + '/usr/lib/qt6/plugins', true)
	os.setenv('QML_IMPORT_PATH', os.abs_path('build/qml') + ':' +
		os.abs_path('build/lib/qt6/qml') + ':' + root + '/usr/lib/qt6/qml', true)
	files := os.walk_ext('build', '')
	for name in ['tst_layoutfilesystem', 'tst_layoutresources', 'tst_dictionarymanager',
		'tst_virtualkeyboardattached'] {
		matches := files.filter(os.base(it) == name && os.is_executable(it))
		assert matches.len == 1, 'expected one actual upstream target test: ' + name
		result := os.exec(['timeout', '120s', 'vinix-run', '--library-path', 'build/lib', matches[0]])
		print(result.output)
		assert result.exit_code == 0 && result.output.contains('PASS   :') && !result.output.contains('SKIP   :'), 'upstream target virtual keyboard test failed or skipped: ' + name
	}
	println('PASS target upstream layout, dictionary and attached-QML tests; native Plasma keyboard and unlock remain to be qualified')
}
