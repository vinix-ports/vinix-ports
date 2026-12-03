// Check Clang's SDK invocation without installing a target loader in /lib.
module main

import crypto.sha256
import os

fn check(compiler string, loader string, work string) ! {
	if os.exists(work) { return error('use a new external evidence directory') }
	os.mkdir_all(work)!
	os.unsetenv('CCC_OVERRIDE_OPTIONS')
	resource := os.exec([compiler, '-print-resource-dir'])
	if resource.exit_code != 0 { return error(resource.output) }
	resource_dir := resource.output.trim_space()
	if !os.is_abs_path(resource_dir) {
		return error('compiler returned a non-absolute resource directory')
	}
	source := work + '/probe.c'
	os.write_file(source, '#include <stddef.h>\nint main(void) { return sizeof(size_t) == 0; }\n')!
	baseline := os.exec([loader, compiler, '-fno-integrated-cc1', '-fsyntax-only', source])
	os.write_file(work + '/baseline.log', baseline.output)!
	if baseline.exit_code == 0 || !baseline.output.contains('-cc1') {
		return error('the loader/frontend failure was not reproduced')
	}
	os.setenv('CCC_OVERRIDE_OPTIONS', '^-fintegrated-cc1 +-resource-dir=' + resource_dir, true)
	fixed := os.exec([loader, compiler, '-fsyntax-only', source])
	os.write_file(work + '/fixed.log', fixed.output)!
	if fixed.exit_code != 0 { return error('the SDK frontend invocation failed: ' + fixed.output) }
	os.write_file(work + '/compiler.txt', os.exec([compiler, '--version']).output)!
	mut rows := []string{}
	for path in ['probe.c', 'baseline.log', 'fixed.log', 'compiler.txt'] {
		rows << sha256.hexhash(os.read_file(work + '/' + path)!) + '  ' + path
	}
	os.write_file(work + '/SHA256SUMS', rows.join('\n') + '\n')!
	println('Clang SDK launcher: separate frontend failure reproduced; integrated frontend and explicit resources passed')
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: loader-driver CLANG LOADER NEW_EXTERNAL_WORK')
		exit(2)
	}
	check(os.abs_path(os.args[1]), os.abs_path(os.args[2]), os.abs_path(os.args[3])) or {
		eprintln(err)
		exit(1)
	}
}
