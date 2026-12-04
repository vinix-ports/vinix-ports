// Run a dynamically linked target program against the installed musl libraries.
module main

import os
import json2

fn failure_evidence(command []string, root string, destination string, output string, build bool) ! {
	source := os.real_path(os.getwd())
	sdk := os.real_path(root)
	if !os.is_abs_path(destination) || source == '/' || sdk == '/' {
		return error('diagnostic output must be an absolute directory outside the source and SDK')
	}
	os.mkdir_all(destination)!
	base := os.real_path(destination)
	if base == source || base.starts_with(source + '/') || base == sdk || base.starts_with(sdk + '/') {
		return error('diagnostic output overlaps the source or SDK')
	}
	case_dir := os.join_path(base, 'failure-' + os.getpid().str())
	os.mkdir(case_dir)!
	os.write_file(case_dir + '/command.json', json2.encode(command) + '\n')!
	os.write_file(case_dir + '/source.txt', source + '\n')!
	os.write_file(case_dir + '/sdk-root.txt', sdk + '\n')!
	os.write_file(case_dir + '/process.log', output)!
	metadata := {
		'ports_commit': os.getenv('GITHUB_SHA')
		'build_run':    os.getenv('GITHUB_RUN_ID')
		'architecture': os.getenv('VPAC_TARGET_ARCH')
		'phase':        if build { 'build' } else { 'runtime' }
	}
	os.write_file(case_dir + '/build.json', json2.encode(metadata) + '\n')!
	recipe := os.join_path(os.getenv('VPAC_STARTDIR'), 'PKGBUILD.vile')
	if os.is_file(recipe) { os.cp(recipe, case_dir + '/PKGBUILD.vile')! }
	if build {
		os.write_file(case_dir + '/backtrace.log', 'Build tool failure; no target runtime backtrace was requested.\n')!
		os.write_file(case_dir + '/backtrace-status.txt', 'not-run\n')!
	} else {
		trace := os.exec(['timeout', '60s', 'gdb', '--batch', '-ex', 'set pagination off', '-ex',
			'set disable-randomization off', '-ex', 'run', '-ex', 'thread apply all bt', '-ex',
			'info sharedlibrary', '-ex', 'info proc mappings', '-ex', 'info registers', '-ex',
			'info frame', '-ex', 'x/32gx $sp', '-ex', 'x/16i $pc', '-ex', 'frame 1', '-ex', 'info frame',
			'-ex', 'x/16i $pc', '--args', ...command])
		os.write_file(case_dir + '/backtrace.log', trace.output)!
		eprintln(trace.output)
		os.write_file(case_dir + '/backtrace-status.txt', trace.exit_code.str() + '\n')!
	}
	// Retain the exact source, objects, executables and installed SDK before
	// makepkg retires the failed workspace. Never include a signing job's data.
	archive := case_dir + '/source-build-sdk.tar.zst'
	r := os.exec(['tar', '--format=posix', '-C', '/', '-I', 'zstd -T2 -3', '-cf', archive,
		source.trim_left('/'), sdk.trim_left('/')])
	os.write_file(case_dir + '/archive.log', r.output)!
	if r.exit_code != 0 { return error('failed to retain crash inputs: ' + r.output) }
	mut files := os.ls(case_dir)!
	files.sort()
	checksums := os.exec(['sha256sum', ...files.map(os.join_path(case_dir, it))])
	if checksums.exit_code != 0 { return error('cannot checksum retained failure evidence') }
	os.write_file(case_dir + '/SHA256SUMS', checksums.output.replace(case_dir + '/', ''))!
	println('Saved target failure evidence: ' + case_dir)
}

fn run(args []string) ! {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	host := os.uname().machine
	arch := os.getenv_opt('VPAC_TARGET_ARCH') or { host }
	if arch !in ['x86_64', 'aarch64'] || !os.is_abs_path(root) {
		return error('vinix-run requires a target musl SDK in VPAC_MAKEPKG_ROOT')
	}
	if args.len > 0 && args[0] == '--capture-build' {
		if args.len < 2 { return error('--capture-build requires a native build command') }
		mut process := os.new_process(args[1])
		process.set_args(args[2..])
		// Inherit stdout/stderr so hosted build output stays live and does not
		// accumulate in the launcher while a large Ninja build is running.
		process.run()
		process.wait()
		status := process.code
		process.close()
		destination := os.getenv('VINIX_RUN_DIAGNOSTICS')
		if status != 0 && destination != '' {
			failure_evidence(args[1..], root, destination,
				'Build tool exited with status ${status}; full output is in the original job log.\n', true) or {
				eprintln(err)
			}
		}
		exit(status)
	}
	mut libraries := [os.join_path(root, 'usr/lib'), os.join_path(root, 'lib')]
	mut start := 0
	if args.len >= 2 && args[0] == '--library-path' {
		libraries.prepend(args[1].split(':'))
		start = 2
	}
	if args.len <= start {
		return error('usage: vinix-run [--library-path DIRS] PROGRAM [ARG ...]')
	}
	loader := os.join_path(root, 'lib', 'ld-musl-' + arch + '.so.1')
	if !os.is_file(loader) {
		return error('missing installed loader: ${loader}')
	}
	mut cmd := [loader, '--library-path', libraries.join(':')]
	cmd << args[start..]
	if arch != host {
		cmd.prepend('qemu-' + arch)
	}
	diagnostics := os.getenv('VINIX_RUN_DIAGNOSTICS')
	names := os.getenv('VINIX_RUN_DIAGNOSTIC_PROGRAMS').fields()
	if diagnostics != '' && os.base(args[start]) in names {
		result := os.exec(cmd)
		print(result.output)
		if result.exit_code != 0 {
			failure_evidence(cmd, root, diagnostics, result.output, false) or { eprintln(err) }
		}
		// A failed debugger or archive must not hide the original program failure.
		exit(result.exit_code)
	}
	os.execvp(cmd[0], cmd[1..])!
}

fn main() {
	run(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
