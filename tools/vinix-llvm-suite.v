// Build a co-installable LLVM/Clang/LLD suite from checksum-verified sources.
module main

import os
import strconv

fn checked(args []string) ! {
	println('+ ' + args.map(os.quoted_path(it)).join(' '))
	mut child := os.new_process(args[0])
	child.set_args(args[1..])
	child.run()
	child.wait()
	defer { child.close() }
	if child.code != 0 { return error('${args[0]} exited ${child.code}') }
}

fn prepare(source string) ! {
	// Chimera's musl thread-stack fix, also carried by Alpine llvm19:
	// https://github.com/chimera-linux/cports/blob/8c0359f31b9d888e59ced0320e93ca8ad79ba1f9/main/llvm/patches/0010-always-set-a-larger-stack-size-explicitly.patch
	// Alpine's AArch64 executable-page fix, at a7de3e63cc8015474a4feadd8bb7c0ecc097b1fa.
	// Guard the exact edited lines so upstream changes cannot silently lose a fix.
	files := ['llvm/lib/Support/Threading.cpp', 'llvm/lib/Support/Unix/Memory.inc']
	before := ["#if defined(__APPLE__)\n  // Darwin's default stack size",
		'#if defined(__FreeBSD__) || defined(__powerpc__)\n']
	after := ["#if 1\n  // Darwin's default stack size",
		'#if defined(__FreeBSD__) || defined(__powerpc__) || (defined(__linux__) && defined(__aarch64__))\n']
	for i, relative in files {
		path := source + '/' + relative
		text := os.read_file(path)!
		if text.count(before[i]) != 1 {
			return error('LLVM musl patch context changed: ' + relative)
		}
		os.write_file(path, text.replace_once(before[i], after[i]))!
	}
}

fn jobs() int {
	mut available := u64(0)
	for line in os.read_lines('/proc/meminfo') or { []string{} } {
		if line.starts_with('MemAvailable:') {
			available = (line.fields()[1].u64()) * 1024
		}
	}
	// Respect a container limit as well as the host's available memory.
	limit := (os.read_file('/sys/fs/cgroup/memory.max') or { 'max' }).trim_space()
	if limit != 'max' {
		current := (os.read_file('/sys/fs/cgroup/memory.current') or { '0' }).trim_space().u64()
		maximum := limit.u64()
		if maximum > current && maximum - current < available { available = maximum - current }
	}
	mut count := int(available / (3 * 1024 * 1024 * 1024)) - 1
	if count < 1 { count = 1 }
	if count > 4 { count = 4 }
	return count
}

fn host_tools(source string, state string, count int) ! {
	host := os.join_path(state, 'host')
	// The native generators must never inherit the target sysroot or musl flags.
	mut configure := ['env']
	for key in ['CC', 'CXX', 'CFLAGS', 'CXXFLAGS', 'CPPFLAGS', 'LDFLAGS', 'CPATH', 'C_INCLUDE_PATH',
		'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'PKG_CONFIG_PATH', 'PKG_CONFIG_LIBDIR',
		'PKG_CONFIG_SYSROOT_DIR', 'CMAKE_TOOLCHAIN_FILE'] {
		configure << ['-u', key]
	}
	configure << ['cmake', '-S', source + '/llvm', '-B', host, '-G', 'Ninja',
		'-DCMAKE_C_COMPILER=/usr/bin/cc', '-DCMAKE_CXX_COMPILER=/usr/bin/c++',
		'-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_C_FLAGS_RELEASE=-O1 -g0 -DNDEBUG',
		'-DCMAKE_CXX_FLAGS_RELEASE=-O1 -g0 -DNDEBUG', '-DLLVM_ENABLE_PROJECTS=clang;clang-tools-extra',
		'-DLLVM_TARGETS_TO_BUILD=Native', '-DLLVM_INCLUDE_TESTS=OFF', '-DLLVM_INCLUDE_BENCHMARKS=OFF',
		'-DLLVM_INCLUDE_EXAMPLES=OFF', '-DLLVM_INCLUDE_DOCS=OFF', '-DLLVM_ENABLE_ZLIB=OFF',
		'-DLLVM_ENABLE_ZSTD=OFF', '-DLLVM_ENABLE_LIBXML2=OFF', '-DLLVM_ENABLE_FFI=OFF',
		'-DLLVM_ENABLE_TERMINFO=OFF', '-DLLVM_ENABLE_LIBEDIT=OFF', '-DLLVM_ENABLE_CURL=OFF',
		'-DLLVM_USE_LINKER=lld', '-DLLVM_PARALLEL_LINK_JOBS=1']
	checked(configure)!
	graph := os.exec(['ninja', '-C', host, '-t', 'targets', 'all'])
	if graph.exit_code != 0 { return error('cannot inspect native generator targets') }
	mut targets := ['llvm-tblgen', 'clang-tblgen', 'llvm-config']
	for tool in ['clang-pseudo-gen', 'clang-tidy-confusable-chars-gen'] {
		if graph.output.split_into_lines().any(it.starts_with(tool + ':')) { targets << tool }
	}
	checked(['cmake', '--build', host, '--parallel', count.str(), '--target', ...targets])!
}

