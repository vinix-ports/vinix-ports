// Preserve the upstream daemon CLI; prepare native service identity only when
// root starts the system bus. User session buses require no privileged setup.
module main

import accountcore
import os

#flag -D_GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

fn C.open(path &char, flags int, ...) int
fn C.fstat(fd int, result &C.stat) int
fn C.fchmod(fd int, mode u32) int
fn C.fchown(fd int, uid u32, gid u32) int
fn C.mkdir(path &char, mode u32) int

fn validate_bus_user(db accountcore.Database, user accountcore.User) ! {
	group := db.group('messagebus') or { return error('missing private messagebus group') }
	shadow := db.shadow('messagebus') or { return error('missing messagebus password record') }
	if user.uid == 0 || user.uid >= 1000 || user.gid != group.gid || group.gid == 0 || group.gid >= 1000
		|| group.members.len != 0 || user.shell !in ['/sbin/nologin', '/usr/sbin/nologin', '/bin/false']
		|| !(shadow.hash.starts_with('*') || shadow.hash.starts_with('!')) {
		return error('unsafe existing messagebus account')
	}
	for other in db.groups {
		if 'messagebus' in other.members {
			return error('messagebus has supplementary memberships')
		}
	}
}

fn ensure_bus_user(store accountcore.Store) !accountcore.User {
	held := store.lock(true)!
	defer { held.release() }
	mut db := store.load()!
	if existing := db.user('messagebus') {
		validate_bus_user(db, existing)!
		return existing
	}
	user := db.add_user(accountcore.NewUser{
		name:   'messagebus'
		gecos:  'System message bus'
		home:   '/run/dbus'
		shell:  '/sbin/nologin'
		system: true
	})!
	validate_bus_user(db, user)!
	store.save(db)!
	return user
}

fn bus_directory(path string, create bool) !int {
	if create && C.mkdir(&char(path.str), 0o755) != 0 && C.errno != C.EEXIST {
		return error('cannot create system bus directory: ' + path)
	}
	fd := C.open(&char(path.str), C.O_RDONLY | C.O_DIRECTORY | C.O_NOFOLLOW | C.O_CLOEXEC)
	if fd < 0 { return error('cannot open system bus directory: ' + path) }
	mut info := C.stat{}
	if C.fstat(fd, &info) != 0 || u32(info.st_mode) & 0o170000 != 0o040000 || u32(info.st_uid) != 0
		|| u32(info.st_mode) & 0o022 != 0 {
		C.close(fd)
		return error('unsafe system bus directory: ' + path)
	}
	return fd
}

fn prepare_bus() ! {
	if C.getuid() != 0 || C.geteuid() != 0 { return error('the system bus requires root setup') }
	user := ensure_bus_user(accountcore.Store{})!
	for path in ['/run', '/usr', '/usr/libexec', '/var', '/var/lib', '/var/lib/dbus'] {
		fd := bus_directory(path, path.starts_with('/var/'))!
		C.close(fd)
	}
	// The daemon creates the socket after dropping to messagebus. The directory
	// remains root-owned and only the service's primary group can write it.
	runtime_path := '/run/dbus'
	if C.mkdir(&char(runtime_path.str), 0o755) != 0 && C.errno != C.EEXIST {
		return error('cannot create system bus runtime directory')
	}
	runtime := C.open(&char(runtime_path.str), C.O_RDONLY | C.O_DIRECTORY | C.O_NOFOLLOW | C.O_CLOEXEC)
	if runtime < 0 { return error('cannot open system bus runtime directory') }
	defer { C.close(runtime) }
	mut runtime_info := C.stat{}
	if C.fstat(runtime, &runtime_info) != 0 || u32(runtime_info.st_mode) & 0o170000 != 0o040000
		|| u32(runtime_info.st_uid) != 0 || u32(runtime_info.st_mode) & 0o002 != 0
		|| (u32(runtime_info.st_mode) & 0o020 != 0 && u32(runtime_info.st_gid) != user.gid) {
		return error('unsafe system bus runtime directory')
	}
	if C.fchown(runtime, 0, user.gid) != 0 || C.fchmod(runtime, 0o775) != 0 {
		return error('cannot assign the system bus runtime directory')
	}
	path := '/usr/libexec/dbus-daemon-launch-helper'
	fd := C.open(&char(path.str), C.O_RDONLY | C.O_NOFOLLOW | C.O_CLOEXEC)
	if fd < 0 { return error('missing D-Bus activation helper') }
	defer { C.close(fd) }
	mut info := C.stat{}
	if C.fstat(fd, &info) != 0 || u32(info.st_mode) & 0o170000 != 0o100000 || u32(info.st_uid) != 0
		|| u32(info.st_mode) & 0o022 != 0 || info.st_nlink != 1 {
		return error('unsafe D-Bus activation helper')
	}
	if C.fchown(fd, 0, user.gid) != 0 || C.fchmod(fd, 0o4750) != 0 {
		return error('cannot set native D-Bus activation helper identity')
	}
	id := os.exec(['/usr/bin/dbus-uuidgen', '--ensure=/var/lib/dbus/machine-id'])
	if id.exit_code != 0 { return error('cannot initialize the system bus machine identity') }
}

fn main() {
	if '--system' in os.args[1..] || os.args[1..] == ['--prepare-system'] {
		prepare_bus() or {
			eprintln('vinix-dbus-launch: ' + err.msg())
			exit(1)
		}
		if os.args[1..] == ['--prepare-system'] { return }
	}
	os.execvp('/usr/libexec/vinix-dbus-daemon', os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
