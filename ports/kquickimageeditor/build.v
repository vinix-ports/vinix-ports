module main

import os

fn checked(args []string) ! {
	r := os.exec(args)
	print(r.output)
	if r.exit_code != 0 { return error('command failed: ' + args[0]) }
}

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	arch := os.getenv_opt('VPAC_TARGET_ARCH') or { os.uname().machine }
	qt := os.getenv('QT_HOST_PATH')
	assert arch in ['x86_64', 'aarch64'] && os.is_abs_path(root) && os.is_abs_path(qt)
	gcc := root + '/usr/lib/gcc/' + arch + '-linux-musl/14.2.0'
	assert os.is_file(gcc + '/crtbeginS.o'), 'matching target GCC startup objects are required'
	// Like the Firefox build, Clang uses the released target C++ headers and
	// startup objects. This upstream release needs Clang with our GCC 14 SDK.
	mut flags := '--gcc-install-dir=' + gcc + ' ' + os.getenv('CXXFLAGS')
	if arch == 'x86_64' {
		// Chimera disables the higher SIMD targets for this release's stackblur.
		flags += ' -DHWY_COMPILE_ONLY_STATIC'
	}
	link := '-Wl,--eh-frame-hdr -Wl,-rpath-link,' + root + '/usr/lib -Wl,-z,max-page-size=16384'
	checked(['vinix-cmake', 'kquickimageeditor-0.7.0.1', 'build', '-DCMAKE_CXX_COMPILER=clang++',
		'-DCMAKE_CXX_COMPILER_TARGET=' + arch + '-unknown-linux-musl', '-DCMAKE_CXX_FLAGS=' + flags,
		'-DQT_HOST_PATH=' + qt, '-DBUILD_SHARED_LIBS=ON', '-DBUILD_TESTING=ON', '-DBUILD_QCH=OFF',
		'-DCMAKE_EXE_LINKER_FLAGS=' + link, '-DCMAKE_SHARED_LINKER_FLAGS=' + link,
		'-DCMAKE_MODULE_LINKER_FLAGS=' + link, '-DKDE_INSTALL_USE_QT_SYS_PATHS=OFF',
		'-DKDE_INSTALL_QTPLUGINDIR=lib/qt6/plugins', '-DKDE_INSTALL_QMLDIR=lib/qt6/qml'])!
	checked(['cmake', '--build', 'build', '--parallel', '2'])!
}
