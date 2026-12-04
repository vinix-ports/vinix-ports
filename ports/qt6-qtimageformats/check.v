module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root)
	plugins := os.real_path('build/lib/qt6/plugins')
	for format in ['tiff', 'webp', 'tga', 'wbmp', 'icns', 'jp2'] {
		assert os.is_file(plugins + '/imageformats/libq' + format + '.so')
		path := 'build/tests/auto/' + format + '/tst_q' + format
		result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen',
			'QT_QPA_FONTDIR=' + root + '/usr/share/fonts/dejavu',
			'QT_PLUGIN_PATH=' + plugins + ':' + root + '/usr/lib/qt6/plugins',
			'timeout', '120s', 'vinix-run', path])
		print(result.output)
		if result.exit_code != 0 || !result.output.contains('PASS   :') || result.output.contains('SKIP   :') {
			panic('Qt image format test failed or skipped: ' + format)
		}
	}
}
