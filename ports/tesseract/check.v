module main

import os

fn target(program string, args []string, libraries string) string {
	r := os.exec(['timeout', '120s', 'vinix-run', '--library-path', libraries, program, ...args])
	print(r.output)
	assert r.exit_code == 0, 'target OCR command failed: ' + program
	return r.output
}

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root)
	files := os.walk_ext('build', '')
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	assert libraries.len > 0, 'shared OCR library was not built'
	mut tools := map[string]string{}
	for name in ['tesseract', 'combine_tessdata', 'text2image'] {
		matches := files.filter(os.base(it) == name && os.is_executable(it))
		assert matches.len == 1, 'expected one actual OCR tool: ' + name
		tools[name] = os.abs_path(matches[0])
	}
	path := libraries.join(':')
	data := root + '/usr/share/tessdata'
	assert target(tools['tesseract'], ['--version'], path).contains('5.5.2')
	languages := target(tools['tesseract'], ['--list-langs', '--tessdata-dir', data], path)
	for language in ['eng', 'osd'] {
		assert language in languages.split_into_lines().map(it.trim_space())
	}
	target(tools['tesseract'], ['phototest.tif', 'recognized', '--tessdata-dir', data, '-l', 'eng',
		'--oem', '1', '--psm', '6'], path)
	expected := os.read_file('phototest.gold.txt')!.fields().join(' ').to_lower()
	actual := os.read_file('recognized.txt')!.fields().join(' ').to_lower()
	assert actual == expected, 'OCR differs from the pinned upstream phototest reference: ' + actual
	target(tools['tesseract'], ['phototest.tif', 'orientation', '--tessdata-dir', data, '-l', 'osd',
		'--psm', '0'], path)
	orientation := os.read_file('orientation.osd')!
	assert orientation.contains('Orientation in degrees: 0') && orientation.contains('Script: Latin')
	directory := target(tools['combine_tessdata'], ['-d', data + '/eng.traineddata'], path)
	assert directory.contains('lstm') && directory.contains('lstm-recoder')
	target(tools['text2image'], ['--fonts_dir=' + root + '/usr/share/fonts/dejavu', '--font=DejaVu Sans',
		'--text=phototest.gold.txt', '--outputbase=training-page', '--max_pages=1'], path)
	assert os.file_size('training-page.tif') > 0 && os.file_size('training-page.box') > 0
	println('PASS target OCR matches the upstream reference, OSD detects upright Latin, and actual model inspection and training-page rendering work; native Vinix execution remains to be qualified')
}
