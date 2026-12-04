// Cache native KDE documentation generators without linking target libraries.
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
		'PKG_CONFIG_SYSROOT_DIR', 'CMAKE_TOOLCHAIN_FILE', 'CMAKE_PREFIX_PATH', 'QT_HOST_PATH',
		'KF6_HOST_TOOLING'] {
		command << ['-u', key]
	}
	command << args
	checked(command)!
}

fn source(state string, name string, hash string) !string {
	archive := '${state}/${name}-6.32.0.tar.xz'
	if !os.is_file(archive) {
		checked(['curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--retry', '3',
			'-o', archive + '.part',
			'https://download.kde.org/stable/frameworks/6.32/${name}-6.32.0.tar.xz'])!
		if sha256.hexhash(os.read_file(archive + '.part')!) != hash {
			return error('native generator source checksum mismatch: ' + name)
		}
		os.mv(archive + '.part', archive)!
	}
	if sha256.hexhash(os.read_file(archive)!) != hash {
		return error('cached generator source checksum mismatch: ' + name)
	}
	dir := '${state}/${name}-6.32.0'
	if !os.exists(dir) { checked(['tar', '-xf', archive, '-C', state])! }
	return dir
}

fn configure(source_dir string, build string, prefix string, qt string, args []string) ! {
	native(['cmake', '-S', source_dir, '-B', build, '-G', 'Ninja', '-DCMAKE_C_COMPILER=/usr/bin/cc',
		'-DCMAKE_CXX_COMPILER=/usr/bin/c++', '-DCMAKE_BUILD_TYPE=Release',
		'-DCMAKE_INSTALL_PREFIX=' + prefix, '-DCMAKE_INSTALL_LIBDIR=lib', '-DCMAKE_PREFIX_PATH=' + qt,
		'-DCMAKE_INSTALL_RPATH=${prefix}/lib;${qt}/lib', '-DBUILD_TESTING=OFF', '-DBUILD_QCH=OFF',
		...args])!
}

fn probe(state string) ! {
	version := os.exec(['env', '-u', 'LD_LIBRARY_PATH', state + '/tools/bin/meinproc6', '--version'])
	// Upstream 6.32 still prints its historical application version, "meinproc 5.0".
	// Check the installed framework header as well as running a real transformation.
	header := os.read_file(state + '/tools/include/KF6/KDocTools/kdoctools_version.h')!
	if version.exit_code != 0 || version.output.trim_space() != 'meinproc 5.0'
		|| !header.contains('#define KDOCTOOLS_VERSION_STRING "6.32.0"') {
		return error('native meinproc6 version check failed: ' + version.output)
	}
	cache := state + '/probe/index.cache.bz2'
	os.mkdir_all(os.dir(cache))!
	if os.exists(cache) { os.rm(cache)! }
	native([state + '/tools/bin/meinproc6', '--srcdir', state + '/doctools-build/src', '--cache',
		cache, state + '/kdoctools-6.32.0/src/template.docbook'])!
	if os.file_size(cache) == 0 {
		return error('meinproc6 failed to generate an upstream handbook cache')
	}
	native(['bzip2', '-t', cache])!
	for tool in ['meinproc6', 'docbookl10nhelper', 'checkXML6'] {
		if !os.is_file(state + '/tools/bin/' + tool) {
			return error('missing native tool: ' + tool)
		}
	}
}

