// Build only the Mesa 24.2.8 GLX client for comparison with the installed
// full Mesa stack. The existing Gallium drivers and LLVM are reused unchanged.
module main

import crypto.sha256
import os

fn checked(args []string, work string) ! {
	mut receipt := os.open_append(work + '/commands.log')!
	receipt.writeln(args.map(os.quoted_path(it)).join(' '))!
	receipt.close()
	mut child := os.new_process(args[0])
	child.set_args(args[1..])
	child.run()
	child.wait()
	defer { child.close() }
	if child.code != 0 { return error('${args[0]} exited ${child.code}') }
}

fn build(root string, work string) ! {
	arch := os.uname().machine
	if C.getuid() == 0 || arch !in ['x86_64', 'aarch64']
		|| !os.is_file(root + '/lib/ld-musl-' + arch + '.so.1') {
		return error('requires an unprivileged user, native target SDK and an external work directory')
	}
	resume := os.is_dir(work)
	if resume && (!os.is_file(work + '/SOURCE.sha256')
		|| !os.read_file(work + '/build.vinix-cross.ini')!.contains("sys_root = '" + root + "'")) {
		return error('refusing to reuse a workspace without its original source receipt and target SDK path')
	}
	os.mkdir_all(work)!
	os.mkdir_all(work + '/tmp')!
	os.mkdir_all(work + '/client')!
	archive := work + '/mesa-24.2.8.tar.xz'
	if !resume {
		checked(['curl', '-fsSL', '--retry', '3', '-o', archive,
			'https://archive.mesa3d.org/mesa-24.2.8.tar.xz'], work)!
	}
	checksum := sha256.hexhash(os.read_file(archive)!)
	if checksum != '999d0a854f43864fc098266aaf25600ce7961318a1e2e358bff94a7f53580e30' {
		return error('Mesa source checksum mismatch')
	}
	os.write_file(work + '/SOURCE.sha256', checksum + '  mesa-24.2.8.tar.xz\n')!
	if resume {
		reference := work + '/source-reference'
		os.mkdir_all(reference)!
		checked(['tar', '-xf', archive, '-C', reference], work)!
		checked(['diff', '-qr', '--no-dereference', '--exclude=__pycache__',
			reference + '/mesa-24.2.8', work + '/mesa-24.2.8'], work)!
	} else {
		checked(['tar', '-xf', archive, '-C', work], work)!
	}
	os.setenv('VPAC_TARGET_ARCH', arch, true)
	os.setenv('VPAC_MAKEPKG_ROOT', root, true)
	os.setenv('VINIX_REAL_CC', 'gcc-14', true)
	os.setenv('VINIX_REAL_CXX', 'g++-14', true)
	os.setenv('TMPDIR', work + '/tmp', true)
	os.setenv('MAKEFLAGS', '-j2', true)
	os.setenv('CFLAGS', '-O1 -g0', true)
	os.setenv('CXXFLAGS', '-O1 -g0', true)
	os.setenv('LDFLAGS', '-Wl,--eh-frame-hdr', true)
	headers := root + '/usr/include/c++/14.2.0'
	triple := arch + '-linux-musl'
	runtime := root + '/usr/lib/gcc/' + triple + '/14.2.0'
	link := work + '/cxx-link'
	os.mkdir_all(link)!
	for name in os.ls(runtime)! {
		if !name.ends_with('.a') && !name.ends_with('.o') { continue }
		target := link + '/' + name
		if os.exists(target) {
			if os.real_path(target) != runtime + '/' + name {
				return error('unexpected startup object: ' + target)
			}
		} else {
			os.symlink(runtime + '/' + name, target)!
		}
	}
	cpp_args := ['-B' + link + '/', '-isystem', headers, '-isystem', headers + '/' + triple, '-isystem',
		headers + '/backward']
	link_args := ['-B' + link + '/', '-L' + link, '-L' + root + '/usr/lib',
		'-Wl,--push-state,--no-as-needed,-lgcc_s,--pop-state']
	os.setenv('CXXFLAGS', '-O1 -g0 ' + cpp_args.map(os.quoted_path(it)).join(' '), true)
	os.setenv('LDFLAGS', '-Wl,--eh-frame-hdr ' + link_args.map(os.quoted_path(it)).join(' '), true)
	output := work + '/build'
	mut configure := ['vinix-meson', work + '/mesa-24.2.8', output]
	if os.is_file(output + '/build.ninja') { configure << '--reconfigure' }
	configure << ['--wrap-mode=nofallback',
		'-Dcpp_args=[' + cpp_args.map("'" + it.replace("'", "\\'") + "'").join(',') + ']',
		'-Dcpp_link_args=[' + link_args.map("'" + it.replace("'", "\\'") + "'").join(',') + ']',
		'-Doptimization=1', '-Db_lto=false', '-Db_ndebug=true', '-Dbuild-tests=false', '-Dplatforms=x11',
		'-Dglx=dri', '-Dglvnd=false', '-Dopengl=true', '-Dgbm=disabled', '-Degl=disabled',
		'-Dgles1=disabled', '-Dgles2=disabled', '-Dgallium-drivers=softpipe', '-Dvulkan-drivers=',
		'-Dvulkan-layers=', '-Dgallium-rusticl=false', '-Dgallium-va=disabled',
		'-Dgallium-vdpau=disabled', '-Dgallium-nine=false', '-Dllvm=disabled', '-Dshared-glapi=enabled',
		'-Ddri-drivers-path=/usr/lib/mesa24/dri', '-Ddri3=enabled']
	checked(configure, work)!
	// Set these on the existing Meson configuration as well: old bootstrap
	// wrappers may keep the flags captured during their first configure.
	checked(['meson', 'configure', output,
		'-Dcpp_args=[' + cpp_args.map("'" + it.replace("'", "\\'") + "'").join(',') + ']',
		'-Dcpp_link_args=[' + link_args.map("'" + it.replace("'", "\\'") + "'").join(',') + ']'], work)!
	checked(['vinix-ninja', output, 'src/glx/libGL.so.1.2.0'], work)!
	mut outputs := []string{}
	for target, source in {
		'libGL.so.1':    'src/glx/libGL.so.1.2.0'
		'libglapi.so.0': 'src/mapi/shared-glapi/libglapi.so.0.0.0'
	} {
		file := output + '/' + source
		checked(['readelf', '-d', file], work)!
		os.cp(file, work + '/client/' + target)!
		outputs << sha256.hexhash(os.read_file(file)!) + '  client/' + target
	}
	os.write_file(work + '/OUTPUTS.sha256', outputs.join('\n') + '\n')!
	println('Matching GLX client retained in ' + work + '/client')
}

fn main() {
	if os.args.len != 3 {
		eprintln('usage: glx-client TARGET_SDK_ROOT EXTERNAL_WORK')
		exit(2)
	}
	build(os.real_path(os.args[1]), os.abs_path(os.args[2])) or {
		eprintln(err)
		exit(1)
	}
}
