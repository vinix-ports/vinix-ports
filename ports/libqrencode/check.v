module main

import os

fn run(args []string) ! {
	result := os.exec(args)
	print(result.output)
	if result.exit_code != 0 { return error('${args[0]} exited ${result.exit_code}') }
}

fn check() ! {
	for name in ['test_bitstream', 'test_estimatebit', 'test_split', 'test_qrinput', 'test_qrspec',
		'test_mqrspec', 'test_qrencode', 'test_split_urls'] {
		run(['vinix-run', '--library-path', 'build', 'build/tests/' + name])!
	}
	run(['vinix-run', '--library-path', 'build', 'build/qrencode', '-o', 'probe.png', '-l', 'M',
		'Vinix package barcode probe'])!
	png := os.read_bytes('probe.png')!
	if png.len < 32 || png[..8] != [u8(137), 80, 78, 71, 13, 10, 26, 10]
		|| png[12..16].bytestr() != 'IHDR' || png[16..20] != png[20..24]
		|| png[16..20] == [u8(0), 0, 0, 0] {
		return error('target QR encoder did not produce a square PNG')
	}
	println('Target QR library tests and PNG generation passed')
}

fn main() {
	if os.args.len == 2 && os.args[1] == 'prepare' {
		// musl supplies iconv in libc. Upstream detects that function but
		// only creates its CMake target when a separate libiconv was found.
		path := 'libqrencode-4.1.1/cmake/FindIconv.cmake'
		body := os.read_file(path) or { panic(err) }
		if !body.contains('check_function_exists(iconv_open ICONV_IN_GLIBC)') {
			panic('unexpected upstream iconv finder')
		}
		os.write_file(path, body + '\nif(ICONV_FOUND AND NOT TARGET ICONV::ICONV)\n' +
			'  add_library(ICONV::ICONV INTERFACE IMPORTED)\n' +
			'  set_target_properties(ICONV::ICONV PROPERTIES INTERFACE_INCLUDE_DIRECTORIES "\${ICONV_INCLUDE_DIRS}")\nendif()\n') or {
			panic(err)
		}
		return
	}
	check() or {
		eprintln(err)
		exit(1)
	}
}
