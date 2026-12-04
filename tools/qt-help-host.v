// Add native help generators to the existing matching Qt host tools.
module main

import crypto.sha256
import os

fn checked(args []string) ! {
	println('+ ' + args.map(os.quoted_path(it)).join(' '))
	mut child := os.new_process(args[0])
	child.set_args(args[1..])
	child.run()
	child.wait()
	defer { child.close() }
	if child.code != 0 { return error('${args[0]} exited ${child.code}') }
}

fn native(args []string) ! {
	mut command := ['env']
	for key in ['CC', 'CXX', 'CFLAGS', 'CXXFLAGS', 'CPPFLAGS', 'LDFLAGS', 'CPATH', 'C_INCLUDE_PATH',
		'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'LD_LIBRARY_PATH', 'PKG_CONFIG_PATH', 'PKG_CONFIG_LIBDIR',
		'PKG_CONFIG_SYSROOT_DIR', 'CMAKE_TOOLCHAIN_FILE', 'CMAKE_PREFIX_PATH', 'QT_HOST_PATH'] {
		command << ['-u', key]
	}
	command << args
	checked(command)!
}

fn probe(state string, qt string) ! {
	generator := qt + '/libexec/qhelpgenerator'
	version := os.exec(['env', '-u', 'LD_LIBRARY_PATH', 'QT_QPA_PLATFORM=minimal', generator, '-v'])
	if version.exit_code != 0 || !version.output.contains('6.12.1') {
		return error('native qhelpgenerator version check failed: ' + version.output)
	}
	fixture := state + '/probe'
	os.mkdir_all(fixture)!
	os.write_file(fixture + '/index.html', '<html><body>Vinix native help generator</body></html>\n')!
	os.write_file(fixture + '/help.qhp', '<?xml version="1.0"?>\n' +
		'<QtHelpProject version="1.0"><namespace>org.vinix.hostprobe</namespace>' +
		'<virtualFolder>doc</virtualFolder><filterSection><toc>' +
		'<section title="Vinix" ref="index.html"/></toc><files><file>index.html</file></files>' +
		'</filterSection></QtHelpProject>\n')!
	output := fixture + '/help.qch'
	if os.exists(output) { os.rm(output)! }
	native(['env', 'QT_QPA_PLATFORM=minimal', generator, fixture + '/help.qhp', '-o', output])!
	if !os.read_file(output)!.starts_with('SQLite format 3\x00') {
		return error('native help generator did not create a Qt compressed help database')
	}
	if !os.is_file(qt + '/lib/cmake/Qt6ToolsTools/Qt6ToolsToolsConfig.cmake') {
		return error('missing native Qt Tools CMake exports')
	}
}

