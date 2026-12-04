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
	files := os.walk_ext('build', '').filter(os.is_file(it))
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	assert libraries.len > 0
	for name in ['formattertest', 'sensorcontainertest'] {
		matches := files.filter(os.base(it) == name)
		assert matches.len == 1, 'expected one upstream executable: ' + name
		r := os.exec(['timeout', '180s', 'vinix-run', '--library-path', libraries.join(':'),
			os.abs_path(matches[0])])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'upstream monitoring test failed or skipped: ' + name
	}
	println('KSysGuard upstream formatter and sensor-container checks passed; native process and hardware monitoring remain unqualified')
}
