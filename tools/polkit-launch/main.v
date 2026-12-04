// D-Bus activates this non-setuid program as root. Account storage comes from
// Vinix 7598ea62a471958c705b7aca231b4b9837b8693f, tools/accounts/accountcore.
module main

import accountcore
import os

#flag -D_GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

fn C.open(path &char, flags int, ...) int
fn C.fstat(fd int, result &C.stat) int
fn C.fchmod(fd int, mode u32) int
fn C.fchown(fd int, uid u32, gid u32) int
fn C.mkdir(path &char, mode u32) int
fn C.mkdtemp(pattern &char) &char
fn C.rmdir(path &char) int
fn C.clearenv() int

const service_name = '_polkitd'
const service_home = '/var/lib/polkit-1'
const cache_parent = '/run/vinix-polkit'

fn validate_account(db accountcore.Database, user accountcore.User) ! {
	group := db.group(service_name) or { return error('missing Polkit private group') }
	shadow := db.shadow(service_name) or { return error('missing locked Polkit password record') }
	if user.uid < 100 || user.uid > 999 || user.gid != group.gid || group.gid < 100 || group.gid > 999
		|| group.members.len != 0 || user.shell != '/sbin/nologin' || user.home != service_home
		|| !(shadow.hash.starts_with('!') || shadow.hash.starts_with('*')) {
		return error('unsafe existing Polkit service account')
	}
	for other in db.groups {
		if service_name in other.members {
			return error('Polkit service account has supplementary memberships')
		}
	}
}

fn ensure_account(store accountcore.Store) !accountcore.User {
	held := store.lock(true)!
	defer { held.release() }
	mut db := store.load()!
	if existing := db.user(service_name) {
		validate_account(db, existing)!
		return existing
	}
	user := db.add_user(accountcore.NewUser{
		name:   service_name
		gecos:  'Polkit service'
		home:   service_home
		shell:  '/sbin/nologin'
		system: true
	})!
	validate_account(db, user)!
	store.save(db)!
	return user
}

fn protected_directory(path string, owner u32, private bool) !int {
	fd := C.open(&char(path.str), C.O_RDONLY | C.O_DIRECTORY | C.O_NOFOLLOW | C.O_CLOEXEC)
	if fd < 0 { return error('cannot open protected directory: ' + path) }
	mut info := C.stat{}
	if C.fstat(fd, &info) != 0 || u32(info.st_mode) & 0o170000 != 0o040000 || u32(info.st_uid) != owner
		|| u32(info.st_mode) & 0o022 != 0 || (private && u32(info.st_mode) & 0o7777 != 0o700) {
		C.close(fd)
		return error('unsafe protected directory: ' + path)
	}
	return fd
}

fn create_parent() ! {
	run := protected_directory('/run', 0, false)!
	defer { C.close(run) }
	if C.mkdir(&char(cache_parent.str), 0o755) != 0 && C.errno != C.EEXIST {
		return error('cannot create Polkit runtime directory')
	}
	fd := protected_directory(cache_parent, 0, false)!
	C.close(fd)
}

fn prepare_rules(group u32) ! {
	for path in ['/etc', '/etc/polkit-1'] {
		fd := protected_directory(path, 0, false)!
		C.close(fd)
	}
	path := '/etc/polkit-1/rules.d'
	if C.mkdir(&char(path.str), 0o750) != 0 && C.errno != C.EEXIST {
		return error('cannot create Polkit rules directory')
	}
	fd := protected_directory(path, 0, false)!
	defer { C.close(fd) }
	if C.fchown(fd, 0, group) != 0 || C.fchmod(fd, 0o750) != 0 {
		return error('cannot give Polkit read access to its root-owned rules')
	}
}

fn fresh_cache(parent string, owner u32, gid u32) !string {
	// The parent is checked before use and writable only by root in production.
	pattern := parent + '/session-cache.XXXXXX'
	mut bytes := pattern.bytes()
	bytes << u8(0)
	if C.mkdtemp(&char(bytes.data)) == unsafe { nil } {
		return error('cannot create a fresh session cache')
	}
	path := bytes[..bytes.len - 1].bytestr()
	fd := protected_directory(path, u32(C.geteuid()), true) or {
		C.rmdir(&char(path.str))
		return err
	}
	defer { C.close(fd) }
	if C.fchown(fd, owner, gid) != 0 || C.fchmod(fd, 0o700) != 0 {
		C.rmdir(&char(path.str))
		return error('cannot assign the session cache to Polkit')
	}
	return path
}

fn launch() ! {
	if C.getuid() != 0 || C.geteuid() != 0 || os.args.len != 1 {
		return error('requires root activation without arguments')
	}
	user := ensure_account(accountcore.Store{})!
	prepare_rules(user.gid)!
	create_parent()!
	cache := fresh_cache(cache_parent, user.uid, user.gid)!
	defer { C.rmdir(&char(cache.str)) }
	// Nothing inherits the activation caller's search paths or loader settings.
	if C.clearenv() != 0 { return error('cannot clear activation environment') }
	for name, value in {
		'PATH':                       '/usr/bin:/bin'
		'HOME':                       service_home
		'USER':                       service_name
		'LOGNAME':                    service_name
		'SHELL':                      '/sbin/nologin'
		'LANG':                       'C.UTF-8'
		'VINIX_POLKIT_SESSION_CACHE': cache
	} {
		os.setenv(name, value, true)
	}
	// D-Bus may have read the package's policy before this new account
	// existed. Reload it as root before the daemon drops to that identity.
	reload := os.exec(['/usr/bin/dbus-send', '--system', '--type=method_call', '--print-reply',
		'--reply-timeout=5000', '--dest=org.freedesktop.DBus', '/org/freedesktop/DBus',
		'org.freedesktop.DBus.ReloadConfig'])
	if reload.exit_code != 0 {
		return error('cannot reload system bus policy for the Polkit service account')
	}
	os.execvp('/usr/lib/polkit-1/polkitd', ['--no-debug'])!
}

fn main() {
	launch() or {
		eprintln('vinix-polkit-launch: ' + err.msg())
		exit(1)
	}
}
