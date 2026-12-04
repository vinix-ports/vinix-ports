module main

import os

fn target(name string, arguments []string, unit bool) ! {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	plugins := os.abs_path('build/bin') + ':' + root + '/usr/lib/qt6/plugins'
	result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen',
		'QT_QPA_FONTDIR=' + root + '/usr/share/fonts/dejavu', 'QT_PLUGIN_PATH=' + plugins, 'timeout',
		'120s', 'vinix-run', '--library-path', 'build/bin:build/lib', 'build/bin/' + name,
		...arguments])
	print(result.output)
	if result.exit_code != 0 || result.output.contains('SKIP   :')
		|| (unit && !result.output.contains('PASS   :'))
		|| (!unit && !result.output.contains('26.08.3')) {
		return error('target Ark check failed or skipped: ' + name)
	}
}

fn main() {
	target('ark', ['--version'], false)!
	target('jobstest', [], true)!
	target('mimetypetest', [], true)!
	// Exercise real libarchive and libzip plugins on upstream archive fixtures.
	// Other plugin formats are qualified separately as their tools are ported.
	target('loadtest', ['testProperties:simple compressed tar archive',
		'testProperties:encrypted zip, single entry', 'testProperties:simple zip, one unencrypted entry',
		'testProperties:bzip2-compressed tarball', 'testProperties:xz-compressed tarball'], true)!
}
