module main

import os

fn command(args []string) !string {
	// Production has no alternate proc root or environment override.
	if args == ['seat'] { return seat('/proc')!.str() }
	if args.len == 4 && args[0] == 'policy' { return policy_command(args) }
	if args.len == 2 && args[0] == 'observe' { return observe_command(args[1]) }
	if args.len != 2 {
		return error('usage: vinix-polkit-session seat|pid PID|session vinix-ID|policy pid|session ID CACHE|observe CACHE')
	}
	match args[0] {
		'pid' { return session_for_pid('/proc', decimal(args[1])!)!.record() }
		'session' {
			if !args[1].starts_with('vinix-') { return error('unknown session namespace') }
			return session_by_id('/proc', decimal(args[1][6..])!)!.record()
		}
		else { return error('unknown session lookup command') }
	}
}

fn main() {
	result := command(os.args[1..]) or {
		eprintln('vinix-polkit-session: ' + err.msg())
		exit(1)
	}
	println(result)
}
