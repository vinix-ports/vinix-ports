module main

import os

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root), 'requires the target SDK'
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('XDG_CONFIG_HOME', os.abs_path('test-home/config'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('test-home/cache'), true)
	os.setenv('XDG_DATA_HOME', os.abs_path('test-home/data'), true)
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_PLUGIN_PATH', os.abs_path('build/bin') + ':' + root + '/usr/lib/qt6/plugins', true)
	os.setenv('QML_IMPORT_PATH', os.abs_path('build/bin') + ':' + root + '/usr/lib/qt6/qml', true)
	os.setenv('KDE_PURPOSE_LOCAL_JOBS', '1', true)
	// runJobTest fetches an external HTTP URL. These upstream cases instead
	// exercise the actual plugins, policy, model resets and local data worker.
	cases := ['bigBufferTest', 'disablePluginTest', 'blacklistTest', 'bogusInputDataClearsModel',
		'constraintsTest']
	r := os.exec(['timeout', '120s', 'dbus-run-session', '--', 'vinix-run', '--library-path',
		'build/bin', 'build/bin/alternativesmodeltest', ...cases])
	print(r.output)
	assert r.exit_code == 0 && !r.output.contains('SKIP   :'), 'Purpose upstream checks failed'
	for name in cases {
		assert r.output.contains('PASS   : AlternativesModelTest::' + name + '()'), 'missing Purpose case: ' + name
	}
}
