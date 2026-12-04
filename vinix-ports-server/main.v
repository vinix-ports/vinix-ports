module main

import json2
import os
import veb

const architectures = ['x86_64', 'aarch64']
const index_files = ['vinix.db', 'vinix.db.sig', 'vinix.files', 'vinix.files.sig']

struct Package {
	name        string
	version     string
	arch        string
	description string
	filename    string
	url         string
	signature   string
}

fn main() {
	command() or {
		eprintln(err)
		exit(1)
	}
}

fn command() ! {
	args := os.args[1..]
	if args.len == 5 && args[0] == 'build' {
		if args[3] == '' || args[3].starts_with('-') {
			return error('set the index signing key fingerprint')
		}
		build(args[1], args[2], args[3], args[4])!
		return
	}
	if args.len == 4 && args[0] == 'build-unsigned' {
		build(args[1], args[2], '', args[3])!
		return
	}
	if args.len in [2, 3] && args[0] == 'serve' {
		port_text := if args.len == 3 { args[2] } else { '8080' }
		if port_text == '' || !port_text.bytes().all(it.is_digit()) || port_text.len > 5
			|| port_text.int() < 1 || port_text.int() > 65535 {
			return error('invalid listening port')
		}
		root := os.real_path(args[1])
		packages := json2.decode[[]Package](os.read_file(os.join_path(root, 'packages.json'))!)!
		mut app := new_feed(root, packages)!
		veb.run_at[Feed, Context](mut app, host: '127.0.0.1', port: port_text.int(), family: .ip)!
		return
	}
	return error('usage: vinix-ports-server build INDEX.tsv PACKAGE_CERT.asc INDEX_SIGNER NEW_FEED\n' +
		'       vinix-ports-server build-unsigned INDEX.tsv PACKAGE_CERT.asc NEW_FEED\n' +
		'       vinix-ports-server serve FEED [PORT]')
}
