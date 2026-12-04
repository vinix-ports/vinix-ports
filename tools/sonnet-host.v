// Build only the upstream Qt Core trigram generator, retaining its checked objects.
module main

import crypto.sha256
import encoding.hex
import os

fn native(args []string) ! {
	mut command := ['env']
	for key in ['CC', 'CXX', 'CFLAGS', 'CXXFLAGS', 'CPPFLAGS', 'LDFLAGS', 'CPATH', 'C_INCLUDE_PATH',
		'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'LD_LIBRARY_PATH', 'PKG_CONFIG_PATH', 'PKG_CONFIG_LIBDIR',
		'PKG_CONFIG_SYSROOT_DIR', 'CMAKE_TOOLCHAIN_FILE', 'CMAKE_PREFIX_PATH', 'QT_HOST_PATH'] {
		command << ['-u', key]
	}
	command << args
	mut process := os.new_process(command[0])
	process.set_args(command[1..])
	process.run()
	process.wait()
	defer { process.close() }
	if process.code != 0 { return error('${args[0]} exited ${process.code}') }
}

fn generate(state string, data string, output string) ! {
	// execute_process writes binary QDataStream output directly to a file.
	script := state + '/generate.cmake'
	os.write_file(script, 'execute_process(COMMAND "${state}/build/bin/parsetrigrams6" "${data}" OUTPUT_FILE "${output}" RESULT_VARIABLE result)\n' +
		'if(NOT result EQUAL 0)\n  message(FATAL_ERROR "Sonnet generator failed")\nendif()\n')!
	native(['cmake', '-P', script])!
}

fn build(state string, qt string) ! {
	for path in [state, qt] {
		if path.contains('"') || path.contains('\n') {
			return error('unsafe native generator path')
		}
	}
	os.mkdir_all(state)!
	archive := state + '/sonnet-6.32.0.tar.xz'
	if !os.is_file(archive) {
		native(['curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--retry', '3',
			'-o', archive + '.part',
			'https://download.kde.org/stable/frameworks/6.32/sonnet-6.32.0.tar.xz'])!
		os.mv(archive + '.part', archive)!
	}
	if sha256.hexhash(os.read_file(archive)!) != 'cae2686b18f41bde6494f353e1dccc5f045e9748b63175a9ff539b3bc93466f1' {
		return error('Sonnet native generator source checksum mismatch')
	}
	source := state + '/sonnet-6.32.0'
	if !os.exists(source) { native(['tar', '-xf', archive, '-C', state])! }
	os.mkdir_all(state + '/project')!
	os.write_file(state + '/project/CMakeLists.txt', 'cmake_minimum_required(VERSION 3.30)\n' +
		'project(SonnetHost LANGUAGES CXX)\nset(CMAKE_CXX_STANDARD 20)\n' +
		'set(CMAKE_RUNTIME_OUTPUT_DIRECTORY "${state}/build/bin")\n' +
		'find_package(Qt6 6.12.1 REQUIRED CONFIG COMPONENTS Core)\n' +
		'add_executable(parsetrigrams6 "${source}/data/parsetrigrams.cpp")\n' +
		'target_link_libraries(parsetrigrams6 PRIVATE Qt6::Core)\n')!
	native(['cmake', '-S', state + '/project', '-B', state + '/build', '-G', 'Ninja',
		'-DCMAKE_CXX_COMPILER=/usr/bin/c++', '-DCMAKE_BUILD_TYPE=Release',
		'-DQt6_DIR=' + qt + '/lib/cmake/Qt6', '-DCMAKE_PREFIX_PATH=' + qt,
		'-DCMAKE_BUILD_RPATH=' + qt + '/lib'])!
	native(['cmake', '--build', state + '/build', '--parallel', '2'])!
	os.mkdir_all(state + '/fixture')!
	os.write_file(state + '/fixture/en_US', 'abc 7\n')!
	generate(state, state + '/fixture', state + '/fixture.map')!
	// One map entry: UTF-16BE "en_US", then one UTF-16BE trigram "abc" ranked 7.
	expected := hex.decode('000000010000000a0065006e005f00550053000000010000000600610062006300000007')!
	if os.read_bytes(state + '/fixture.map')! != expected {
		return error('Sonnet native generator produced an incorrect QDataStream model')
	}
	generate(state, source + '/data/trigrams', state + '/upstream.map')!
	if os.file_size(state + '/upstream.map') < 4096 {
		return error('Sonnet native generator did not produce the upstream language models')
	}
	println('Native Sonnet generator checked a serialized fixture and the complete upstream models')
}

fn main() {
	if os.args.len != 3 {
		eprintln('usage: sonnet-host STATE QT_HOST_PATH')
		exit(2)
	}
	build(os.abs_path(os.args[1]), os.real_path(os.args[2])) or {
		eprintln(err)
		exit(1)
	}
}
