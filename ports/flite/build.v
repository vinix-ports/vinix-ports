module main

import os

fn run(args []string) ! {
	mut process := os.new_process(args[0])
	process.set_args(args[1..])
	process.run()
	process.wait()
	defer { process.close() }
	if process.code != 0 { return error('${args[0]} exited ${process.code}') }
}

fn le32(data []u8, offset int) u32 {
	return u32(data[offset]) | u32(data[offset + 1]) << 8 | u32(data[offset + 2]) << 16 |
		u32(data[offset + 3]) << 24
}

fn check_wave(path string) ! {
	data := os.read_bytes(path)!
	if data.len < 44 || data[..4].bytestr() != 'RIFF' || data[8..12].bytestr() != 'WAVE' {
		return error('Flite did not synthesize a WAVE file')
	}
	mut offset := 12
	mut format := false
	mut samples := false
	for offset + 8 <= data.len {
		size := int(le32(data, offset + 4))
		if size < 0 || size > data.len - offset - 8 {
			return error('invalid synthesized WAVE chunk')
		}
		body := data[offset + 8..offset + 8 + size]
		match data[offset..offset + 4].bytestr() {
			'fmt ' {
				if size < 16 || body[0] != 1 || body[1] != 0 || le32(body, 4) == 0 {
					return error('Flite output is not PCM audio')
				}
				format = true
			}
			'data' { samples = size > 1000 && body.any(it != 0) }
			else {}
		}
		offset += 8 + size + (size & 1)
	}
	if !format || !samples { return error('Flite synthesized no nonzero PCM samples') }
}

fn command() ! {
	if os.args.len < 2 { return error('usage: flite-build build|check|install [DESTDIR]') }
	os.chdir('flite-2.2')!
	match os.args[1] {
		'build' {
			os.setenv('CFLAGS', os.getenv('CFLAGS') + ' -fPIC', true)
			run(['vinix-configure', './configure', '--enable-shared', '--with-audio=alsa'])!
			// Upstream voice list generation shares a file between make targets.
			run(['make', '-j1'])!
		}
		'check' {
			mut binaries := []string{}
			mut libraries := []string{}
			if os.is_file('bin/flite') { binaries << os.abs_path('bin/flite') }
			for dir in os.ls('build')! {
				path := 'build/' + dir + '/bin/flite'
				if os.is_file(path) { binaries << os.abs_path(path) }
				lib := 'build/' + dir + '/lib'
				if os.is_file(lib + '/libflite.so') { libraries << os.abs_path(lib) }
			}
			if binaries.len != 1 || libraries.len != 1 {
				return error('expected one target Flite CLI and shared library directory')
			}
			run(['vinix-run', '--library-path', libraries[0], binaries[0], '-t',
				'Vinix speech synthesis.', '-o', 'probe.wav'])!
			check_wave('probe.wav')!
			println('Target Flite synthesized nonempty PCM speech without an audio device')
		}
		'install' {
			if os.args.len != 3 || !os.is_abs_path(os.args[2]) {
				return error('expected absolute DESTDIR')
			}
			root := os.args[2]
			run(['make', '-j1', 'DESTDIR=' + root, 'install'])!
			os.mkdir_all(root + '/usr/lib/pkgconfig')!
			os.write_file(root + '/usr/lib/pkgconfig/flite.pc', 'prefix=/usr\nlibdir=/usr/lib\nincludedir=/usr/include/flite\n' +
				'Name: flite\nDescription: Festival Lite speech synthesis\nVersion: 2.2\n' +
				'Libs: -L/usr/lib -lflite -lflite_usenglish -lflite_cmulex\nLibs.private: -lm\nCflags: -I/usr/include/flite\n')!
			for name in os.ls(root + '/usr/lib')! {
				if name.ends_with('.a') { os.rm(root + '/usr/lib/' + name)! }
			}
			if !os.is_file(root + '/usr/lib/libflite.so') {
				return error('missing shared Flite library')
			}
		}
		else { return error('unknown Flite build command') }
	}
}

fn main() {
	command() or {
		eprintln(err)
		exit(1)
	}
}
