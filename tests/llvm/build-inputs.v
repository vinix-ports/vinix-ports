// Check that a changed SDK cannot silently reuse the original LLVM objects.
module main

import os

fn checked(args []string) !string {
	result := os.exec(args)
	if result.exit_code != 0 { return error(result.output) }
	return result.output
}

fn check(helper string, archive string, work string) ! {
	if os.exists(work) { return error('use a new external evidence directory') }
	cache := work + '/cache'
	state := work + '/llvm-suite-state/fixture'
	os.mkdir_all(cache)!
	os.cp(archive, cache + '/fixture.pkg.tar.zst')!
	first := checked([helper, cache, state])!
	original := os.read_file(state + '/build-inputs.sha256')!
	replay := checked([helper, cache, state])!
	mut altered := os.open_append(cache + '/fixture.pkg.tar.zst')!
	altered.write_string('changed SDK input\n')!
	altered.close()
	negative := os.exec([helper, cache, state])
	if negative.exit_code == 0 || !negative.output.contains('different SDK archives')
		|| os.read_file(state + '/build-inputs.sha256')! != original {
		return error('the changed SDK was not rejected while preserving the original identity')
	}
	os.write_file(work + '/validation.log', first + replay + negative.output)!
	checked([helper, '--save', work + '/llvm-suite-state'])!
	members := checked(['tar', '-tf', work + '/llvm-build-state.tar'])!
	if !members.contains('llvm-suite-state/fixture/build-inputs.sha256') {
		return error('the recovery archive is missing the checked build identity')
	}
	restored := work + '/restored/llvm-suite-state'
	os.mkdir_all(os.dir(restored))!
	checked([helper, '--restore', work + '/llvm-build-state.tar', restored])!
	if os.read_file(restored + '/fixture/build-inputs.sha256')! != original {
		return error('restoration changed the original build fingerprint')
	}
	os.cp(archive, cache + '/fixture.pkg.tar.zst')!
	checked([helper, cache, restored + '/fixture'])!
	repeated := os.exec([helper, '--restore', work + '/llvm-build-state.tar', restored])
	if repeated.exit_code == 0 || !repeated.output.contains('new LLVM state root') {
		return error('restoration overwrote an existing state tree')
	}
	os.mkdir(work + '/invalid')!
	os.write_file(work + '/invalid/outside', 'invalid member\n')!
	checked(['tar', '-cf', work + '/invalid.tar', '-C', work + '/invalid', 'outside'])!
	bad_root := work + '/rejected/llvm-suite-state'
	os.mkdir_all(os.dir(bad_root))!
	invalid := os.exec([helper, '--restore', work + '/invalid.tar', bad_root])
	if invalid.exit_code == 0 || !invalid.output.contains('outside the LLVM state tree')
		|| os.exists(bad_root) || os.exists(os.dir(bad_root) + '/outside') {
		return error('restoration accepted an archive outside the LLVM state tree')
	}
	os.write_file(work + '/restore-validation.log', repeated.output + invalid.output)!
	println('LLVM inputs: SDK changes rejected; recovery preserved fingerprints and rejected existing roots and invalid members')
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: build-inputs HELPER PACKAGE_ARCHIVE NEW_EXTERNAL_WORK')
		exit(2)
	}
	check(os.real_path(os.args[1]), os.real_path(os.args[2]), os.abs_path(os.args[3])) or {
		eprintln(err)
		exit(1)
	}
}
