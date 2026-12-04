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
	os.setenv('QML_IMPORT_PATH', os.abs_path('build/bin') + ':' + root + '/usr/lib/qt6/qml', true)
	files := os.walk_ext('build', '').filter(os.is_file(it))
	for name in ['ArraySourceTest', 'MapProxySourceTest', 'HistoryProxySourceTest', 'ItemBuilderTest'] {
		matches := files.filter(os.base(it) == name)
		assert matches.len == 1, 'expected one upstream chart test: ' + name
		r := os.exec(['timeout', '120s', 'vinix-run', '--library-path', 'build/bin',
			os.abs_path(matches[0])])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'upstream chart source/builder test failed or skipped: ' + name
	}
	println('Upstream data sources and item builder passed; native chart rendering remains unqualified')
}
