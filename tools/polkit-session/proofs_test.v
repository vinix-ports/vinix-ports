module main

import os

fn proof_fixture(root string) !ProofCache {
	os.mkdir(root + '/cache', mode: 0o700)!
	return open_proof_cache(root + '/cache', u32(C.geteuid()))
}

fn test_only_observed_active_sessions_become_known_local() {
	root := fixture()
	defer { os.rmdir_all(root) or {} }
	cache := proof_fixture(root)!
	defer { cache.close() }
	if _ := cache.policy(Session{42, 1000, false}) {
		assert false
	}
	assert cache.policy(Session{42, 1000, true})! == 'vinix-42\t1000\t1\t1'
	assert cache.policy(Session{42, 1000, false})! == 'vinix-42\t1000\t1\t0'
	assert cache.policy(Session{42, 1000, true})! == 'vinix-42\t1000\t1\t1'
	assert os.ls(root + '/cache')! == ['42']
	for active in [true, false] {
		if _ := cache.policy(Session{42, 1001, active}) {
			assert false
		}
	}
	if _ := cache.policy(Session{43, 1001, false}) {
		assert false
	}
}

fn test_fresh_daemon_cache_does_not_inherit_historical_locality() {
	root := fixture()
	defer { os.rmdir_all(root) or {} }
	cache := proof_fixture(root)!
	defer { cache.close() }
	cache.policy(Session{42, 1000, true})!
	os.mkdir(root + '/fresh', mode: 0o700)!
	fresh := open_proof_cache(root + '/fresh', u32(C.geteuid()))!
	defer { fresh.close() }
	if _ := fresh.policy(Session{42, 1000, false}) {
		assert false
	}
}

fn test_corrupt_insecure_and_symlink_proofs_are_rejected() {
	root := fixture()
	defer { os.rmdir_all(root) or {} }
	cache := proof_fixture(root)!
	defer { cache.close() }
	path := root + '/cache/42'
	for bad in ['vinix-43\t1000\n', 'vinix-42\t01000\n', 'vinix-42\t1000', 'vinix-42\t1000\nextra',
		'X'.repeat(65)] {
		os.write_file(path, bad)!
		os.chmod(path, 0o600)!
		if _ := cache.policy(Session{42, 1000, true}) {
			assert false, bad
		}
	}
	os.write_file(path, 'vinix-42\t1000\n')!
	os.chmod(path, 0o644)!
	if _ := cache.policy(Session{42, 1000, false}) {
		assert false
	}
	os.rm(path)!
	os.write_file(root + '/outside', 'vinix-42\t1000\n')!
	os.chmod(root + '/outside', 0o600)!
	os.symlink(root + '/outside', path)!
	if _ := cache.policy(Session{42, 1000, true}) {
		assert false
	}
	os.chmod(root + '/cache', 0o755)!
	if unsafe_cache := open_proof_cache(root + '/cache', u32(C.geteuid())) {
		unsafe_cache.close()
		assert false
	}
}

fn test_proofs_do_not_replace_live_kernel_identity() {
	root := fixture()
	defer { os.rmdir_all(root) or {} }
	cache := proof_fixture(root)!
	defer { cache.close() }
	add_process(root, 101, 1000, 42)
	assert cache.policy(session_for_pid(root, 101)!)! == 'vinix-42\t1000\t1\t1'
	os.write_file(root + '/101/stat', stat_record(101, 'Z', 12345))!
	if _ := session_by_id(root, 42) {
		assert false
	}
	for path in ['/tmp/forged-cache', proof_prefix + '../escape', proof_prefix + 'short'] {
		if c := production_cache(path) {
			c.close()
			assert false
		}
	}
}
