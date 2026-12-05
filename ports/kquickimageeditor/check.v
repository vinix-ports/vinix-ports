module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root)
	for name in ['stackblurtest_bin', 'coloradjustmenttest_bin'] {
		paths := ['build/bin/' + name, 'build/autotests/' + name].filter(os.is_executable(it))
		assert paths.len == 1, 'expected one built upstream image test: ' + name
		program := paths[0]
		r := os.exec(['env', 'QT_QPA_PLATFORM=offscreen', 'QT_QUICK_BACKEND=software',
			'QT_QPA_FONTDIR=' + root + '/usr/share/fonts/dejavu', 'timeout', '120s', 'vinix-run',
			'--library-path', os.abs_path('build/bin'), program])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'upstream target image test failed or skipped: ' + name
	}
	println('Real target upstream blur and color-adjustment tests passed; native QML editing remains to be qualified')
}
