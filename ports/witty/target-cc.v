module main

import os

fn main() {
	arch := os.getenv('VPAC_TARGET_ARCH')
	sysroot := os.getenv('VPAC_MAKEPKG_ROOT')
	if arch !in ['x86_64', 'aarch64'] || !os.is_abs_path(sysroot) {
		eprintln('Witty compiler requires VPAC_TARGET_ARCH and an absolute VPAC_MAKEPKG_ROOT')
		exit(1)
	}
	base := '${sysroot}/usr/lib/gcc/${arch}-linux-musl'
	mut versions := os.ls(base) or { panic(err) }
	versions.sort()
	usable := versions.filter(os.is_file('${base}/${it}/crtbeginT.o'))
	if usable.len == 0 {
		eprintln('Witty compiler cannot find the static GCC startup objects in ${base}')
		exit(1)
	}
	compiler := if os.file_name(os.args[0]) == 'witty-cxx' { 'clang++' } else { 'clang' }
	mut args := ['--target=${arch}-linux-musl', '--sysroot=${sysroot}',
		'--gcc-install-dir=${base}/${usable.last()}', '-fuse-ld=lld']
	args << os.args[1..]
	if arch == 'aarch64' && !os.args[1..].any(it in ['-c', '-E', '-S', '-fsyntax-only']) {
		args << '-Wl,-z,max-page-size=16384'
	}
	os.execvp(compiler, args) or {
		eprintln(err)
		exit(1)
	}
}
