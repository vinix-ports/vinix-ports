module main

import os

fn main() {
	path := 'zxing-cpp-2.3.0/CMakeLists.txt'
	body := os.read_file(path) or { panic(err) }
	// This directory only creates ZXingCTest and fetches its image reader.
	// The public C API itself is compiled and installed by core/CMakeLists.
	old := 'if (ZXING_C_API)\n    add_subdirectory (wrappers/c)\nendif()'
	if body.count(old) != 1 { panic('unexpected ZXing C wrapper test definition') }
	os.write_file(path, body.replace(old,
		'if (ZXING_C_API AND ZXING_UNIT_TESTS)\n    add_subdirectory (wrappers/c)\nendif()')) or {
		panic(err)
	}
}
