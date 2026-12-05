module main

import os

fn main() {
	configuration := os.read_file('build/cvconfig.h')!
	for feature in ['HAVE_JPEG', 'HAVE_PNG', 'HAVE_TIFF', 'HAVE_OPENJPEG'] {
		assert configuration.split_into_lines().any(it.trim_space() == '#define ' + feature), 'declared codec missing: ' + feature
	}
	files := os.walk_ext('build', '')
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	assert libraries.len > 0
	filters := {
		'core':    'Core_Mat.*:Core_Matx.fromMat_:Core_Matx.from_initializer_list:Core_Array.basic_operations:Core_Reduce.accuracy'
		'imgproc': 'Imgproc_Threshold.accuracy:Imgproc_Threshold.accuracyOtsu:Imgproc_Threshold.threshold_dryrun'
	}
	for name, filter in filters {
		program := 'build/bin/opencv_test_' + name
		assert os.is_executable(program), 'missing actual upstream target test: ' + program
		report := os.abs_path('opencv-' + name + '-tests.xml')
		result := os.exec(['env', 'OPENCV_FOR_THREADS_NUM=2', 'timeout', '300s', 'vinix-run',
			'--library-path', libraries.join(':'), program, '--gtest_filter=' + filter,
			'--gtest_output=xml:' + report])
		print(result.output)
		assert result.exit_code == 0 && result.output.contains('[  PASSED  ]'), 'upstream target OpenCV tests failed: ' + name
		xml := os.read_file(report)!
		minimum := if name == 'core' { 19 } else { 3 }
		assert xml.count('<testcase ') >= minimum, 'upstream tests did not execute: ' + name
		assert !xml.contains('<skipped') && !xml.contains('<failure') && !xml.contains('<error'), 'upstream tests failed or skipped: ' + name
	}
	println('PASS target upstream matrix, reduction, array and threshold/Otsu tests; native camera, GTK windows and desktop integration remain to be qualified')
}
