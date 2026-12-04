// Check the host monitor transport against a real paused QEMU, not guest input.
module main

import os

fn checked(args []string, output string) !string {
	r := os.exec(args)
	os.write_file(output, r.output)!
	if r.exit_code != 0 { return error(r.output) }
	return r.output
}

fn run() ! {
	if os.args.len != 4 { return error('usage: hmp-check HMP_BINARY PAUSED_MONITOR NEW_EVIDENCE') }
	binary, socket, output := os.args[1], os.args[2], os.args[3]
	if os.exists(output) { return error('requires a new evidence directory') }
	os.mkdir_all(output)!
	before := checked([binary, socket, 'info status'], output + '/before.log')!
	if !before.contains('paused') { return error('the disposable QEMU must be paused') }
	invalid := os.exec([binary, '/nonexistent-hmp-fixture', '--text', 'é'])
	os.write_file(output + '/unsupported.log', invalid.output)!
	if invalid.exit_code == 0 || !invalid.output.contains('supports ASCII') {
		return error('unsupported text did not fail before connecting')
	}
	checked([binary, socket, '--text', 'azAZ09 -_=/?.>,<;:\'"\\|[{}]!@#$%^&*()+\n\t'],
		output + '/typing.log')!
	after := checked([binary, socket, 'info status'], output + '/after.log')!
	if !after.contains('paused') {
		return error('the monitor test unexpectedly resumed the machine')
	}
	os.write_file(output + '/limits.txt', 'Real QEMU monitor transport and ASCII key names accepted. The VM stayed paused. Guest keyboard reception and desktop behavior are not qualified by this check.\n')!
	println('Real paused QEMU accepted monitor commands and ASCII key names; guest input remains unqualified.')
}

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}
