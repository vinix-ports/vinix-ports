module main

import os

fn main() {
	os.mkdir_all('test-home')!
	os.setenv('HOME', os.abs_path('test-home'), true)
	os.setenv('QALCULATE_USER_DIR', os.abs_path('test-home/qalculate'), true)
	os.mkdir_all('test-definitions')!
	for name in ['currencies', 'datasets', 'elements', 'functions', 'planets', 'prefixes', 'units',
		'variables'] {
		os.cp('data/' + name + '.xml', 'test-definitions/' + name + '.xml')!
	}
	for name in ['eurofxref-daily.xml', 'rates.json'] {
		os.cp('libqalculate-5.11.0/data/' + name, 'test-definitions/' + name)!
	}
	os.setenv('QALCULATE_DEFINITIONS_DIR', os.abs_path('test-definitions'), true)
	os.setenv('LC_ALL', 'C.UTF-8', true)
	program := os.abs_path('src/.libs/qalc')
	libraries := os.abs_path('libqalculate/.libs')
	// Upstream batches load CSV fixtures relative to the source directory.
	os.chdir('libqalculate-5.11.0')!
	version := os.exec(['timeout', '30s', 'vinix-run', '--library-path', libraries, program, '--version'])
	print(version.output)
	assert version.exit_code == 0 && version.output.contains('5.11.0')
	mut batches := os.walk_ext('tests', '.batch')
	batches.sort()
	assert batches.len > 0, 'expected upstream calculator test batches'
	for path in batches {
		r := os.exec(['timeout', '180s', 'vinix-run', '--library-path', libraries, program,
			'--test-file=' + os.abs_path(path)])
		print(r.output)
		assert r.exit_code == 0, 'upstream calculator batch failed: ' + path
		println('Passed upstream calculator batch: ' + os.base(path))
	}
	println('Passed ' + batches.len.str() + ' upstream calculator batches using the built target qalc and definitions')
}
