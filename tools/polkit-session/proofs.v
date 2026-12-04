// Keep only locality observations actually proved by the native kernel.
module main

import os

#flag -D_GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <pwd.h>
#include <stdio.h>
#include <sys/stat.h>
#include <unistd.h>

struct C.passwd {
	pw_uid u32
}

fn C.getpwnam(name &char) &C.passwd
fn C.open(path &char, flags int, ...) int
fn C.openat(directory int, path &char, flags int, ...) int
fn C.fstat(fd int, result &C.stat) int
fn C.renameat(old_directory int, old_path &char, new_directory int, new_path &char) int
fn C.unlinkat(directory int, path &char, flags int) int
fn C.write(fd int, buffer voidptr, size u64) i64

const proof_parent = '/run/vinix-polkit'
const proof_prefix = proof_parent + '/session-cache.'

struct ProofCache {
	fd    int
	owner u32
}

struct LocalProof {
	found bool
	uid   u32
}

fn directory_fd(path string, uid u32, private bool) !int {
	fd := C.open(&char(path.str), C.O_RDONLY | C.O_DIRECTORY | C.O_NOFOLLOW | C.O_CLOEXEC)
	if fd < 0 { return error('cannot open protected session directory') }
	mut info := C.stat{}
	if C.fstat(fd, &info) != 0 || u32(info.st_mode) & 0o170000 != 0o040000
		|| u32(info.st_uid) != uid || u32(info.st_mode) & 0o022 != 0
		|| (private && u32(info.st_mode) & 0o7777 != 0o700) {
		C.close(fd)
		return error('session directory has unsafe ownership or permissions')
	}
	return fd
}

fn open_proof_cache(path string, owner u32) !ProofCache {
	return ProofCache{directory_fd(path, owner, true)!, owner}
}

fn (cache ProofCache) close() {
	C.close(cache.fd)
}

fn production_cache(path string) !ProofCache {
	// The root activation launcher must create a fresh directory for each
	// daemon lifetime. No prior boot's session identifiers are trusted again.
	if !path.starts_with(proof_prefix) { return error('unexpected locality cache location') }
	suffix := path[proof_prefix.len..]
	if suffix.len < 6 || suffix.len > 48 || !suffix.bytes().all(it.is_alnum()) {
		return error('invalid locality cache identifier')
	}
	account := C.getpwnam(c'_polkitd')
	if account == unsafe { nil } { return error('missing Polkit service account') }
	uid := account.pw_uid
	if uid < 100 || uid > 999 || u32(C.geteuid()) != uid {
		return error('locality proofs require the dedicated Polkit service identity')
	}
	for parent in ['/run', proof_parent] {
		fd := directory_fd(parent, 0, false)!
		C.close(fd)
	}
	return open_proof_cache(path, uid)
}

fn (cache ProofCache) lookup(id u32) !LocalProof {
	name := id.str()
	fd := C.openat(cache.fd, &char(name.str), C.O_RDONLY | C.O_NOFOLLOW | C.O_CLOEXEC)
	if fd < 0 {
		if C.errno == C.ENOENT { return LocalProof{} }
		return error('cannot open locality proof')
	}
	defer { C.close(fd) }
	mut info := C.stat{}
	if C.fstat(fd, &info) != 0 || u32(info.st_mode) & 0o170000 != 0o100000
		|| u32(info.st_uid) != cache.owner || u32(info.st_mode) & 0o7777 != 0o600
		|| info.st_size <= 0 || info.st_size > 64 {
		return error('invalid locality proof file')
	}
	mut buffer := [64]u8{}
	got := C.read(fd, &buffer[0], sizeof(buffer))
	if got != info.st_size { return error('incomplete locality proof') }
	text := buffer[..int(got)].bytestr()
	if !text.ends_with('\n') { return error('unterminated locality proof') }
	parts := text[..text.len - 1].split('\t')
	if parts.len != 2 || parts[0] != 'vinix-${id}' {
		return error('malformed locality proof')
	}
	uid := decimal(parts[1])!
	if uid == u32(0xffffffff) { return error('unlabeled locality proof') }
	return LocalProof{true, uid}
}

fn (cache ProofCache) remember(session Session) ! {
	if !session.active {
		return error('only a kernel-proved active seat can create a locality proof')
	}
	name := session.id.str()
	temporary := '.${session.id}.${os.getpid()}.new'
	fd := C.openat(cache.fd, &char(temporary.str),
		C.O_WRONLY | C.O_CREAT | C.O_EXCL | C.O_NOFOLLOW | C.O_CLOEXEC, 0o600)
	if fd < 0 { return error('cannot create locality proof') }
	defer {
		C.close(fd)
		C.unlinkat(cache.fd, &char(temporary.str), 0)
	}
	text := 'vinix-${session.id}\t${session.uid}\n'
	if C.write(fd, text.str, u64(text.len)) != text.len {
		return error('cannot write complete locality proof')
	}
	if C.renameat(cache.fd, &char(temporary.str), cache.fd, &char(name.str)) != 0 {
		return error('cannot publish locality proof')
	}
}

fn (cache ProofCache) policy(session Session) !string {
	if session.id == 0 || session.uid == u32(0xffffffff) {
		return error('no kernel login identity')
	}
	previous := cache.lookup(session.id)!
	if previous.found && previous.uid != session.uid {
		return error('kernel session owner differs from its locality proof')
	}
	if !previous.found {
		if !session.active { return error('session locality has not been proved') }
		cache.remember(session)!
	}
	flag := if session.active { '1' } else { '0' }
	return 'vinix-${session.id}\t${session.uid}\t1\t${flag}'
}

fn policy_command(args []string) !string {
	cache := production_cache(args[3])!
	defer { cache.close() }
	session := match args[1] {
		'pid' { session_for_pid('/proc', decimal(args[2])!)! }
		'session' {
			if !args[2].starts_with('vinix-') { return error('unknown session namespace') }
			session_by_id('/proc', decimal(args[2][6..])!)!
		}
		else { return error('unknown policy subject') }
	}
	return cache.policy(session)
}

fn observe_command(path string) !string {
	cache := production_cache(path)!
	defer { cache.close() }
	id := seat('/proc')!
	if id != 0 {
		session := session_by_id('/proc', id)!
		if !session.active { return error('seat changed while observing locality') }
		cache.policy(session)!
	}
	return id.str()
}