fn build(state string, qt string) ! {
	base := os.dir(qt) + '/qtbase-everywhere-src-6.12.1'
	if !os.is_file(base + '/CMakeLists.txt')
		|| !os.is_file(qt + '/lib/cmake/Qt6/Qt6Config.cmake') {
		return error('requires the existing checked Qt 6.12.1 host source and build')
	}
	fingerprint := sha256.hexhash(os.read_file(@FILE)! + '\n' + qt) + '\n'
	marker := state + '/checked.sha256'
	if os.is_file(marker) && os.read_file(marker)! == fingerprint {
		probe(state, qt)!
		return
	}
	// An older helper's state may be restored only under the same Qt bootstrap
	// scripts. Recheck source pins, reconfigure and probe it before reuse.
	if os.is_file(marker) { os.rm(marker)! }
	base_archive := os.dir(qt) + '/qtbase-everywhere-src-6.12.1.tar.xz'
	if sha256.hexhash(os.read_file(base_archive)!) != 'cd837bb9fd631e20439a04eaa0c2f252f19ad92fdf5adf10229d0fbc2fab2d53' {
		return error('native Qt Base source checksum mismatch')
	}
	os.mkdir_all(state)!
	archive := state + '/qttools-everywhere-src-6.12.1.tar.xz'
	if !os.is_file(archive) {
		checked(['curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--retry', '3',
			'-o', archive + '.part',
			'https://download.qt.io/official_releases/qt/6.12/6.12.1/submodules/qttools-everywhere-src-6.12.1.tar.xz'])!
		os.mv(archive + '.part', archive)!
	}
	if sha256.hexhash(os.read_file(archive)!) != '0d3d1a7eba32d1477f36211fb527c2c75f60cb10f3ddc41fdb804fd94147b640' {
		return error('native Qt Tools source checksum mismatch')
	}
	source := state + '/qttools-everywhere-src-6.12.1'
	if !os.exists(source) { checked(['tar', '-xf', archive, '-C', state])! }
	// Upstream omits the generator together with the Help widgets. The actual
	// generator uses Gui and HelpCore, so expose it in this native-only build.
	assistant_cmake := source + '/src/assistant/CMakeLists.txt'
	before := '    add_subdirectory(plugins)\n    return()\nendif()'
	after := '    add_subdirectory(plugins)\n' +
		'    find_package(Qt6Gui 6.12.1 REQUIRED CONFIG)\n' +
		'    add_subdirectory(qhelpgenerator)\n    return()\nendif()'
	text := os.read_file(assistant_cmake)!
	if text.contains(before) {
		os.write_file(assistant_cmake, text.replace_once(before, after))!
	} else if !text.contains(after) {
		return error('native Qt help generator patch does not match the pinned source')
	}
	if output := os.getenv_opt('GITHUB_OUTPUT') {
		mut result := os.open_append(output)!
		result.writeln('qt_tools_state_ready=true')!
		result.close()
	}
	// Reuse the host build tree while enabling SQL and its bundled SQLite
	// driver. Ninja rebuilds objects affected by the changed Qt configuration.
	native(['cmake', '-S', base, '-B', qt, '-DQT_FEATURE_sql=ON', '-DFEATURE_sql_sqlite=ON',
		'-DFEATURE_system_sqlite=OFF'])!
	native(['cmake', '--build', qt, '--target', 'Sql', 'QSQLiteDriverPlugin',
		'QMinimalIntegrationPlugin', '--parallel', '2'])!
	mut options := ['cmake', '-S', source, '-B', state + '/build', '-G', 'Ninja',
		'-DCMAKE_C_COMPILER=/usr/bin/cc', '-DCMAKE_CXX_COMPILER=/usr/bin/c++',
		'-DCMAKE_BUILD_TYPE=Release', '-DQt6_DIR=' + qt + '/lib/cmake/Qt6',
		'-DCMAKE_PREFIX_PATH=' + qt, '-DCMAKE_INSTALL_PREFIX=' + qt, '-DQT_BUILD_TESTS=OFF',
		'-DQT_BUILD_EXAMPLES=OFF', '-DBUILD_WITH_PCH=OFF', '-DQT_FORCE_BUILD_TOOLS=ON',
		'-DFEATURE_assistant=ON', '-DFEATURE_fullqthelp=OFF', '-DFEATURE_designer=OFF',
		'-DFEATURE_clang=OFF', '-DFEATURE_qdoc=OFF', '-DFEATURE_linguist=OFF']
	// These switches affect only the host generator. The target recipe builds
	// the complete Designer, Assistant, widgets-based Help and Linguist tools.
	for component in ['Widgets', 'Quick', 'QuickWidgets', 'Qml', 'QmlLSPrivate', 'PrintSupport',
		'OpenGLWidgets'] {
		options << '-DCMAKE_DISABLE_FIND_PACKAGE_Qt6' + component + '=ON'
	}
	native(options)!
	native(['cmake', '--build', state + '/build', '--target', 'qhelpgenerator', 'qtattributionsscanner',
		'--parallel', '2'])!
	probe(state, qt)!
	os.write_file(marker, fingerprint)!
	println('Native Qt Help generator created and checked a compressed help database')
}

fn main() {
	if os.args.len != 3 {
		eprintln('usage: qt-help-host STATE QT_HOST_PATH')
		exit(2)
	}
	build(os.abs_path(os.args[1]), os.real_path(os.args[2])) or {
		eprintln(err)
		exit(1)
	}
}
