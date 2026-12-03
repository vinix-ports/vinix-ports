// Build only the upstream syntax indexer against the checked native Qt kit.
module main

import os

fn checked(args []string) ! {
	mut child := os.new_process(args[0])
	child.set_args(args[1..])
	child.run()
	child.wait()
	defer { child.close() }
	if child.code != 0 { return error('${args[0]} exited ${child.code}') }
}

fn build(source string, work string) ! {
	host := os.getenv('QT_HOST_PATH')
	if !os.is_abs_path(host) || !os.is_file(source + '/src/indexer/katehighlightingindexer.cpp') {
		return error('requires the verified syntax-highlighting source and native QT_HOST_PATH')
	}
	version := os.exec([host + '/libexec/moc', '--version'])
	if version.exit_code != 0 || version.output.trim_space() != 'moc 6.12.1' {
		return error('expected the matching native Qt 6.12.1 tools')
	}
	os.mkdir_all(work)!
	quoted_source := source.replace('\\', '\\\\').replace('"', '\\"').replace('$', '\\$')
	project := r'cmake_minimum_required(VERSION 3.30)
project(kate_indexer_host LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
find_package(Qt6 6.12.1 EXACT REQUIRED COMPONENTS Core)
set(source "@SOURCE@")
add_executable(katehighlightingindexer
  "${source}/src/indexer/katehighlightingindexer.cpp"
  "${source}/src/lib/worddelimiters.cpp")
target_link_libraries(katehighlightingindexer PRIVATE Qt6::Core)
'
	os.write_file(work + '/CMakeLists.txt', project.replace('@SOURCE@', quoted_source))!
	mut args := ['env']
	for key in ['CC', 'CXX', 'CFLAGS', 'CXXFLAGS', 'CPPFLAGS', 'LDFLAGS', 'CPATH', 'C_INCLUDE_PATH',
		'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'PKG_CONFIG_PATH', 'PKG_CONFIG_SYSROOT_DIR',
		'PKG_CONFIG_LIBDIR', 'CMAKE_TOOLCHAIN_FILE'] {
		args << ['-u', key]
	}
	args << ['cmake', '-S', work, '-B', work + '/build', '-G', 'Ninja',
		'-DCMAKE_CXX_COMPILER=/usr/bin/c++', '-DCMAKE_BUILD_TYPE=Release',
		'-DQt6_DIR=' + host + '/lib/cmake/Qt6']
	checked(args)!
	checked(['cmake', '--build', work + '/build', '--parallel', '2'])!
	if !os.is_file(work + '/build/katehighlightingindexer') {
		return error('native syntax indexer was not built')
	}
}

fn main() {
	if os.args.len != 3 {
		eprintln('usage: indexer-host SOURCE NEW_WORK')
		exit(2)
	}
	build(os.real_path(os.args[1]), os.abs_path(os.args[2])) or {
		eprintln(err)
		exit(1)
	}
}
