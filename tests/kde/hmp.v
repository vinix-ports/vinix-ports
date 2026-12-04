// Inspect the monitor of an already running disposable qualification guest.
module main

import net.unix
import os
import time

fn inspect(path string, command string, verbose bool) !string {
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
		if verbose { print(chunk) }
		if response.count('(qemu) ') >= 2 { break }
	}
	if response.count('(qemu) ') < 2 { return error('incomplete monitor response') }
	return response
}

fn text_keys(text string) ![]string {
	mut keys := []string{cap: text.len}
	for c in text.bytes() {
		key := if (c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) {
			[c].bytestr()
		} else if c >= `A` && c <= `Z` {
			'shift-' + [u8(c + 32)].bytestr()
		} else {
			{
				` `:  'spc'
				`\n`: 'ret'
				`\t`: 'tab'
				`\b`: 'backspace'
				`-`:  'minus'
				`_`:  'shift-minus'
				`=`:  'equal'
				`+`:  'shift-equal'
				`/`:  'slash'
				`?`:  'shift-slash'
				`.`:  'dot'
				`>`:  'shift-dot'
				`,`:  'comma'
				`<`:  'shift-comma'
				`;`:  'semicolon'
				`:`:  'shift-semicolon'
				`'`:  'apostrophe'
				`"`:  'shift-apostrophe'
				`\\`: 'backslash'
				`|`:  'shift-backslash'
				`[`:  'bracket_left'
				`{`:  'shift-bracket_left'
				`]`:  'bracket_right'
				`}`:  'shift-bracket_right'
				`!`:  'shift-1'
				`@`:  'shift-2'
				`#`:  'shift-3'
				`$`:  'shift-4'
				`%`:  'shift-5'
				`^`:  'shift-6'
				`&`:  'shift-7'
				`*`:  'shift-8'
				`(`:  'shift-9'
				`)`:  'shift-0'
			}[rune(c)] or { return error('text mode supports ASCII letters, numbers and US keyboard punctuation') }
		}
		keys << key
	}
	return keys
}

fn type_text(path string, text string) ! {
	// Validate the whole string before sending input. The hold and delay avoid
	// overlapping Shift or Enter with the following character.
	keys := text_keys(text)!
	for key in keys {
		response := inspect(path, 'sendkey ' + key + ' 30', false)!
		if response.to_lower().contains('unknown') || response.to_lower().contains('invalid') {
			return error('the monitor rejected a key: ' + response)
		}
		time.sleep(60 * time.millisecond)
	}
	println('Sent ${keys.len} keyboard inputs; guest reception must be checked separately.')
}

fn main() {
	if os.args.len == 4 && os.args[2] == '--text' {
		type_text(os.args[1], os.args[3]) or {
			eprintln(err)
			exit(1)
		}
		return
	}
	if os.args.len != 3 {
		eprintln('usage: hmp MONITOR_SOCKET COMMAND | hmp MONITOR_SOCKET --text ASCII_TEXT')
		exit(2)
	}
	inspect(os.args[1], os.args[2], true) or {
		eprintln(err)
		exit(1)
	}
}
