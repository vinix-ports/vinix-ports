module main

import os

fn main() {
	assert os.args.len == 4, 'usage: checkpoint-sources VINIX_CMAKE VERIFIED_ECM_SDK NEW_EXTERNAL_RESULTS'
	helper := os.real_path(os.args[1])
	root := os.real_path(os.args[2])
	output := os.abs_path(os.args[3])
	assert !os.exists(output) && !output.starts_with(os.real_path(os.getwd()) + '/')
	module_file := root + '/usr/share/ECM/kde-modules/KDEClangFormat.cmake'
	assert os.is_file(module_file)
	assert os.find_abs_path_of_executable('clang-format')!.len > 0
	fresh := output + '/fresh'
	saved := output + '/saved'
	os.mkdir_all(fresh)!
	os.mkdir_all(saved)!
	source := 'module main\nfn sample() {}\n'
	os.write_file(fresh + '/input.v', source)!
	os.write_file(saved + '/input.v', source)!
	original := os.getwd()
	os.chdir(saved)!
	seed := os.exec(['cmake', '-P', module_file])
	os.chdir(original)!
	assert seed.exit_code == 0, seed.output
	style := os.read_file(saved + '/.clang-format')!
	assert style.contains('This file got automatically created by ECM, do not edit')
	command := [helper, '--compare-sources', fresh, saved, root]
	baseline := os.exec(command)
	os.write_file(output + '/baseline.log', baseline.output)!
	assert baseline.exit_code == 0 && os.read_file(fresh + '/.clang-format')! == style, 'actual verified ECM style was not reproduced: ' + baseline.output
	os.write_file(saved + '/input.v', source + '// changed source\n')!
	changed := os.exec(command)
	os.write_file(output + '/changed-source.log', changed.output)!
	assert changed.exit_code != 0 && changed.output.contains('input.v'), 'changed source was accepted'
	os.write_file(saved + '/input.v', source)!
	os.write_file(saved + '/.clang-format', style + '\n# changed cached style\n')!
	bad_cache := os.exec(command)
	os.write_file(output + '/changed-cache-style.log', bad_cache.output)!
	assert bad_cache.exit_code != 0 && bad_cache.output.contains('.clang-format'), 'changed cached formatting configuration was accepted'
	os.write_file(saved + '/.clang-format', style)!
	custom := 'DisableFormat: true\n'
	os.write_file(fresh + '/.clang-format', custom)!
	existing := os.exec(command)
	os.write_file(output + '/existing-source-style.log', existing.output)!
	assert existing.exit_code != 0 && os.read_file(fresh + '/.clang-format')! == custom, 'existing source style was overwritten or an unmatched source style accepted'
	println('Actual ECM regeneration, changed-source rejection, changed cached-style rejection and existing-style preservation PASS')
}
