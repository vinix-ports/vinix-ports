module main

import os

fn run(args []string) !string {
	result := os.exec(args)
	print(result.output)
	if result.exit_code != 0 { return error('${args[0]} exited ${result.exit_code}') }
	return result.output
}

fn command() ! {
	if os.args.len != 2 { return error('usage: dmtx-build prepare|check') }
	match os.args[1] {
		'prepare' {
			// Upstream calls the shared target dmtx_shared, not dmtx. Linking
			// its tests to the actual target also supplies the correct build RPATH.
			path := 'libdmtx-0.7.8/test/CMakeLists.txt'
			body := os.read_file(path)!
			if body.count('PRIVATE dmtx m') != 2 { return error('unexpected DMTX test targets') }
			os.write_file(path, body.replace('PRIVATE dmtx m', 'PRIVATE dmtx_shared m'))!
		}
		'check' {
			result := run(['vinix-run', '--library-path', 'build', 'build/test/test_simple'])!
			if !result.contains('output: "30Q324343430794<OQQ"') {
				return error('target Data Matrix encoder/decoder did not recover its input')
			}
			run(['vinix-run', '--library-path', 'build', 'build/test/test_unit'])!
		}
		else { return error('unknown DMTX build command') }
	}
}

fn main() {
	command() or {
		eprintln(err)
		exit(1)
	}
}