fn build(version string, input string, state string) ! {
	arch := os.getenv('VPAC_TARGET_ARCH')
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	if arch !in ['x86_64', 'aarch64'] || !os.is_abs_path(root) {
		return error('requires a target SDK and architecture')
	}
	os.mkdir_all(state)!
	identity := version + '\n' + arch + '\n' + root + '\n'
	stamp := os.join_path(state, 'identity')
	source := os.join_path(state, 'source')
	if os.exists(stamp) {
		if os.read_file(stamp)! != identity {
			return error('saved LLVM build uses a different SDK or release')
		}
		checked(['diff', '-qr', '--no-dereference', input, source])!
		os.rmdir_all(input)!
	} else {
		if os.exists(source) {
			return error('unidentified saved LLVM source; preserve it for inspection')
		}
		os.mv(input, source)!
		os.write_file(stamp, identity)!
	}
	count := jobs()
	println('LLVM ${version}: ${count} compile jobs and one link job; saved state ${state}')
	host_tools(source, state, count)!
	native := os.join_path(state, 'host/bin')
	backend := if arch == 'x86_64' { 'X86' } else { 'AArch64' }
	mut options := [source + '/llvm', state + '/target',
		'-DCMAKE_INSTALL_PREFIX=/usr/lib/llvm-' + version.all_before('.'),
		'-DCMAKE_C_FLAGS_RELEASE=-O1 -g0 -DNDEBUG', '-DCMAKE_CXX_FLAGS_RELEASE=-O1 -g0 -DNDEBUG',
		'-DCMAKE_INSTALL_RPATH=$ORIGIN/../lib', '-DCMAKE_INSTALL_RPATH_USE_LINK_PATH=OFF',
		'-DCMAKE_EXE_LINKER_FLAGS=-Wl,--eh-frame-hdr', '-DCMAKE_SHARED_LINKER_FLAGS=-Wl,--eh-frame-hdr',
		'-DCMAKE_MODULE_LINKER_FLAGS=-Wl,--eh-frame-hdr',
		'-DLLVM_ENABLE_PROJECTS=clang;clang-tools-extra;lld', '-DLLVM_TARGETS_TO_BUILD=all',
		'-DLLVM_NATIVE_ARCH=' + backend, '-DLLVM_HOST_TRIPLE=' + arch + '-linux-musl',
		'-DLLVM_DEFAULT_TARGET_TRIPLE=' + arch + '-linux-musl',
		'-DLLVM_TABLEGEN=' + native + '/llvm-tblgen',
		'-DLLVM_HEADERS_TABLEGEN=' + native + '/llvm-tblgen',
		'-DCLANG_TABLEGEN=' + native + '/clang-tblgen',
		'-DLLVM_CONFIG_PATH=' + native + '/llvm-config', '-DLLVM_NATIVE_TOOL_DIR=' + native,
		'-DLLVM_USE_LINKER=lld', '-DLLVM_PARALLEL_LINK_JOBS=1', '-DLLVM_BUILD_LLVM_DYLIB=ON',
		'-DLLVM_LINK_LLVM_DYLIB=ON', '-DCLANG_LINK_CLANG_DYLIB=ON', '-DBUILD_SHARED_LIBS=OFF',
		'-DLLVM_ENABLE_EH=ON', '-DLLVM_ENABLE_RTTI=ON', '-DLLVM_ENABLE_FFI=ON',
		'-DFFI_INCLUDE_DIR=' + root + '/usr/include', '-DLLVM_ENABLE_ZLIB=FORCE_ON',
		'-DLLVM_ENABLE_ZSTD=FORCE_ON', '-DLLVM_ENABLE_LIBXML2=FORCE_ON', '-DLLVM_ENABLE_TERMINFO=ON',
		'-DLLVM_ENABLE_LIBEDIT=OFF', '-DLLVM_ENABLE_CURL=OFF', '-DLLVM_INCLUDE_TESTS=OFF',
		'-DLLVM_INCLUDE_BENCHMARKS=OFF', '-DLLVM_INCLUDE_EXAMPLES=OFF', '-DLLVM_INCLUDE_DOCS=OFF',
		'-DLLVM_APPEND_VC_REV=OFF', '-DLLVM_ENABLE_ASSERTIONS=OFF',
		'-DCLANG_DEFAULT_CXX_STDLIB=libstdc++', '-DCLANG_DEFAULT_RTLIB=libgcc',
		'-DCLANG_DEFAULT_LINKER=lld', '-DCLANG_DEFAULT_UNWINDLIB=libgcc']
	for tool in ['clang-pseudo-gen', 'clang-tidy-confusable-chars-gen'] {
		if os.is_file(native + '/' + tool) {
			key := if tool == 'clang-pseudo-gen' {
				'CLANG_PSEUDO_GEN'
			} else {
				'CLANG_TIDY_CONFUSABLE_CHARS_GEN'
			}
			options << '-D' + key + '=' + native + '/' + tool
		}
	}
	checked(['vinix-cmake', ...options])!
	checked(['cmake', '--build', state + '/target', '--parallel', count.str()])!
}

