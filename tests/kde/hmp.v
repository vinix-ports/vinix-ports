// Inspect the monitor of an already running disposable qualification guest.
module main

import net.unix
import os
import time

fn inspect(path string, command string) ! {
	if command.contains('\n') || command.contains('\r') {
		return error('expected a single HMP command')
	}
	mut conn := unix.connect_stream(path)!
	defer { conn.close() or {} }
	conn.set_read_timeout(2 * time.second)
	conn.write_string(command + '\n')!
	mut buffer := []u8{len: 16384}
	mut received := 0
	mut response := ''
	for received < 131072 {
		n := conn.read(mut buffer) or { break }
		if n == 0 { break }
		received += n
		chunk := buffer[..n].bytestr()
		response += chunk
		print(chunk)
		if response.count('(qemu) ') >= 2 { break }
	}
}

fn main() {
	if os.args.len != 3 {
		eprintln('usage: hmp MONITOR_SOCKET COMMAND')
		exit(2)
	}
	inspect(os.args[1], os.args[2]) or {
		eprintln(err)
		exit(1)
	}
}
