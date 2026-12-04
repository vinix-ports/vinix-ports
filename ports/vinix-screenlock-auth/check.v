module main

import os

fn main() {
	assert os.args.len == 2
	program := os.abs_path(os.args[1])
	assert os.stat(program)!.mode & 0o6000 == 0
	for i in 0 .. 4 {
		os.setenv('PAM_USER', if i == 2 { '' } else { 'fixture-user' }, true)
		os.setenv('PAM_TYPE', match i {
			0 { '' }
			1 { 'account' }
			else { 'auth' }
		}, true)
		args := if i == 3 { [program, 'unexpected-argument'] } else { [program] }
		r := os.exec(args)
		assert r.exit_code == 1 && r.output == '', 'invalid PAM invocation was not rejected quietly'
	}
	println('Screen-lock adapter rejects missing or unsupported PAM fields and arguments without setuid permissions')
}
