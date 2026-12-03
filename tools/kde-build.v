// Build one native-architecture port using an already installed, checked SDK.
// Freeze the recipe inputs and retain logs, package archives and checksums outside Git.
module main

import crypto.sha256
import os

fn checked(args []string) ! {
	println('+ ' + args.map(os.quoted_path(it)).join(' '))
	mut child := os.new_process(args[0])
	child.set_args(args[1..])
	child.run()
	child.wait()
	defer { child.close() }
	if child.code != 0 { return error('${args[0]} exited ${child.code}') }
}

fn build(recipe string, client string, work string) ! {
	if C.getuid() == 0 {
		return error('run kde-build as an unprivileged build user; the SDK may remain owned by root')
	}
	arch := os.uname().machine
	root := client + '/root'
	if arch !in ['x86_64', 'aarch64'] || os.exists(work)
		|| !os.is_file(root + '/lib/ld-musl-' + arch + '.so.1')
		|| !os.is_dir(client + '/db/local') || os.base(recipe) != 'PKGBUILD.vile' {
		return error('requires a checked native SDK, a PKGBUILD.vile and a new external work directory')
	}
	headers := root + '/usr/include/c++/14.2.0'
	triple := arch + '-linux-musl'
	runtime := root + '/usr/lib/gcc/' + triple + '/14.2.0'
	if !os.is_file(headers + '/' + triple + '/bits/c++config.h') || !os.is_file(runtime + '/libgcc_eh.a') {
		return error('the installed SDK must include GCC 14.2.0 headers and startup objects')
	}
	os.mkdir_all(work)!
	os.mkdir_all(work + '/tmp')!
	os.mkdir_all(work + '/cxx-link')!
	os.mkdir_all(work + '/artifacts')!
	checked(['cp', '-a', '--', os.dir(recipe), work + '/recipe'])!
	mut receipts := []string{}
	// Sources are captured before vpac creates its temporary build workspace.
	for path in os.walk_ext(work + '/recipe', '') {
		if !os.is_file(path) { continue }
		receipts << sha256.hexhash(os.read_file(path)!) + '  ' + path
	}
	os.write_file(work + '/SOURCE-INPUTS.sha256', receipts.join('\n') + '\n')!
	for name in os.ls(runtime)! {
		if name.ends_with('.a') || name.ends_with('.o') {
			os.symlink(runtime + '/' + name, work + '/cxx-link/' + name)!
		}
	}
	os.setenv('VPAC_TARGET_ARCH', arch, true)
	os.setenv('VPAC_MAKEPKG_ROOT', root, true)
	os.setenv('VPAC_MAKEPKG_DB', client + '/db', true)
	os.setenv('TMPDIR', work + '/tmp', true)
	os.setenv('VINIX_REAL_CC', 'gcc-14', true)
	os.setenv('VINIX_REAL_CXX', 'g++-14', true)
	os.setenv('MAKEFLAGS', '-j2', true)
	flags := ['-B' + os.quoted_path(work + '/cxx-link/'), '-isystem ' + os.quoted_path(headers),
		'-isystem ' + os.quoted_path(headers + '/' + triple),
		'-isystem ' + os.quoted_path(headers + '/backward'), '-L' + os.quoted_path(work + '/cxx-link'),
		'-L' + os.quoted_path(root + '/usr/lib'), '-Wl,--push-state,--no-as-needed,-lgcc_s,--pop-state']
	os.setenv('CXXFLAGS', flags.join(' '), true)
	manifest := work + '/packages'
	checked(['vpac', '--native-build', work + '/recipe/PKGBUILD.vile', manifest])!
	mut outputs := []string{}
	for input in os.read_lines(manifest)! {
		if !input.ends_with('.pkg.tar.zst') || !os.is_file(input) {
			return error('invalid package in the native build manifest: ' + input)
		}
		checked(['archive-pages', arch, input])!
		output := work + '/artifacts/' + os.base(input)
		os.cp(input, output)!
		outputs << sha256.hexhash(os.read_file(output)!) + '  ' + os.base(output)
	}
	if outputs.len == 0 { return error('native build produced no packages') }
	os.write_file(work + '/artifacts/SHA256SUMS', outputs.join('\n') + '\n')!
	println('Checked packages retained in ' + work + '/artifacts')
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: kde-build RECIPE SDK_CLIENT NEW_EXTERNAL_WORK')
		exit(2)
	}
	build(os.real_path(os.args[1]), os.real_path(os.args[2]), os.abs_path(os.args[3])) or {
		eprintln(err)
		exit(1)
	}
}
