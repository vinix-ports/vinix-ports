// A process fixture: exercise the feed CLI without a network or root access.
module main

import os

fn main() {
	if os.file_name(os.executable()) == 'fakeroot' {
		if os.args.len < 3 || os.args[1] != '--' { exit(2) }
		os.execvp(os.args[2], os.args[3..]) or { panic(err) }
	}
	if os.args.len < 3 || os.args[1] != '--config' { exit(2) }
	client := os.dir(os.args[2])
	counter := client + '/fixture-invocations'
	previous := os.read_file(counter) or { '0' }
	count := previous.int() + 1
	os.write_file(counter, count.str()) or { panic(err) }
	mode := os.getenv('VINIX_FEED_RETRY_FIXTURE')
	if count > 1 && !os.is_file(client + '/cache/fixture.partial') {
		eprintln('error: download cache was discarded')
		exit(2)
	}
	os.write_file(client + '/cache/fixture.partial', 'retained') or { panic(err) }
	if mode == 'success' || (mode in ['recover', 'reset-recover'] && count == 2) {
		println('fixture transaction succeeded')
		return
	}
	if mode.starts_with('reset-') {
		println("error: failed retrieving file 'fixture.pkg.tar.zst' from vinix.divio.city : Recv failure: Connection reset by peer")
		println('error: download library error: Recv failure: Connection reset by peer')
	} else if mode != 'integrity' {
		println("error: failed retrieving file 'fixture.pkg.tar.zst' from vinix.divio.city : The requested URL returned error: 502")
		println('error: failed to retrieve some files: The requested URL returned error: 502')
	}
	if mode in ['integrity', 'mixed', 'reset-mixed'] {
		println('error: fixture: signature from unknown trust')
	}
	exit(1)
}
