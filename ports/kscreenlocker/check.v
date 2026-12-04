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
	cache := os.read_file('build/CMakeCache.txt')!
	assert cache.split_into_lines().contains('KSCREENLOCKER_PAM_SERVICE:STRING=vinix-screenlock')
	r := os.exec(['timeout', '120s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', executable('logindTest')])
	print(r.output)
	assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'upstream fake-logind protocol test failed or skipped'
	greeter := executable('kscreenlocker_greet')
	assert os.stat(greeter)!.mode & 0o6000 == 0, 'greeter must not have setuid or setgid permissions'
	help := os.exec(['timeout', '30s', 'vinix-run', '--library-path', 'build/bin', greeter, '--help'])
	print(help.output)
	assert help.exit_code == 0 && help.output.contains('--testing'), 'greeter command-line probe failed'
	println('Native emergency unlock, graphical grabs and the actual KDE password dialog still require Vinix qualification')
}
