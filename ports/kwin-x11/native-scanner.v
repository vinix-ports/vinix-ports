// Keep the build host's protocol generator separate from the target SDK ABI.
module main

import os

fn native(args []string) !string {
	mut command := ['env']
	for key in ['CC', 'CXX', 'CFLAGS', 'CXXFLAGS', 'CPPFLAGS', 'LDFLAGS', 'CPATH', 'C_INCLUDE_PATH',
		'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'LD_LIBRARY_PATH', 'PKG_CONFIG_PATH', 'PKG_CONFIG_LIBDIR',
		'PKG_CONFIG_SYSROOT_DIR', 'CMAKE_TOOLCHAIN_FILE', 'CMAKE_PREFIX_PATH', 'QT_HOST_PATH',
		'KF6_HOST_TOOLING'] {
		command << ['-u', key]
	}
	command << args
	r := os.exec(command)
	if r.exit_code != 0 { return error(args[0] + ': ' + r.output) }
	return r.output
}

fn main() {
	assert os.args.len == 5, 'usage: native-scanner UPSTREAM_TOOLS NEW_BUILD NATIVE_QT TARGET_SDK'
	source, build, qt, sdk := os.abs_path(os.args[1]), os.abs_path(os.args[2]), os.abs_path(os.args[3]), os.abs_path(os.args[4])
	assert os.is_file(source + '/qtwaylandscanner.cpp')
	assert os.is_file(qt + '/lib/cmake/Qt6Core/Qt6CoreConfig.cmake')
	print(native(['cmake', '-S', source, '-B', build, '-G', 'Ninja', '-DCMAKE_CXX_COMPILER=/usr/bin/c++',
		'-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_BUILD_RPATH=' + qt + '/lib',
		'-DCMAKE_PREFIX_PATH=' + qt, '-DECM_DIR=' + sdk + '/usr/share/ECM/cmake'])!)
	print(native(['cmake', '--build', build, '--parallel', '2'])!)
	header := native([build + '/qtwaylandscanner_kde', 'server-header',
		sdk + '/usr/share/wayland/wayland.xml'])!
	for expected in ['namespace QtWaylandServer', 'wl_surface(', 'send_enter('] {
		assert header.contains(expected), 'native generator omitted the core Wayland surface API: ' + expected
	}
	os.write_file(build + '/checked-wayland-server.h', header)!
	println('Native KWin protocol generator runs and emits the core Wayland surface API using the host Qt ABI')
}
