// Build the real KAuth policy generator for the build host and check its output.
module main

import crypto.sha256
import os

const source_sha = '5bcdb298a2ee84bca93a989247fd6d6e34a1e1029caae17705a85b8ac4dbe837'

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
	mut process := os.new_process(command[0])
	process.set_args(command[1..])
	process.run()
	process.wait()
	defer { process.close() }
	if process.code != 0 { return error('${args[0]} exited ${process.code}') }
}

fn probe(state string) ! {
	output := state + '/generated-foo.policy'
	if os.exists(output) { os.rm(output)! }
	source := state + '/kauth-6.32.0/autotests/'
	native([state + '/tools/bin/kauth-policy-gen', source + 'foo_actions.actions', output])!
	if os.read_file(output)! != os.read_file(source + 'foo.policy')! {
		return error('native KAuth policy generator differs from the upstream policy fixture')
	}
}

fn build(state string, qt string, tooling string) ! {
	if !os.is_file(qt + '/lib/cmake/Qt6/Qt6Config.cmake')
		|| !os.is_file(tooling + '/KF6Config/KF6ConfigCompilerTargets.cmake') {
		return error('requires matching native Qt and the checked native KF6 tooling directory')
	}
	os.mkdir_all(state)!
	archive := state + '/kauth-6.32.0.tar.xz'
	if !os.is_file(archive) {
		native(['curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--retry', '3',
			'-o', archive + '.part',
			'https://download.kde.org/stable/frameworks/6.32/kauth-6.32.0.tar.xz'])!
		os.mv(archive + '.part', archive)!
	}
	if sha256.hexhash(os.read_file(archive)!) != source_sha {
		return error('native KAuth source checksum mismatch')
	}
	fingerprint := sha256.hexhash([sha256.hexhash(os.read_file(@FILE)!), source_sha, qt,
		sha256.hexhash(os.read_file(qt + '/mkspecs/qconfig.pri')!)].join('\n')) + '\n'
	marker := state + '/checked.sha256'
	if !os.is_file(marker) || os.read_file(marker)! != fingerprint
		|| !os.is_file(state + '/tools/bin/kauth-policy-gen') {
		source := state + '/kauth-6.32.0'
		if !os.exists(source) { native(['tar', '-xf', archive, '-C', state])! }
		os.mkdir_all(state + '/driver')!
		os.write_file(state + '/driver/CMakeLists.txt', r'cmake_minimum_required(VERSION 3.30)
project(VinixKAuthPolicyGenerator LANGUAGES CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
find_package(Qt6 6.12.1 EXACT REQUIRED COMPONENTS Core)
add_executable(kauth-policy-gen
  "${KAUTH_SOURCE}/src/policy-gen/policy-gen.cpp"
  "${KAUTH_SOURCE}/src/backends/polkit-1/kauth-policy-gen-polkit1.cpp")
target_include_directories(kauth-policy-gen PRIVATE "${KAUTH_SOURCE}/src")
target_link_libraries(kauth-policy-gen PRIVATE Qt6::Core)
install(TARGETS kauth-policy-gen RUNTIME DESTINATION bin)
')!
		native(['cmake', '-S', state + '/driver', '-B', state + '/build', '-G', 'Ninja',
			'-DCMAKE_CXX_COMPILER=/usr/bin/c++', '-DCMAKE_BUILD_TYPE=Release',
			'-DCMAKE_INSTALL_PREFIX=' + state + '/tools', '-DCMAKE_INSTALL_RPATH=' + qt + '/lib',
			'-DCMAKE_PREFIX_PATH=' + qt, '-DKAUTH_SOURCE=' + source])!
		native(['cmake', '--build', state + '/build', '--parallel', '2'])!
		native(['cmake', '--install', state + '/build'])!
		probe(state)!
		os.write_file(marker, fingerprint)!
	} else {
		probe(state)!
	}
	generator := state + '/tools/bin/kauth-policy-gen'
	if generator.contains('"') || generator.contains('\n') || generator.contains('$') {
		return error('unsafe native KAuth generator path')
	}
	os.mkdir_all(tooling + '/KF6Auth')!
	os.write_file(tooling + '/KF6Auth/KF6AuthToolsTargets.cmake',
		'if(NOT TARGET KF6::kauth-policy-gen)\n  add_executable(KF6::kauth-policy-gen IMPORTED)\n' +
			'  set_target_properties(KF6::kauth-policy-gen PROPERTIES IMPORTED_LOCATION "' + generator + '")\nendif()\n')!
	println('Native KAuth policy generator matches the upstream policy fixture')
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: kauth-host STATE NATIVE_QT KF6_HOST_TOOLING')
		exit(2)
	}
	build(os.abs_path(os.args[1]), os.real_path(os.args[2]), os.real_path(os.args[3])) or {
		eprintln(err)
		exit(1)
	}
}
