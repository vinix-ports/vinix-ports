module main

import os

fn main() {
	assert os.args.len == 2 && os.args[1] in ['kdf']
	name := os.args[1]
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root), 'requires the target SDK'
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('XDG_CONFIG_HOME', os.abs_path('test-home/config'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('test-home/cache'), true)
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	// Upstream registers its CLI options before setting the application version.
	// Its supported --help and --author options still exercise the real program.
	help := os.exec(['timeout', '30s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', 'build/bin/' + name, '--help'])
	print(help.output)
	assert help.exit_code == 0 && help.output.contains('--help'), 'actual application help check failed'
	author := os.exec(['timeout', '30s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', 'build/bin/' + name, '--author'])
	print(author.output)
	assert author.exit_code == 0 && author.output.contains('Michael Kropfberger'), 'actual author option failed'
	tray := os.exec(['timeout', '30s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', 'build/bin/kwikdisk', '--help'])
	print(tray.output)
	assert tray.exit_code == 0 && tray.output.contains('--help'), 'actual tray application help failed'
}
