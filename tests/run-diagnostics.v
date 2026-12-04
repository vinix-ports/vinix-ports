module main

import os

fn checked(args []string) string {
	r := os.exec(args)
	assert r.exit_code == 0, args.str() + '\n' + r.output
	return r.output
}

fn main() {
	assert os.args.len == 3, 'usage: run-diagnostics COMPILER NEW_EXTERNAL_RESULTS'
	compiler := os.real_path(os.args[1])
	results := os.abs_path(os.args[2])
	assert !os.exists(results) && !results.starts_with(os.real_path(os.getwd()) + '/')
	os.mkdir_all(results + '/source')!
	os.mkdir_all(results + '/sdk/lib')!
	arch := os.uname().machine
	// This host-loader fixture tests the launcher control flow and evidence
	// capture. It does not claim to qualify target musl or Vinix execution.
	loader := if arch == 'x86_64' {
		'/lib64/ld-linux-x86-64.so.2'
	} else {
		'/lib/ld-linux-aarch64.so.1'
	}
	assert os.is_file(loader), 'requires a Linux host loader'
	os.symlink(loader, results + '/sdk/lib/ld-musl-' + arch + '.so.1')!
	os.write_file(results + '/source/fixture.v', 'import os\nfn main() { if os.args.len > 1 { println("fixture success"); return }; println("fixture failure"); exit(7) }\n')!
	checked([compiler, '-cc', 'gcc', '-gc', 'none', '-o', results + '/source/fixture',
		results + '/source/fixture.v'])
	checked([compiler, '-cc', 'gcc', '-gc', 'none', '-o', results + '/vinix-run', 'tools/vinix-run.v'])
	os.setenv('VPAC_MAKEPKG_ROOT', results + '/sdk', true)
	os.setenv('VPAC_TARGET_ARCH', arch, true)
	os.setenv('VINIX_RUN_DIAGNOSTICS', results + '/evidence', true)
	os.setenv('VINIX_RUN_DIAGNOSTIC_PROGRAMS', 'another-program', true)
	os.chdir(results + '/source')!
	plain := os.exec([results + '/vinix-run', './fixture'])
	assert plain.exit_code == 7 && plain.output.contains('fixture failure') && !os.exists(results + '/evidence')
	os.setenv('VINIX_RUN_DIAGNOSTIC_PROGRAMS', 'fixture', true)
	good := os.exec([results + '/vinix-run', './fixture', 'ok'])
	assert good.exit_code == 0 && good.output.contains('fixture success') && !os.exists(results + '/evidence')
	bad := os.exec([results + '/vinix-run', './fixture'])
	assert bad.exit_code == 7 && bad.output.contains('fixture failure') && bad.output.contains('Saved target failure evidence:')
	cases := os.ls(results + '/evidence')!
	assert cases.len == 1
	case_dir := results + '/evidence/' + cases[0]
	assert os.read_file(case_dir + '/process.log')!.contains('fixture failure')
	assert os.read_file(case_dir + '/backtrace.log')!.contains('exited with code 07')
	members := checked(['tar', '-tf', case_dir + '/source-build-sdk.tar.zst'])
	assert members.contains('/source/fixture.v') && members.contains('/source/fixture')
		&& members.contains('/sdk/lib/ld-musl-')
	os.chdir(case_dir)!
	checked(['sha256sum', '-c', 'SHA256SUMS'])
	os.chdir(results + '/source')!
	os.setenv('VINIX_RUN_DIAGNOSTICS', results + '/source/overlap', true)
	overlap := os.exec([results + '/vinix-run', './fixture'])
	assert overlap.exit_code == 7 && overlap.output.contains('diagnostic output overlaps')
	os.setenv('VINIX_RUN_DIAGNOSTICS', results + '/build-evidence', true)
	build_good := os.exec([results + '/vinix-run', '--capture-build', './fixture', 'ok'])
	assert build_good.exit_code == 0 && build_good.output.contains('fixture success')
		&& !os.exists(results + '/build-evidence')
	build_bad := os.exec([results + '/vinix-run', '--capture-build', './fixture'])
	assert build_bad.exit_code == 7 && build_bad.output.contains('fixture failure')
		&& build_bad.output.contains('Saved target failure evidence:')
	build_cases := os.ls(results + '/build-evidence')!
	assert build_cases.len == 1
	build_case := results + '/build-evidence/' + build_cases[0]
	assert os.read_file(build_case + '/build.json')!.contains('"build"')
	assert os.read_file(build_case + '/backtrace-status.txt')! == 'not-run\n'
	assert os.read_file(build_case + '/backtrace.log')!.contains('no target runtime backtrace')
	os.chdir(build_case)!
	checked(['sha256sum', '-c', 'SHA256SUMS'])
	println('Program selection, success passthrough, original failure status, actual GDB and complete source/SDK capture PASS')
	println('Native build command output/status passthrough, failure capture and runtime/build phase distinction PASS')
}
