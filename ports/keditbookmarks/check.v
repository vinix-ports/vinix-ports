module main

import os

fn main() {
	assert os.args.len == 2 && os.args[1] in ['keditbookmarks']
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
	version := os.exec(['timeout', '30s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', 'build/bin/' + name, '--version'])
	print(version.output)
	assert version.exit_code == 0 && version.output.contains('26.08.3'), 'actual application version check failed'
	help := os.exec(['timeout', '30s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', 'build/bin/' + name, '--help'])
	print(help.output)
	assert help.exit_code == 0 && help.output.contains('--help'), 'actual application help check failed'
	result := os.exec(['timeout', '120s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', 'build/src/kbookmarkmodel/tests/kbookmarkmodeltest'])
	print(result.output)
	assert result.exit_code == 0 && result.output.contains('PASS   :') && result.output.contains('Totals:') && result.output.contains('0 failed, 0 skipped'), 'upstream bookmark model tests failed'
}
