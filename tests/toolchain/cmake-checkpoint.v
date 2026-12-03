// Exercise CMake object reuse with a real musl SDK and the build wrappers.
module main

import os

fn checked(args []string) !string {
	r := os.exec(args)
	if r.exit_code != 0 { return error('${args}: ${r.output}') }
	return r.output
}

fn fixture(root string, changed bool) ! {
	os.mkdir_all(os.join_path(root, 'source'))!
	os.write_file(os.join_path(root, 'source/CMakeLists.txt'),
		'cmake_minimum_required(VERSION 3.20)\nproject(checkpoint C)\nadd_library(probe SHARED probe.c)\n')!
	value := if changed { 43 } else { 42 }
	os.write_file(os.join_path(root, 'source/probe.c'), 'int probe(void) { return ${value}; }\n')!
	os.symlink('does-not-exist', os.join_path(root, 'source/fixture-link'))!
}

fn check(arch string, sdk string, work string) ! {
	if arch !in ['x86_64', 'aarch64'] || !os.is_abs_path(sdk) || !os.is_abs_path(work)
		|| os.exists(work) {
		return error('expected ARCH ABSOLUTE_SDK_ROOT NEW_ABSOLUTE_STATE')
	}
	os.setenv('VPAC_TARGET_ARCH', arch, true)
	os.setenv('VPAC_MAKEPKG_ROOT', sdk, true)
	os.unsetenv('VINIX_CMAKE_CHECKPOINT')
	original := os.join_path(work, 'original')
	fixture(original, false)!
	os.chdir(original)!
	checked(['vinix-cmake', 'source', 'build', '-DCMAKE_SHARED_LINKER_FLAGS=-Wl,--no-eh-frame-hdr'])!
	checked(['cmake', '--build', 'build', '--parallel', '2'])!
	if checked(['readelf', '-lW', 'build/libprobe.so'])!.contains('GNU_EH_FRAME') {
		return error('negative fixture unexpectedly has an unwind header')
	}
	object := os.join_path(original, 'build/CMakeFiles/probe.dir/probe.c.o')
	before := checked(['stat', '-c', '%y', object])!
	fresh := os.join_path(work, 'fresh')
	fixture(fresh, false)!
	os.chdir(fresh)!
	os.setenv('VINIX_CMAKE_CHECKPOINT', original, true)
	print(checked(['vinix-cmake', 'source', 'build', '-DCMAKE_SHARED_LINKER_FLAGS=-Wl,--eh-frame-hdr'])!)
	result := checked(['cmake', '--build', 'build', '--parallel', '2'])!
	print(result)
	if !result.contains('Linking C shared library') || result.contains('Building C object')
		|| checked(['stat', '-c', '%y', object])! != before {
		return error('checkpoint did not preserve the compiled object')
	}
	if !checked(['readelf', '-lW', 'build/libprobe.so'])!.contains('GNU_EH_FRAME') {
		return error('relinked library lacks an unwind header')
	}
	bad_source := os.join_path(work, 'different-source')
	fixture(bad_source, true)!
	os.chdir(bad_source)!
	rejected := os.exec(['vinix-cmake', 'source', 'build'])
	if rejected.exit_code == 0 || !rejected.output.contains('checkpoint sources differ')
		|| os.exists('build') || os.is_link('build') {
		return error('changed source was not rejected before creating a build link')
	}
	bad_target := os.join_path(work, 'different-target')
	fixture(bad_target, false)!
	os.chdir(bad_target)!
	os.setenv('VPAC_MAKEPKG_ROOT', sdk + '/', true)
	rejected_target := os.exec(['vinix-cmake', 'source', 'build'])
	if rejected_target.exit_code == 0 || !rejected_target.output.contains('SDK differs')
		|| os.exists('build') || os.is_link('build') {
		return error('different SDK was not rejected before creating a build link')
	}
	println('CMake checkpoint PASS: source comparison, SDK guard, relink with unchanged object, unwind header')
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: cmake-checkpoint ARCH ABSOLUTE_SDK_ROOT NEW_ABSOLUTE_STATE')
		exit(2)
	}
	check(os.args[1], os.args[2], os.args[3]) or {
		eprintln(err)
		exit(1)
	}
}
