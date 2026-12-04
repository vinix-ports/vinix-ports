module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('test-home/cache'), true)
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	// ScreenPool uses a QX11Application display while constructing the shell,
	// before CLI parsing. The offscreen plugin exposes no usable X11 display.
	assert os.getenv('DISPLAY') != '', 'Workspace probes require an X11 test display'
	os.setenv('QT_QPA_PLATFORM', 'xcb', true)
	os.setenv('QT_QUICK_BACKEND', 'software', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	cache := os.read_file('build/CMakeCache.txt')!.split_into_lines()
	for setting in ['WITH_X11:BOOL=ON', 'WITH_X11_SESSION:BOOL=ON', 'WITH_WAYLAND_SESSION:BOOL=OFF',
		'BUILD_GEOTIMEZONED:BOOL=OFF', 'UBUNTU_PACKAGEKIT:BOOL=OFF', 'GLIBC_LOCALE_GEN:BOOL=OFF'] {
		assert setting in cache, 'unexpected workspace configuration: ' + setting
	}
	files := os.walk_ext('build', '').filter(os.is_file(it))
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	for name in ['plasmashell', 'krunner'] {
		matches := files.filter(os.base(it) == name)
		assert matches.len == 1, 'expected actual workspace executable: ' + name
		// Leave time for an explicitly enabled CI debugger to preserve a failed
		// program and its complete build/SDK inputs before makepkg cleans up.
		r := os.exec(['timeout', '300s', 'vinix-run', '--library-path', libraries.join(':'),
			os.abs_path(matches[0]), '--version'])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('6.7.6'), 'workspace executable version probe failed: ' + name
	}
	println('X11 workspace artifacts and real CLI probes passed; actual desktop boot, input, session lifecycle and app behavior still require Vinix qualification')
}
