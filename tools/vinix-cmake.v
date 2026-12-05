// Configure a Ninja build against the installed target SDK. Programs run during
// the build are host tools, except explicit target probes through vinix-run.
module main

import os

fn cmake_value(value string) string {
	return '"' + value.replace('\\', '\\\\').replace('"', '\\"').replace('$', '\\$') + '"'
}

fn compare_sources(source string, saved_source string, root string) ! {
	style := os.join_path(source, '.clang-format')
	saved_style := os.join_path(saved_source, '.clang-format')
	module_file := os.join_path(root, 'usr/share/ECM/kde-modules/KDEClangFormat.cmake')
	if !os.exists(style) && !os.is_link(style) && os.is_file(saved_style)
		&& !os.is_link(saved_style) && os.is_file(module_file)
		&& os.read_file(saved_style)!.contains('This file got automatically created by ECM, do not edit') {
		// ECM creates this source-side file during configure. Reproduce it from
		// the freshly verified SDK instead of excluding it from the comparison
		// or trusting a cached file that could contain arbitrary changes.
		original := os.getwd()
		os.chdir(source)!
		result := os.exec(['cmake', '-P', module_file])
		os.chdir(original)!
		if result.exit_code != 0 {
			return error('cannot reproduce ECM formatting configuration: ' + result.output)
		}
	}
	comparison := os.exec(['diff', '-qr', '--no-dereference', source, saved_source])
	if comparison.exit_code != 0 {
		return error('checkpoint sources differ from the verified recipe inputs: ${comparison.output}')
	}
}

// Reuse a completed build only after comparing its patched source with the
// newly checksum-verified source and checking the original target toolchain.
fn checkpoint_paths(source string, build string, root string, arch string) !(string, string) {
	checkpoint := os.getenv('VINIX_CMAKE_CHECKPOINT')
	if checkpoint == '' { return source, build }
	if !os.is_abs_path(checkpoint) || os.exists(build) || os.is_link(build) {
		return error('CMake checkpoint requires an absolute saved source root and a new build path')
	}
	saved_source := os.join_path(checkpoint, os.base(os.real_path(source)))
	saved_build := os.join_path(checkpoint, os.base(build))
	toolchain := os.read_file(saved_build + '.vinix-toolchain.cmake')!
	if !toolchain.contains('set(CMAKE_SYSTEM_PROCESSOR ' + arch + ')\n')
		|| !toolchain.contains('set(CMAKE_SYSROOT ' + cmake_value(root) + ')\n')
		|| !os.is_file(os.join_path(saved_build, 'CMakeCache.txt')) {
		return error('checkpoint target architecture or SDK differs from this build')
	}
	compare_sources(os.real_path(source), saved_source, root)!
	// Configure at the original absolute path; downstream recipe commands can
	// build, check and install through the new workspace's directory link.
	os.symlink(saved_build, build)!
	println('Reusing verified CMake source and objects from ${checkpoint}')
	return saved_source, saved_build
}

