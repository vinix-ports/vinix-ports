module main

import os

fn main() {
	files := os.walk_ext('build', '')
	programs := files.filter(os.base(it) == 'qztest' && os.is_executable(it))
	assert programs.len == 1
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	r := os.exec(['timeout', '180s', 'vinix-run', '--library-path', libraries.join(':'), programs[0]])
	print(r.output)
	assert r.exit_code == 0 && r.output.contains('PASS   :') && !r.output.contains('SKIP   :'), 'actual upstream ZIP tests failed or skipped'
}
