// Installed CMake exports must not refer to a producing runner or target SDK.
module main

import os
import portlib

fn check(paths []string) ! {
	for path in paths {
		archive := portlib.open_archive(path)!
		defer { archive.close() }
		mut checked := 0
		for {
			entry, found := archive.next()!
			if !found { break }
			if !entry.regular() || !entry.name.ends_with('.cmake') { continue }
			body := archive.text(entry.size)!
			for prefix in ['/home/runner/work/_temp/', '/srv/vinix-build/',
				os.getenv('VPAC_MAKEPKG_ROOT')] {
				if prefix != '' && body.contains(prefix) {
					return error('${os.base(path)}: ${entry.name} exports a build-machine path (${prefix})')
				}
			}
			checked++
		}
		println('${os.base(path)}: ${checked} CMake files checked for build-machine paths')
	}
}

fn main() {
	if os.args.len < 2 {
		eprintln('usage: export-paths PACKAGE_ARCHIVE...')
		exit(2)
	}
	check(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
