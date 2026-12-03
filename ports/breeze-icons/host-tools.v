// Compile only Breeze's upstream resource generators against the native Qt kit.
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
	if !os.is_abs_path(host) || os.exists(work) {
		return error('requires a matching native QT_HOST_PATH and a new output directory')
	}
	for tool in ['generate-symbolic-dark', 'qrcAlias'] {
		if !os.is_file(source + '/tools/' + tool + '.cpp') {
			return error('missing upstream resource generator: ' + tool)
		}
	}
	version := os.exec([host + '/libexec/moc', '--version'])
	if version.exit_code != 0 || version.output.trim_space() != 'moc 6.12.1' {
		return error('expected the matching native Qt 6.12.1 tools')
	}
	os.mkdir_all(work)!
	quoted_source := source.replace('\\', '\\\\').replace('"', '\\"').replace('$', '\\$')
	project := r'cmake_minimum_required(VERSION 3.30)
project(breeze_resource_host LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
find_package(Qt6 6.12.1 EXACT REQUIRED COMPONENTS Core)
set(source "@SOURCE@")
foreach(tool generate-symbolic-dark qrcAlias)
  add_executable(${tool} "${source}/tools/${tool}.cpp")
  target_link_libraries(${tool} PRIVATE Qt6::Core)
endforeach()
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
	for tool in ['generate-symbolic-dark', 'qrcAlias'] {
		if !os.is_file(work + '/build/' + tool) {
			return error('native resource generator was not built: ' + tool)
		}
	}
}

fn main() {
	if os.args.len != 3 {
		eprintln('usage: host-tools SOURCE NEW_WORK')
		exit(2)
	}
	build(os.real_path(os.args[1]), os.abs_path(os.args[2])) or {
		eprintln(err)
		exit(1)
	}
}
