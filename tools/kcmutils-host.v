// Build and functionally check the native KCM metadata generator for cross builds.
module main

import crypto.sha256
import os

fn native(args []string) ! {
	mut command := ['env']
	for key in ['CC', 'CXX', 'CFLAGS', 'CXXFLAGS', 'CPPFLAGS', 'LDFLAGS', 'CPATH', 'C_INCLUDE_PATH',
		'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'LD_LIBRARY_PATH', 'PKG_CONFIG_PATH', 'PKG_CONFIG_LIBDIR',
		'PKG_CONFIG_SYSROOT_DIR', 'CMAKE_TOOLCHAIN_FILE', 'CMAKE_PREFIX_PATH', 'QT_HOST_PATH',
		'KF6_HOST_TOOLING'] {
		command << ['-u', key]
	}
	command << args
	println('+ ' + command.map(os.quoted_path(it)).join(' '))
	mut child := os.new_process(command[0])
	child.set_args(command[1..])
	child.run()
	child.wait()
	defer { child.close() }
	if child.code != 0 { return error('${args[0]} exited ${child.code}') }
}

fn probe(state string) ! {
	generator := state + '/tools/bin/kf6/kcmdesktopfilegenerator'
	fixture := state + '/probe'
	os.mkdir_all(fixture)!
	for settings in [false, true] {
		input := fixture + '/vinix-probe.json'
		output := fixture + '/vinix-probe.desktop'
		metadata := if settings {
			',"X-KDE-System-Settings-Parent-Category":"appearance"'
		} else {
			''
		}
		os.write_file(input, '{"KPlugin":{"Name":"Vinix settings probe","Name[ru]":"Vinix RU","Icon":"preferences-system"}${metadata}}\n')!
		if os.exists(output) { os.rm(output)! }
		native([generator, input, output])!
		contents := os.read_file(output)!.split_into_lines()
		launcher := if settings { 'systemsettings' } else { 'kcmshell6' }
		for expected in ['[Desktop Entry]', 'Type=Application', 'NoDisplay=true',
			'Exec=${launcher} vinix-probe', 'Name=Vinix settings probe', 'Name[ru]=Vinix RU',
			'Icon=preferences-system'] {
			if expected !in contents { return error('native KCM generator omitted: ' + expected) }
		}
	}
}

fn build(state string, qt string, sdk string, tooling string) ! {
	ecm := sdk + '/usr/share/ECM/cmake'
	if !os.is_file(qt + '/lib/cmake/Qt6/Qt6Config.cmake')
		|| !os.is_file(ecm + '/ECMConfig.cmake')
		|| !os.is_file(tooling + '/KF6Config/KF6ConfigCompilerTargets.cmake') {
		return error('requires matching native Qt, checked KConfig tools and the SDK ECM data')
	}
	os.mkdir_all(state)!
	archive := state + '/kcmutils-6.32.0.tar.xz'
	if !os.is_file(archive) {
		native(['curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--retry', '3',
			'-o', archive + '.part',
			'https://download.kde.org/stable/frameworks/6.32/kcmutils-6.32.0.tar.xz'])!
		os.mv(archive + '.part', archive)!
	}
	if sha256.hexhash(os.read_file(archive)!) != '473395787e6921d37298e191cc1718f8818f630b98bdf312583ad25606f6a09e' {
		return error('native KCMUtils source checksum mismatch')
	}
	inputs := [sha256.hexhash(os.read_file(@FILE)!), qt, ecm,
		sha256.hexhash(os.read_file(qt + '/mkspecs/qconfig.pri')!),
		sha256.hexhash(os.read_file(ecm + '/ECMConfig.cmake')!)]
	fingerprint := sha256.hexhash(inputs.join('\n')) + '\n'
	marker := state + '/checked.sha256'
	if !os.is_file(marker) || os.read_file(marker)! != fingerprint {
		source := state + '/kcmutils-6.32.0'
		if !os.exists(source) { native(['tar', '-xf', archive, '-C', state])! }
		native(['cmake', '-S', source, '-B', state + '/build', '-G', 'Ninja',
			'-DCMAKE_C_COMPILER=/usr/bin/cc', '-DCMAKE_CXX_COMPILER=/usr/bin/c++',
			'-DCMAKE_BUILD_TYPE=Release', '-DCMAKE_INSTALL_PREFIX=' + state + '/tools',
			'-DCMAKE_INSTALL_LIBDIR=lib', '-DCMAKE_INSTALL_LIBEXECDIR=bin',
			'-DCMAKE_INSTALL_RPATH=' + qt + '/lib', '-DCMAKE_PREFIX_PATH=' + qt, '-DECM_DIR=' + ecm,
			'-DTOOLS_ONLY=ON', '-DBUILD_TESTING=OFF', '-DBUILD_QCH=OFF',
			'-DKDE_INSTALL_USE_QT_SYS_PATHS=OFF'])!
		native(['cmake', '--build', state + '/build', '--parallel', '2'])!
		native(['cmake', '--install', state + '/build'])!
		probe(state)!
		os.write_file(marker, fingerprint)!
	} else {
		probe(state)!
	}
	exports := state + '/tools/lib/cmake/KF6KCMUtils/KF6KCMUtilsToolingTargets.cmake'
	if !os.is_file(exports) || exports.contains('"') || exports.contains('\n') {
		return error('missing or unsafe native KCM tooling exports')
	}
	// Include installed exports in place so their relative import prefix remains correct.
	os.mkdir_all(tooling + '/KF6KCMUtils')!
	os.write_file(tooling + '/KF6KCMUtils/KF6KCMUtilsToolingTargets.cmake', 'include("${exports}")\n')!
	println('Native KCM metadata generator checked both Settings and standalone launchers')
}

fn main() {
	if os.args.len != 5 {
		eprintln('usage: kcmutils-host STATE NATIVE_QT TARGET_SDK KF6_HOST_TOOLING')
		exit(2)
	}
	build(os.abs_path(os.args[1]), os.real_path(os.args[2]), os.real_path(os.args[3]),
		os.real_path(os.args[4])) or {
		eprintln(err)
		exit(1)
	}
}
