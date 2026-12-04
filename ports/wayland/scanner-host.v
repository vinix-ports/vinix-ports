// Bootstrap the matching native scanner before cross-building Wayland itself.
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
	if os.exists(work) || !os.is_file(source + '/src/scanner.c') {
		return error('requires the checked Wayland source and a new native workspace')
	}
	os.mkdir_all(work)!
	prefix := work + '/prefix'
	mut command := ['env']
	for key in ['CC', 'CXX', 'CFLAGS', 'CXXFLAGS', 'CPPFLAGS', 'LDFLAGS', 'CPATH', 'C_INCLUDE_PATH',
		'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'PKG_CONFIG_PATH', 'PKG_CONFIG_LIBDIR',
		'PKG_CONFIG_SYSROOT_DIR', 'CMAKE_TOOLCHAIN_FILE'] {
		command << ['-u', key]
	}
	command << ['meson', 'setup', '--wrap-mode=nofallback', '--prefix=' + prefix, '--libdir=lib',
		'-Dlibraries=false', '-Dscanner=true', '-Dtests=false', '-Ddocumentation=false',
		'-Ddtd_validation=false', work + '/build', source]
	checked(command)!
	checked(['meson', 'compile', '-C', work + '/build', '-j2'])!
	checked(['meson', 'install', '--no-rebuild', '-C', work + '/build'])!
	version := os.exec([prefix + '/bin/wayland-scanner', '--version'])
	if version.exit_code != 0 || version.output.trim_space() != 'wayland-scanner 1.26.0' {
		return error('native scanner version mismatch: ' + version.output)
	}
	path := (prefix + '/lib/pkgconfig').replace('\\', '\\\\').replace("'", "\\'")
	os.write_file(work + '/native.ini', "[built-in options]\npkg_config_path = ['" + path + "']\n")!
	println('Checked native Wayland scanner: ' + version.output.trim_space())
}

fn main() {
	if os.args.len != 3 {
		eprintln('usage: scanner-host WAYLAND_SOURCE NEW_NATIVE_WORK')
		exit(2)
	}
	build(os.real_path(os.args[1]), os.abs_path(os.args[2])) or {
		eprintln(err)
		exit(1)
	}
}
