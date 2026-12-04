// Reproduce LLVM 17–19's multi-job cc1 fallback with the actual musl compiler.
module main

import crypto.sha256
import os

fn checked(args []string, log string) ! {
	result := os.exec(args)
	os.write_file(log, result.output)!
	if result.exit_code != 0 { return error('${args[0]} exited ${result.exit_code}; see ${log}') }
}

fn check(compiler string, loader string, root string, arch string, work string, emulator string) ! {
	if arch !in ['x86_64', 'aarch64'] || os.exists(work)
		|| (arch != os.uname().machine && emulator == '') {
		return error('requires a target compiler, matching SDK, new evidence directory and an emulator when cross-checking')
	}
	os.mkdir_all(work)!
	os.unsetenv('CCC_OVERRIDE_OPTIONS')
	mut prefix := []string{}
	if emulator != '' { prefix << [emulator, '-L', root] }
	libraries := os.dir(os.dir(compiler)) + '/lib:' + root + '/usr/lib:' + root + '/lib'
	mut command := prefix.clone()
	command << [loader, '--library-path', libraries, compiler]
	common := ['--target=' + arch + '-linux-musl', '--sysroot=' + root,
		'--gcc-install-dir=' + root + '/usr/lib/gcc/' + arch + '-linux-musl/14.2.0', '-fintegrated-cc1',
		'--ld-path=/usr/bin/ld.lld', '-Wl,-rpath-link,' + root + '/usr/lib']
	source := work + '/probe.c'
	os.write_file(source, 'int main(void) { return 0; }\n')!
	baseline := os.exec([...command, ...common, '-v', source, '-o', work + '/combined'])
	os.write_file(work + '/combined.log', baseline.output)!
	// Without binfmt registration, QEMU's attempted child reaches the host
	// kernel as an unrecognized ELF. Require its verbose command to name the
	// SDK loader as cc1 before accepting that distinct cross-host failure.
	launcher_failed := if arch == os.uname().machine {
		baseline.output.contains('cannot load -cc1:')
	} else {
		baseline.output.split_into_lines().any(it.trim_space().starts_with('"' + loader + '" -cc1 '))
			&& baseline.output.contains('Exec format error')
	}
	if baseline.exit_code == 0 || !launcher_failed {
		return error('the combined compile/link loader failure was not reproduced; see combined.log')
	}
	checked([...command, ...common, '-c', source, '-o', work + '/probe.o'], work + '/compile.log')!
	checked([...command, ...common, work + '/probe.o', '-o', work + '/probe'], work + '/link.log')!
	checked([...prefix, loader, '--library-path', root + '/usr/lib:' + root + '/lib', work + '/probe'],
		work + '/execute.log')!
	checked([...command, '--version'], work + '/compiler.txt')!
	mut rows := []string{}
	for name in ['probe.c', 'combined.log', 'compile.log', 'link.log', 'execute.log', 'compiler.txt',
		'probe.o', 'probe'] {
		rows << sha256.hexhash(os.read_file(work + '/' + name)!) + '  ' + name
	}
	os.write_file(work + '/SHA256SUMS', rows.join('\n') + '\n')!
	println('LLVM ${arch}: combined compile/link fallback reproduced; separate compilation, linking and execution passed')
}

fn main() {
	if os.args.len !in [6, 7] {
		eprintln('usage: compile-link CLANG LOADER SDK ARCH NEW_EVIDENCE [QEMU_USER]')
		exit(2)
	}
	check(os.abs_path(os.args[1]), os.abs_path(os.args[2]), os.abs_path(os.args[3]), os.args[4],
		os.abs_path(os.args[5]), if os.args.len == 7 { os.abs_path(os.args[6]) } else { '' }) or {
		eprintln(err)
		exit(1)
	}
}
