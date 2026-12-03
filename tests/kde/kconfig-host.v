// Verify that a cross-CMake consumer executes the exported native generator.
module main

import os

fn checked(args []string) !string {
	result := os.exec(args)
	if result.exit_code != 0 { return error(args.str() + ': ' + result.output) }
	return result.output
}

fn check(arch string, sdk string, tooling string, source string, work string) ! {
	if arch !in ['x86_64', 'aarch64'] || [sdk, tooling, source, work].any(!os.is_abs_path(it))
		|| os.exists(work) {
		return error('expected ARCH ABSOLUTE_SDK NATIVE_EXPORTS KCONFIG_SOURCE NEW_STATE')
	}
	os.mkdir_all(work)!
	for name in ['test1.kcfg', 'test1.kcfgc'] {
		os.cp(os.join_path(source, 'autotests/kconfig_compiler', name), os.join_path(work, name))!
	}
	os.write_file(os.join_path(work, 'CMakeLists.txt'), r'cmake_minimum_required(VERSION 3.30)
project(kconfig_host_probe NONE)
if(NOT CMAKE_CROSSCOMPILING OR NOT KF6_HOST_TOOLING)
  message(FATAL_ERROR "The consumer must use the cross toolchain and native exports")
endif()
include("${KF6_HOST_TOOLING}/KF6Config/KF6ConfigCompilerTargets.cmake")
add_custom_target(generate ALL
  COMMAND KF6::kconfig_compiler -d "${CMAKE_CURRENT_BINARY_DIR}"
    "${CMAKE_CURRENT_SOURCE_DIR}/test1.kcfg"
    "${CMAKE_CURRENT_SOURCE_DIR}/test1.kcfgc"
  VERBATIM)
')!
	os.chdir(work)!
	os.setenv('VPAC_TARGET_ARCH', arch, true)
	os.setenv('VPAC_MAKEPKG_ROOT', sdk, true)
	os.setenv('KF6_HOST_TOOLING', tooling, true)
	os.unsetenv('VINIX_CMAKE_CHECKPOINT')
	print(checked(['vinix-cmake', work, os.join_path(work, 'build')])!)
	print(checked(['cmake', '--build', 'build', '--parallel', '2'])!)
	for name in ['test1.h', 'test1.cpp'] {
		if os.file_size(os.join_path(work, 'build', name)) == 0 {
			return error('native generator did not produce ' + name)
		}
	}
	println(arch + ': cross-CMake consumer used the native KConfig generator')
}

fn main() {
	if os.args.len != 6 {
		eprintln('usage: kconfig-host ARCH ABSOLUTE_SDK NATIVE_EXPORTS KCONFIG_SOURCE NEW_STATE')
		exit(2)
	}
	check(os.args[1], os.args[2], os.args[3], os.args[4], os.args[5]) or {
		eprintln(err)
		exit(1)
	}
}
