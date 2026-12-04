module main

import accountcore
import os

fn fixture() !accountcore.Store {
	path := os.join_path(os.temp_dir(), 'vinix-polkit-launch-' + os.getpid().str())
	os.mkdir_all(path)!
	os.write_file(path + '/passwd', 'root:x:0:0:root:/root:/bin/sh\n')!
	os.write_file(path + '/group', 'root:x:0:\nwheel:x:10:\n')!
	os.write_file(path + '/shadow', 'root:!:0:0:99999:7:::\n')!
	os.chmod(path + '/shadow', 0o600)!
	return accountcore.Store{ etc: path, owned: false }
}

fn test_account_is_locked_private_system_identity_and_reused() {
	store := fixture()!
	defer { os.rmdir_all(store.etc) or {} }
	first := ensure_account(store)!
	assert first.uid >= 100 && first.uid <= 999
	assert ensure_account(store)!.uid == first.uid
	db := store.load()!
	assert db.users.len == 2
	shadow := db.shadow(service_name) or { panic('missing service shadow record') }
	assert shadow.hash == accountcore.no_login
	assert !accountcore.has_password(shadow.hash)
	assert !db.is_admin(first)
}

fn test_refuse_privileged_or_unlocked_or_shared_accounts() {
	store := fixture()!
	defer { os.rmdir_all(store.etc) or {} }
	user := ensure_account(store)!
	db := store.load()!
	mut root_user := user
	root_user.uid = 0
	if _ := validate_account(db, root_user) {
		assert false
	}
	mut unlocked := db
	unlocked.shadows = db.shadows.clone()
	for mut shadow in unlocked.shadows {
		if shadow.name == service_name { shadow.hash = '' }
	}
	if _ := validate_account(unlocked, user) {
		assert false
	}
	mut member := store.load()!
	member.add_member('wheel', service_name)!
	if _ := validate_account(member, user) {
		assert false
	}
}

fn test_every_activation_gets_a_new_private_directory() {
	parent := os.join_path(os.temp_dir(), 'vinix-polkit-cache-' + os.getpid().str())
	os.mkdir_all(parent)!
	defer { os.rmdir_all(parent) or {} }
	first := fresh_cache(parent, u32(C.geteuid()), u32(C.getegid()))!
	os.write_file(first + '/100', 'old observation')!
	second := fresh_cache(parent, u32(C.geteuid()), u32(C.getegid()))!
	assert first != second
	assert os.ls(second)!.len == 0
	fd := protected_directory(second, u32(C.geteuid()), true)!
	C.close(fd)
	os.chmod(second, 0o755)!
	if _ := protected_directory(second, u32(C.geteuid()), true) {
		assert false
	}
}

fn test_reject_symlink_and_other_writer_and_foreign_owner() {
	parent := os.join_path(os.temp_dir(), 'vinix-polkit-directory-' + os.getpid().str())
	os.mkdir_all(parent + '/safe')!
	defer { os.rmdir_all(parent) or {} }
	os.chmod(parent + '/safe', 0o700)!
	os.symlink(parent + '/safe', parent + '/link')!
	if _ := protected_directory(parent + '/link', u32(C.geteuid()), true) {
		assert false
	}
	if _ := protected_directory(parent + '/safe', u32(C.geteuid()) + 1, true) {
		assert false
	}
	os.chmod(parent + '/safe', 0o777)!
	if _ := protected_directory(parent + '/safe', u32(C.geteuid()), false) {
		assert false
	}
}
