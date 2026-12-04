module main

import os

fn main() {
	for name in ['prison-aztecbarcodetest', 'prison-reedsolomontest', 'prison-code128barcodetest',
		'prison-datamatrixtest', 'prison-qrtest', 'prison-zxingutiltest', 'prison-imagescannertest',
		'prison-mecardtest'] {
		result := os.exec(['env', 'QT_QPA_PLATFORM=offscreen', 'timeout', '120s', 'vinix-run',
			'--library-path', 'build/bin', 'build/bin/' + name])
		print(result.output)
		if result.exit_code != 0 || result.output.contains('SKIP   :')
			|| !result.output.contains('PASS   :') {
			eprintln('upstream target barcode test failed or skipped: ' + name)
			exit(1)
		}
	}
}
