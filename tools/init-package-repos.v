// Give newly created package repositories the main commit required by releases.
module main

import os
import portlib

fn initialize(names []string) ! {
	portlib.require(names.len > 0, 'usage: init-package-repos PACKAGE...')!
	for name in names {
		portlib.require(portlib.basename_ok(name)
			&& os.is_file(os.join_path(portlib.root, 'ports', name, 'PKGBUILD.vile')),
			'expected an existing Vinix port: ' + name)!
		repo := 'vinix-ports/' + name
		branch := portlib.command(['gh', 'api', 'repos/' + repo, '--jq', '.default_branch'])!.trim_space()
		portlib.require(branch == 'main', repo + ' has an unexpected default branch')!
		current := os.exec(['gh', 'api', 'repos/' + repo + '/commits/main', '--jq', '.sha'])
		if current.exit_code == 0 {
			println(repo + ': main already exists')
			continue
		}
		portlib.require(current.output.contains('Git Repository is empty.')
			&& current.output.contains('409'), 'cannot confirm an empty repository: ' + current.output)!
		work := portlib.tmp('vinix-package-init')!
		defer { os.rmdir_all(work) or {} }
		portlib.command(['git', '-C', work, 'init', '--initial-branch=main'])!
		portlib.command(['git', '-C', work, 'commit', '--allow-empty', '-m',
			'Initialize package release repository'])!
		// A normal push also protects a repository initialized concurrently.
		portlib.run(['git', '-C', work, 'push', 'git@github.com:' + repo + '.git',
			'HEAD:refs/heads/main'])!
		println(repo + ': initialized main')
	}
}

fn main() {
	initialize(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