fn setup(args []string) ! {
	if args.len < 2 {
		return error('usage: vinix-cmake SOURCE_DIR BUILD_DIR [CMAKE_OPTION ...]')
	}
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	arch := os.getenv_opt('VPAC_TARGET_ARCH') or { os.uname().machine }
	if arch !in ['x86_64', 'aarch64'] || !os.is_abs_path(root)
		|| !os.is_file(os.join_path(root, 'lib', 'ld-musl-' + arch + '.so.1')) {
		return error('vinix-cmake requires a matching ${arch} musl SDK in VPAC_MAKEPKG_ROOT')
	}
	source, build := checkpoint_paths(args[0], args[1], root, arch)!
	mut lines := ['set(CMAKE_SYSTEM_NAME Linux)', 'set(CMAKE_SYSTEM_PROCESSOR ' + arch + ')',
		'set(CMAKE_SYSROOT ' + cmake_value(root) + ')', 'set(CMAKE_FIND_ROOT_PATH ' +
			cmake_value(root) + ')', 'set(CMAKE_FIND_ROOT_PATH_MODE_PROGRAM NEVER)',
		'set(CMAKE_FIND_ROOT_PATH_MODE_LIBRARY ONLY)', 'set(CMAKE_FIND_ROOT_PATH_MODE_INCLUDE ONLY)',
		'set(CMAKE_FIND_ROOT_PATH_MODE_PACKAGE ONLY)',
		'if(NOT DEFINED CMAKE_C_COMPILER)\n  set(CMAKE_C_COMPILER vinix-cc)\nendif()',
		'if(NOT DEFINED CMAKE_CXX_COMPILER)\n  set(CMAKE_CXX_COMPILER vinix-c++)\nendif()',
		'set(CMAKE_CROSSCOMPILING_EMULATOR vinix-run)']
	prefix := os.getenv('CROSS_COMPILE')
	for name in ['ar', 'ranlib', 'strip', 'nm', 'objcopy', 'objdump'] {
		path := os.find_abs_path_of_executable(prefix + name)!
		lines << 'set(CMAKE_' + name.to_upper() + ' ' + cmake_value(path) + ')'
	}
	path := os.abs_path(build) + '.vinix-toolchain.cmake'
	os.write_file(path, lines.join('\n') + '\n')!
	for name in ['CPATH', 'C_INCLUDE_PATH', 'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'PKG_CONFIG_PATH'] {
		os.unsetenv(name)
	}
	os.setenv('PKG_CONFIG_SYSROOT_DIR', root, true)
	os.setenv('PKG_CONFIG_LIBDIR', os.join_path(root, 'usr/lib/pkgconfig') + ':' +
		os.join_path(root, 'usr/share/pkgconfig'), true)
	mut options := ['-S', source, '-B', build, '-G', 'Ninja', '-DCMAKE_TOOLCHAIN_FILE=' + path,
		'-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_INSTALL_PREFIX=/usr', '-DCMAKE_INSTALL_LIBDIR=lib']
	if tooling := os.getenv_opt('KF6_HOST_TOOLING') {
		if !os.is_abs_path(tooling)
			|| !os.is_file(os.join_path(tooling, 'KF6Config/KF6ConfigCompilerTargets.cmake')) {
			return error('KF6_HOST_TOOLING must name the checked native KConfig CMake exports')
		}
		options << '-DKF6_HOST_TOOLING=' + tooling
		// KAuth's find_file follows CMAKE_FIND_ROOT_PATH_MODE_INCLUDE. Its
		// generator is a host executable, so pass the checked exports directly
		// while keeping target header and library lookup confined to the SDK.
		auth_exports := os.join_path(tooling, 'KF6Auth/KF6AuthToolsTargets.cmake')
		if os.is_file(auth_exports) {
			options << '-DKAUTH_TARGETSFILE:FILEPATH=' + auth_exports
		}
	}
	if log := os.getenv_opt('VINIX_LINK_LOG') {
		if !os.is_abs_path(log) {
			return error('VINIX_LINK_LOG must be an absolute path')
		}
		timer := os.find_abs_path_of_executable('time')!
		// GNU time records peak resident KiB, wall seconds, exit code and the link command.
		launcher := timer + ';-a;-o;' + log + ';-f;%M\t%e\t%x\t%C'
		options << ['-DCMAKE_C_LINKER_LAUNCHER=' + launcher, '-DCMAKE_CXX_LINKER_LAUNCHER=' + launcher]
	}
	options << args[2..]
	os.execvp('cmake', options)!
}

fn main() {
	if os.args.len == 5 && os.args[1] == '--compare-sources' {
		compare_sources(os.real_path(os.args[2]), os.real_path(os.args[3]), os.real_path(os.args[4])) or {
			eprintln(err)
			exit(1)
		}
		println('Complete source comparison passed')
		return
	}
	setup(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
