// Check that full compiler suites can coexist with each other and bootstrap libs.
module main

import os

fn check(archive string, major string, evidence string) ! {
	if major !in ['17', '18', '19', '20', '21', '22', '23'] || os.exists(evidence) {
		return error('expected LLVM major 17..23 and a new external evidence file')
	}
	result := os.exec(['tar', '--zstd', '-tf', archive])
	if result.exit_code != 0 { return error('cannot list LLVM package: ' + result.output) }
	mut files := map[string]bool{}
	for member in result.output.split_into_lines().filter(it != '') {
		path := if member.starts_with('./') { member[2..] } else { member }
		if path.starts_with('/') || path.starts_with('../') || path.contains('/../') {
			return error('unsafe package member: ' + member)
		}
		if path.ends_with('/') { continue }
		if path in ['.PKGINFO', '.BUILDINFO', '.MTREE'] { continue }
		if !(path.starts_with('usr/lib/llvm-' + major + '/')
			|| path.starts_with('usr/share/licenses/llvm' + major + '/')
			|| (path.starts_with('usr/bin/') && path.count('/') == 2 && path.ends_with('-' + major))) {
			return error('compiler file could collide outside its versioned prefix: ' + member)
		}
		if path in files { return error('duplicate compiler package member: ' + member) }
		files[path] = true
	}
	if files.len < 50 || 'usr/bin/clang-' + major !in files {
		return error('incomplete compiler suite package')
	}
	os.write_file(evidence, result.output)!
	println('LLVM ${major}: ${files.len} files and links confined to versioned paths')
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: llvm-prefix ARCHIVE MAJOR NEW_EVIDENCE_FILE')
		exit(2)
	}
	check(os.args[1], os.args[2], os.args[3]) or {
		eprintln(err)
		exit(1)
	}
}
