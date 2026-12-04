module main

import os

fn main() {
	for name in ['datetimetest', 'indexextractortest', 'odfextractortest', 'officeextractortest',
		'fb2extractortest', 'xmlextractortest', 'postscriptdscextractortest', 'ffmpegextractortest',
		'usermetadatawritertest'] {
		result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen',
			'QT_PLUGIN_PATH=' + os.abs_path('build/bin'), 'timeout', '120s', 'vinix-run',
			'--library-path', 'build/bin', 'build/bin/' + name])
		print(result.output)
		if result.exit_code != 0 || result.output.contains('SKIP   :')
			|| !result.output.contains('PASS   :') {
			eprintln('upstream target metadata test failed or skipped: ' + name)
			exit(1)
		}
	}
}
