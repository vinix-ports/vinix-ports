// Expose the checked target KPackage tool to same-architecture cross builds.
// Its musl loader and libraries are taken from the signed SDK; no C++ rebuild.
module main

import os

fn relay() ! {
	state := os.dir(os.executable())
	config := os.read_lines(state + '/sdk-root')!
	if config.len != 2 || config[0] != os.uname().machine || !os.is_abs_path(config[1]) {
		return error('invalid KPackage generator SDK configuration')
	}
	arch, sdk := config[0], config[1]
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_PLUGIN_PATH', sdk + '/usr/lib/qt6/plugins', true)
	os.setenv('XDG_DATA_DIRS', sdk + '/usr/share', true)
	os.setenv('XDG_CACHE_HOME', state + '/cache', true)
	os.setenv('HOME', state + '/home', true)
	os.execvp(sdk + '/lib/ld-musl-' + arch + '.so.1', ['--library-path',
		sdk + '/usr/lib:' + sdk + '/lib', sdk + '/usr/bin/kpackagetool6', ...os.args[1..]])!
}

fn setup(state string, sdk string, tooling string) ! {
	arch := os.uname().machine
	if arch !in ['x86_64', 'aarch64'] || arch != os.getenv('VPAC_TARGET_ARCH')
		|| !os.is_file(sdk + '/lib/ld-musl-' + arch + '.so.1')
		|| !os.is_file(sdk + '/usr/bin/kpackagetool6') {
		return error('requires a checked native-architecture SDK containing KPackage')
	}
	for path in [state, sdk, tooling] {
		if path.contains('"') || path.contains('\n') { return error('unsafe native tooling path') }
	}
	os.mkdir_all(state + '/home')!
	os.mkdir_all(state + '/cache')!
	launcher := state + '/kpackagetool6'
	os.cp(os.executable(), launcher)!
	os.chmod(launcher, 0o755)!
	os.write_file(state + '/sdk-root', arch + '\n' + sdk + '\n')!
	version := os.exec([launcher, '--version'])
	// Upstream keeps the CLI application version at 2.0. Check the installed
	// framework header separately before accepting its metadata generator.
	header := os.read_file(sdk + '/usr/include/KF6/KPackage/kpackage_version.h')!
	if version.exit_code != 0 || version.output.trim_space() != 'kpackagetool6 2.0'
		|| !header.contains('#define KPACKAGE_VERSION_STRING "6.32.0"') {
		return error('installed KPackage tool version check failed: ' + version.output)
	}
	fixture := state + '/probe'
	os.mkdir_all(fixture)!
	os.write_file(fixture + '/metadata.json', '{"KPlugin":{"Id":"org.vinix.hostprobe",' +
		'"Name":"Vinix KPackage probe","Description":"A build tool fixture",' +
		'"Version":"1.0","License":"MIT"},"KPackageStructure":"KPackage/Generic"}\n')!
	metadata := state + '/org.vinix.hostprobe.appdata.xml'
	if os.exists(metadata) { os.rm(metadata)! }
	generated := os.exec([launcher, '--appstream-metainfo', fixture, '--appstream-metainfo-output',
		metadata])
	if generated.exit_code != 0 {
		return error('KPackage metadata probe failed: ' + generated.output)
	}
	if !os.read_file(metadata)!.contains('<id>org.vinix.hostprobe</id>') {
		return error('KPackage did not generate the requested component metadata')
	}
	os.mkdir_all(tooling + '/KF6Package')!
	os.write_file(tooling + '/KF6Package/KF6PackageToolsTargets.cmake',
		'if(NOT TARGET KF6::kpackagetool6)\n' +
			'  add_executable(KF6::kpackagetool6 IMPORTED GLOBAL)\n' +
			'  set_target_properties(KF6::kpackagetool6 PROPERTIES IMPORTED_LOCATION "${launcher}")\n' +
			'endif()\n')!
	println('Installed KPackage tool generated component metadata using its checked SDK loader')
}

fn main() {
	if os.base(os.executable()) == 'kpackagetool6' {
		relay() or {
			eprintln(err)
			exit(1)
		}
		return
	}
	if os.args.len != 4 {
		eprintln('usage: kpackage-host NEW_STATE TARGET_SDK KF6_HOST_TOOLING')
		exit(2)
	}
	setup(os.abs_path(os.args[1]), os.real_path(os.args[2]), os.real_path(os.args[3])) or {
		eprintln(err)
		exit(1)
	}
}
