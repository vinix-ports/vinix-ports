// Check the actual install and file databases against the selected feed metadata.
module main

import json2
import os

struct FeedEntry {
	name    string
	version string
	arch    string
}

fn catalog(path string) !map[string]string {
	r := os.exec(['bsdtar', '-xOf', path, '--include=*/desc'])
	if r.exit_code != 0 { return error('cannot read package catalog: ' + path + '\n' + r.output) }
	mut versions := map[string]string{}
	mut name := ''
	for block in r.output.split('\n\n') {
		lines := block.trim_space().split_into_lines()
		if lines.len < 2 { continue }
		if lines[0] == '%NAME%' {
			if lines.len != 2 || name != '' { return error('invalid catalog name: ' + path) }
			name = lines[1]
		} else if lines[0] == '%VERSION%' {
			if lines.len != 2 || name == '' || name in versions {
				return error('missing or duplicate package record: ' + path)
			}
			versions[name] = lines[1]
			name = ''
		}
	}
	if name != '' || versions.len == 0 { return error('incomplete catalog: ' + path) }
	return versions
}

fn verify(directory string) ! {
	entries := json2.decode[[]FeedEntry](os.read_file(directory + '/packages.json')!)!
	for arch in ['x86_64', 'aarch64'] {
		mut expected := map[string]string{}
		for entry in entries {
			if entry.arch !in [arch, 'any'] { continue }
			if entry.name == '' || entry.version == '' || entry.name in expected {
				return error('invalid or duplicate feed entry: ' + entry.name + '/' + arch)
			}
			expected[entry.name] = entry.version
		}
		for database in ['vinix.db', 'vinix.files'] {
			actual := catalog(directory + '/' + arch + '/' + database)!
			if actual != expected {
				return error('package catalog differs from selected feed: ' + arch + '/' + database)
			}
			println('${arch}/${database}: all ${actual.len} package names and versions match feed metadata')
		}
	}
}

fn main() {
	if os.args.len != 2 {
		eprintln('usage: verify-feed-catalog FEED_DIRECTORY')
		exit(2)
	}
	verify(os.args[1]) or {
		eprintln(err)
		exit(1)
	}
}