fn target_command(state string, tool string, args []string) []string {
	return ['vinix-run', '--library-path', state + '/target/lib', state + '/target/bin/' + tool,
		...args]
}

fn check_suite(version string, state string) ! {
	for tool in ['clang', 'clang++', 'ld.lld', 'clangd', 'llvm-ar', 'llvm-config'] {
		args := target_command(state, tool, ['--version'])
		report := os.exec(args)
		println(report.output)
		if report.exit_code != 0 || !report.output.contains(version) {
			return error('${tool} failed its target version check')
		}
	}
	// Clang and LLD are target programs, both explicitly run with the SDK loader.
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	arch := os.getenv('VPAC_TARGET_ARCH')
	wrapper := state + '/llvm-target-ld'
	// The saved link points into the previous disposable recipe workspace.
	// os.exists follows that now-dangling link; check the link itself first.
	if os.is_link(wrapper) { os.rm(wrapper)! }
	if os.exists(wrapper) { return error('expected a launcher symlink at ' + wrapper) }
	os.symlink(os.executable(), wrapper)!
	os.setenv('VINIX_LLVM_LINK_STATE', state, true)
	for language in ['c', 'cpp'] {
		code := if language == 'c' {
			'#include <stdio.h>\nint main(void) { puts("LLVM C PASS"); return 0; }\n'
		} else {
			'#include <stdexcept>\n#include <vector>\nint main() { try { std::vector<int>().at(0); } catch (const std::out_of_range&) { return 0; } return 1; }\n'
		}
		source := state + '/probe.' + language
		output := state + '/probe-' + language
		os.write_file(source, code)!
		compiler := if language == 'c' { 'clang' } else { 'clang++' }
		mut args := ['-fintegrated-cc1',
			'-resource-dir=' + state + '/target/lib/clang/' + version.all_before('.'),
			'--sysroot=' + root,
			'--gcc-install-dir=' + root + '/usr/lib/gcc/' + arch + '-linux-musl/14.2.0',
			'--ld-path=' + wrapper, '-Wl,--eh-frame-hdr', '-Wl,-rpath-link,' + root + '/usr/lib']
		if arch == 'aarch64' { args << '-Wl,-z,max-page-size=16384' }
		if language == 'cpp' {
			// SDK GCC installs its headers under /usr/include/c++, outside its libdir.
			headers := root + '/usr/include/c++/14.2.0'
			args << ['-isystem', headers, '-isystem', headers + '/' + arch + '-linux-musl', '-isystem',
				headers + '/backward']
		}
		// LLVM 17–19 disables integrated cc1 when compilation and linking are
		// in the same driver invocation. Keep them separate so the explicit SDK
		// loader is never mistaken for the compiler subprocess.
		object := output + '.o'
		checked(target_command(state, compiler, [...args, '-c', source, '-o', object]))!
		checked(target_command(state, compiler, [...args, object, '-o', output]))!
		checked(['vinix-run', output])!
	}
	os.write_file(state + '/checked', version + '\n')!
}

