module main

import os

fn main() {
	result := os.exec(['timeout', '120s', 'vinix-run', '--library-path', 'build/bin',
		'build/bin/kptyprocesstest'])
	print(result.output)
	if result.exit_code != 0 || result.output.contains('SKIP   :') {
		eprintln('upstream target pseudo-terminal tests failed or skipped')
		exit(1)
	}
	for name in ['test_pty_basic', 'test_pty_signals', 'test_ctty', 'test_shared_pty',
		'test_suspend_pty'] {
		if !result.output.contains('PASS   : KPtyProcessTest::' + name + '()') {
			eprintln('missing upstream target pseudo-terminal case: ' + name)
			exit(1)
		}
	}
}
