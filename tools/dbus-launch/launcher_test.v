module main

import accountcore
import os

fn bus_fixture() !accountcore.Store {
	path := os.join_path(os.temp_dir(), 'vinix-dbus-accounts-' + os.getpid().str())
	os.mkdir_all(path)!
	os.write_file(path + '/passwd', 'root:x:0:0:root:/root:/bin/sh\n')!
	os.write_file(path + '/group', 'root:x:0:\nwheel:x:10:\n')!
	os.write_file(path + '/shadow', 'root:!:0:0:99999:7:::\n')!
	os.chmod(path + '/shadow', 0o600)!
	return accountcore.Store{ etc: path, owned: false }
}

fn test_create_and_reuse_private_locked_bus_identity() {
	store := bus_fixture()!
	defer { os.rmdir_all(store.etc) or {} }
	first := ensure_bus_user(store)!
	assert first.uid >= 100 && first.uid <= 999
	assert ensure_bus_user(store)!.uid == first.uid
	db := store.load()!
	assert db.users.len == 2
	password := db.shadow('messagebus') or { panic('missing bus password record') }
	assert password.hash == accountcore.no_login
	assert !db.is_admin(first)
}

fn test_refuse_privileged_and_administrative_bus_identities() {
	store := bus_fixture()!
	defer { os.rmdir_all(store.etc) or {} }
	user := ensure_bus_user(store)!
	mut db := store.load()!
	mut invalid := user
	invalid.uid = 0
	if _ := validate_bus_user(db, invalid) {
		assert false
	}
	invalid = user
	invalid.gid = 0
	if _ := validate_bus_user(db, invalid) {
		assert false
	}
	db.add_member('wheel', 'messagebus')!
	if _ := validate_bus_user(db, user) {
		assert false
	}
}
