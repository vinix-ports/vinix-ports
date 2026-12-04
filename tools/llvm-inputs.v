// Bind recoverable LLVM objects to their SDK archives and host compilers.
module main

import os
import portlib

fn snapshot(cache string, state string) ! {
	mut archives := os.glob(cache + '/*.pkg.tar.zst')!
	archives.sort()
	portlib.require(archives.len > 0, 'the LLVM SDK cache contains no package archives')!
	mut rows := []string{}
	for path in archives { rows << portlib.sha(path)! + '  sdk/' + os.base(path) }
	for name in ['vinix-cc.v', 'vinix-cmake.v'] {
		rows << portlib.sha(os.join_path(portlib.root, 'tools', name))! + '  tools/' + name
	}
	for name in ['cc', 'c++', 'gcc-14', 'g++-14', 'ld.lld', 'as', 'ar', 'ranlib', 'strip'] {
		path := os.real_path(os.find_abs_path_of_executable(name)!)
		rows << portlib.sha(path)! + '  host/' + name
	}
	content := rows.join('\n') + '\n'
	os.mkdir_all(state)!
	path := state + '/build-inputs.sha256'
	if os.exists(path) {
		portlib.require(os.read_file(path)! == content,
			'the saved LLVM objects use different SDK archives or compiler inputs')!
		println('Saved LLVM compiler and SDK inputs match')
	} else {
		os.write_file(path, content)!
		println('Recorded LLVM compiler and SDK inputs')
	}
}

fn restore(archive string, state string) ! {
	portlib.require(os.base(state) == 'llvm-suite-state' && !os.exists(state)
		&& os.is_file(archive), 'restore requires a recovery archive and a new LLVM state root')!
	members := portlib.command(['bsdtar', '-tf', archive])!.split_into_lines()
	portlib.require(members.len > 0 && members.all(it.starts_with('llvm-suite-state/')
		&& it.trim_right('/').split('/').all(it !in ['', '.', '..'])),
		'archive contains a path outside the LLVM state tree')!
	// libarchive's default extraction checks reject writes through symlinks.
	portlib.run(['bsdtar', '--no-same-owner', '-xf', archive, '-C', os.dir(state)])!
	println('Restored LLVM state; build will compare its source, SDK and compiler fingerprints')
}

fn main() {
	if os.args.len == 4 && os.args[1] == '--restore' {
		restore(os.abs_path(os.args[2]), os.abs_path(os.args[3])) or {
			eprintln(err)
			exit(1)
		}
		return
	}
	if os.args.len != 3 {
		eprintln('usage: llvm-inputs SDK_CACHE EXTERNAL_BUILD_STATE | llvm-inputs --save LLVM_STATE_ROOT | llvm-inputs --restore ARCHIVE NEW_STATE_ROOT')
		exit(2)
	}
	if os.args[1] == '--save' {
		state := os.real_path(os.args[2])
		archive := os.dir(state) + '/llvm-build-state.tar'
		portlib.require(os.base(state) == 'llvm-suite-state' && os.is_dir(state) && !os.exists(archive),
			'requires an LLVM state tree and a new archive') or {
			eprintln(err)
			exit(1)
		}
		portlib.run(['tar', '-C', os.dir(state), '-cf', archive, os.base(state)]) or {
			eprintln(err)
			exit(1)
		}
		return
	}
	snapshot(os.real_path(os.args[1]), os.abs_path(os.args[2])) or {
		eprintln(err)
		exit(1)
	}
}
