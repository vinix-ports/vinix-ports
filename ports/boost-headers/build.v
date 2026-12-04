module main

import os

fn main() {
	// The compiler wrapper rebases paths; the build system must pass the checked
	// target C++ headers and unwinder flags that the workflow supplies.
	flags := os.getenv('CXXFLAGS').fields()
	assert flags.any(it.starts_with('-B')), 'requires the prepared target C++ SDK flags'
	for pair in [
		['libs/core/test/bit_byteswap_test.cpp', 'check-byteswap'],
		['libs/core/test/swap/swap_std_string.cpp', 'check-string-swap'],
	] {
		r := os.exec(['vinix-c++', ...flags, '-std=c++20', '-O2', '-Iboost_1_89_0',
			'boost_1_89_0/' + pair[0], '-o', pair[1]])
		print(r.output)
		assert r.exit_code == 0, 'upstream Boost header check did not build: ' + pair[0]
	}
}