fn install(version string, state string, destination string) ! {
	if os.read_file(state + '/checked')! != version + '\n' {
		return error('suite checks have not passed')
	}
	os.setenv('DESTDIR', destination, true)
	checked(['cmake', '--install', state + '/target', '--strip'])!
	major := version.all_before('.')
	prefix := '/usr/lib/llvm-' + major
	os.mkdir_all(destination + '/usr/bin')!
	for name in os.ls(destination + prefix + '/bin')! {
		// Existing Mesa development packages own these two llvm-config aliases.
		if name == 'llvm-config' && major in ['17', '19'] { continue }
		os.symlink('../lib/llvm-' + major + '/bin/' + name, destination + '/usr/bin/' + name + '-' + major)!
	}
	license := destination + '/usr/share/licenses/llvm' + major
	os.mkdir_all(license)!
	os.cp(state + '/source/llvm/LICENSE.TXT', license + '/LICENSE.TXT')!
}

fn main() {
	if os.base(os.args[0]) == 'llvm-target-ld' {
		state := os.getenv('VINIX_LLVM_LINK_STATE')
		if !os.is_abs_path(state) {
			eprintln('missing target linker state')
			exit(2)
		}
		args := target_command(state, 'ld.lld', os.args[1..])
		os.execvp(args[0], args[1..]) or {
			eprintln(err)
			exit(1)
		}
		return
	}
	if os.args.len < 4 {
		eprintln('usage: llvm-suite build|check|install VERSION SOURCE|DESTDIR')
		exit(2)
	}
	version := os.args[2]
	major := strconv.atoi(version.all_before('.')) or { exit(2) }
	if major < 17 || major > 23 {
		eprintln('unsupported LLVM major')
		exit(2)
	}
	base := os.getenv_opt('VINIX_LLVM_SUITE_STATE') or { os.abs_path('llvm-state') }
	state := base + '/' + version + '/' + os.getenv('VPAC_TARGET_ARCH')
	match os.args[1] {
		'prepare' {
			prepare(os.args[3]) or {
				eprintln(err)
				exit(1)
			}
		}
		'build' {
			build(version, os.real_path(os.args[3]), state) or {
				eprintln(err)
				exit(1)
			}
		}
		'check' {
			check_suite(version, state) or {
				eprintln(err)
				exit(1)
			}
		}
		'install' {
			install(version, state, os.abs_path(os.args[3])) or {
				eprintln(err)
				exit(1)
			}
		}
		else {
			eprintln('unknown action')
			exit(2)
		}
	}
}