fn build(state string, qt string, sdk string, tooling string) ! {
	if !os.is_file(qt + '/lib/cmake/Qt6/Qt6Config.cmake')
		|| !os.is_file(tooling + '/KF6Config/KF6ConfigCompilerTargets.cmake') {
		return error('requires matching native Qt and checked KConfig tools')
	}
	data := sdk + '/usr/share/xml/docbook'
	mut inputs := [sha256.hexhash(os.read_file(@FILE)!), qt, tooling]
	for path in [qt + '/mkspecs/qconfig.pri', data + '/xml-dtd-4.5/docbookx.dtd',
		data + '/catalog.xml', data + '/xsl-stylesheets/lib/lib.xsl'] {
		inputs << sha256.hexhash(os.read_file(path)!)
	}
	fingerprint := sha256.hexhash(inputs.join('\n')) + '\n'
	marker := state + '/checked.sha256'
	if os.is_file(marker) {
		if os.read_file(marker)! != fingerprint {
			return error('native documentation cache inputs changed; use a new cache directory')
		}
		probe(state)!
	} else {
		os.mkdir_all(state + '/data/usr/share/xml')!
		if !os.exists(state + '/data/usr/share/xml/docbook') {
			checked(['cp', '-a', '--', data, state + '/data/usr/share/xml/docbook'])!
		}
		ecm := source(state, 'extra-cmake-modules', '305f4e2b82eb073be6ac3e50ace85578b3c0c409be262ccc51d445449e3d9312')!
		archive := source(state, 'karchive', '30687d9be0aea05a4ef887212abd91d7c4337cb9f166610f98eac2b01407fb1f')!
		doc := source(state, 'kdoctools', '431b6cb8c419576ed86d38a2488db35c26b720abf7b6f9bc2cfd28056229a10d')!
		configure(ecm, state + '/ecm-build', state + '/ecm', qt, ['-DBUILD_DOC=OFF'])!
		native(['cmake', '--install', state + '/ecm-build'])!
		common := ['-DECM_DIR=' + state + '/ecm/share/ECM/cmake',
			'-DQt6LinguistTools_DIR=' + qt + '/lib/cmake/Qt6LinguistTools',
			'-DKDE_INSTALL_USE_QT_SYS_PATHS=OFF']
		configure(archive, state + '/archive-build', state + '/tools', qt, common)!
		native(['cmake', '--build', state + '/archive-build', '--parallel', '2'])!
		native(['cmake', '--install', state + '/archive-build'])!
		mut options := common.clone()
		options << ['-DKF6Archive_DIR=' + state + '/tools/lib/cmake/KF6Archive',
			'-DCMAKE_DISABLE_FIND_PACKAGE_KF6I18n=ON', '-DINSTALL_INTERNAL_TOOLS=ON',
			'-DRELOCATABLE_DOCBOOK_FILES=ON', '-DCMAKE_SYSTEM_PREFIX_PATH=' + state + '/data/usr;/usr',
			'-DDocBookXSL_DIR=' + state + '/data/usr/share/xml/docbook/xsl-stylesheets',
			'-DLIBXML2_XMLLINT_EXECUTABLE=/usr/bin/xmllint']
		configure(doc, state + '/doctools-build', state + '/tools', qt, options)!
		native(['cmake', '--build', state + '/doctools-build', '--parallel', '2'])!
		native(['cmake', '--install', state + '/doctools-build'])!
		probe(state)!
		os.write_file(marker, fingerprint)!
	}
	// Include the original exports in place: copying them would change _IMPORT_PREFIX.
	exports := state + '/tools/lib/cmake/KF6DocTools/KF6DocToolsToolsTargets.cmake'
	if !os.is_file(exports) { return error('missing native DocTools CMake exports') }
	os.mkdir_all(tooling + '/KF6DocTools')!
	if exports.contains('"') || exports.contains('\n') { return error('unsafe CMake export path') }
	os.write_file(tooling + '/KF6DocTools/KF6DocToolsToolsTargets.cmake', 'include("${exports}")\n')!
	println('Native KDE documentation tools generated and verified an upstream handbook cache')
}

fn main() {
	if os.args.len != 5 {
		eprintln('usage: kde-doc-host STATE NATIVE_QT TARGET_SDK KF6_HOST_TOOLING')
		exit(2)
	}
	build(os.abs_path(os.args[1]), os.real_path(os.args[2]), os.real_path(os.args[3]),
		os.real_path(os.args[4])) or {
		eprintln(err)
		exit(1)
	}
}
