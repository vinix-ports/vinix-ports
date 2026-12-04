module main

import os

fn command() ! {
	if os.args.len == 2 && os.args[1] == 'prepare' {
		path := 'qtspeech-everywhere-src-6.12.1/src/plugins/tts/flite/qtexttospeech_flite_processor.cpp'
		body := os.read_file(path)!
		old := 'const QProcessEnvironment pe;'
		if body.count(old) != 1 { return error('unexpected Flite library-path discovery') }
		// A default-constructed QProcessEnvironment is empty. Honour the actual
		// process environment when enumerating shared voice libraries.
		os.write_file(path, body.replace(old,
			'const QProcessEnvironment pe = QProcessEnvironment::systemEnvironment();'))!
		return
	}
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen', 'QT_MEDIA_BACKEND=ffmpeg',
		'LD_LIBRARY_PATH=' + root + '/usr/lib:' + root + '/lib',
		'QT_PLUGIN_PATH=' + os.abs_path('build/lib/qt6/plugins') + ':' + root + '/usr/lib/qt6/plugins',
		'timeout', '120s', 'vinix-run', '--library-path', os.abs_path('build/lib'),
		'build/tests/auto/qtexttospeech/tst_qtexttospeech', 'synthesize'])
	print(result.output)
	if result.exit_code != 0 || result.output.contains('SKIP   :')
		|| !result.output.contains('::synthesize(flite:text)') {
		return error('the upstream Flite PCM synthesis case failed or skipped')
	}
}

fn main() {
	command() or {
		eprintln(err)
		exit(1)
	}
}
