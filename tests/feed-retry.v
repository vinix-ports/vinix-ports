// Check the actual feed command's retry bound, cache reuse and terminal failures.
module main

import os

fn check(feed string, fixture string, work string) ! {
	os.mkdir(work)!
	os.mkdir(work + '/bin')!
	for name in ['vpac', 'fakeroot'] {
		os.cp(fixture, work + '/bin/' + name)!
		os.chmod(work + '/bin/' + name, 0o755)!
	}
	os.setenv('PATH', work + '/bin:' + os.getenv('PATH'), true)
	for mode in ['success', 'recover', 'reset-recover', 'persistent', 'integrity', 'mixed',
		'reset-mixed', 'file-network'] {
		os.setenv('VINIX_FEED_RETRY_FIXTURE', mode, true)
		client := work + '/' + mode
		command := if mode == 'file-network' { 'install' } else { 'install-https' }
		result := os.exec([feed, command, work + '/keys', 'https://vinix.divio.city',
			os.uname().machine, client, '--fakeroot', 'fixture'])
		expected := match mode {
			'recover', 'reset-recover' { 2 }
			'persistent' { 3 }
			else { 1 }
		}
		count := os.read_file(client + '/fixture-invocations')!.int()
		if count != expected || (result.exit_code == 0) != (mode in ['success', 'recover',
			'reset-recover']) {
			return error('${mode}: ${count} attempts, exit ${result.exit_code}: ${result.output}')
		}
		for attempt in 1 .. expected + 1 {
			if !os.is_file(client + '/install-attempt-${attempt}.log') {
				return error('${mode}: missing original attempt ${attempt} evidence')
			}
		}
		if mode == 'recover' && os.read_file(client + '/install.log')!.contains('error:') {
			return error('successful final log retained a prior failed transaction')
		}
		println('${mode}: passed (${count} attempts)')
	}
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: feed-retry FEED FIXTURE NEW_WORK')
		exit(2)
	}
	check(os.abs_path(os.args[1]), os.abs_path(os.args[2]), os.abs_path(os.args[3])) or {
		eprintln(err)
		exit(1)
	}
}
