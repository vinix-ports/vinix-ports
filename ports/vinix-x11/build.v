// Build the two release X11 bridges from the pinned Vinix modules.
module main

import os

fn run(command string, args []string) ! {
	path := os.find_abs_path_of_executable(command)!
	mut child := os.new_process(path)
	child.set_args(args)
	child.run()
	child.wait()
	defer { child.close() }
	if child.code != 0 {
		return error('${command} failed with exit status ${child.code}')
	}
}

fn compile_bridge(source string, name string, binary string, arch string) ! {
	bridge := os.join_path(source, 'build-support', 'xorg-server')
	generated := os.abs_path('${binary}.c')
	run(os.join_path(bridge, 'compile-v-host'), [name, generated, '--arch', arch])!
	mut libs := ['-lXtst', '-lX11', '-lXext', '-lxcb']
	if name == 'winehost' {
		libs << '-lXdamage'
	}
	mut cc := ['-std=gnu11', '-O2', '-D__vinix__', '-DVINIX_XINPUT_V_RUNTIME=1', '-I', bridge,
		'-ffreestanding', '-fno-builtin', '-fwrapv', '-fno-strict-aliasing', '-static-libgcc',
		generated]
	if name == 'xinputcore' {
		// Link the actual generated implementation into the terminal check;
		// Rename its entry and module initializer to avoid the check's runtime.
		run('vinix-cc', [...cc, '-g', '-Dmain=vinix_xinput_program_main',
			'-D_vinit=vinix_xinput_program_vinit', '-c', '-o', 'vinix-xinput-check.o'])!
	}
	cc << libs
	cc << ['-o', binary]
	run('vinix-cc', cc)!
}

fn release_config(script string, marker string, name string) ! {
	start := "<< '${marker}'\n"
	end := '\n${marker}\n'
	if script.count(start) != 1 {
		return error('expected a single ${marker} configuration in the Vinix release script')
	}
	body := script.all_after(start)
	if !body.contains(end) {
		return error('unterminated ${marker} configuration')
	}
	os.write_file(name, body.all_before(end) + '\n')!
}

fn build() ! {
	if os.args.len != 2 {
		return error('usage: build.v VINIX_SOURCE')
	}
	source := os.real_path(os.args[1])
	target := os.getenv_opt('VPAC_TARGET_ARCH') or { os.uname().machine }
	arch := match target {
		'x86_64' { 'amd64' }
		'aarch64' { 'arm64' }
		else { return error('unsupported X11 bridge target ${target}') }
	}
	compile_bridge(source, 'xinputcore', 'vinix-xinput', arch)!
	compile_bridge(source, 'winehost', 'vinix-wine-host', arch)!
	run('v', ['-cc', 'vinix-cc', '-gc', 'none', '-g', '-d', 'no_backtrace', '-ldflags',
		os.abs_path('vinix-xinput-check.o') + ' -lXtst -lX11 -lXext -lxcb', '-o',
		'check-inherited-console', 'check-inherited.v'])!
	run('v', ['-cc', 'vinix-cc', '-gc', 'none', '-g', '-d', 'no_backtrace', '-ldflags',
		os.abs_path('vinix-xinput-check.o') + ' -lXtst -lX11 -lXext -lxcb', '-o', 'check-x11-keys',
		'check-keys.v'])!
	script := os.read_file(os.join_path(source, 'scripts', 'build-x11-aarch64.sh'))!
	release_config(script, 'XORGEOF', 'xorg.conf')!
	release_config(script, 'XINITEOF', 'xinitrc')!
}

fn main() {
	build() or {
		eprintln(err)
		exit(1)
	}
}
