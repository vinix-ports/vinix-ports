// Exercise the real signed font packages as an unprivileged offline assembler.
module main

import os

fn checked(args []string, log string) !string {
	r := os.exec(args)
	os.write_file(log, r.output)!
	if r.exit_code != 0 { return error(args[0] + ': ' + r.output) }
	return r.output
}

fn run() ! {
	if os.args.len != 4 { return error('usage: fakeroot-fonts FEED_BINARY CERTIFICATE NEW_OUTPUT') }
	if os.geteuid() == 0 { return error('run the check as an ordinary host user') }
	feed, certificate, output := os.args[1], os.args[2], os.args[3]
	if os.exists(output) { return error('requires a new evidence directory') }
	os.mkdir_all(output)!
	root := output + '/client/root'
	checked([feed, 'trust', output + '/trust', certificate, '43AAC57E329A02F244CCF5183EA5049413CA8DCE'], output + '/trust.log')!
	checked([feed, 'install-https', output + '/trust', 'https://vinix.divio.city', os.uname().machine,
		output + '/client', '--fakeroot', 'mkfontscale', 'font-misc-misc', 'font-cursor-misc',
		'font-alias'], output + '/install.log')!
	font_dir := root + '/usr/share/fonts/X11/misc'
	index := os.read_file(font_dir + '/fonts.dir')!.trim_space().split_into_lines()
	count := index[0].int()
	if count < 2 || index.len != count + 1 {
		return error('the installed bitmap font index is empty or malformed')
	}
	for line in index[1..] {
		fields := line.fields()
		if fields.len != 2 || !os.is_file(font_dir + '/' + fields[0]) {
			return error('the index names a missing installed font: ' + line)
		}
	}
	hook := '60-update-x11-misc-fonts.hook'
	if !os.is_file(root + '/usr/share/libalpm/hooks/' + hook)
		|| os.is_link(output + '/client/hooks/' + hook)
		|| os.exists(output + '/client/hooks/' + hook) {
		return error('the runtime hook was removed or remains masked')
	}
	os.write_file(output + '/verified.txt', 'Unprivileged signed package installation generated ' +
		count.str() + ' valid bitmap font records. The installed runtime hook is intact and its temporary mask is gone. Native Xorg rendering remains separately unqualified.\n')!
	println(os.read_file(output + '/verified.txt')!)
}

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}
