// PAM adapter for an unprivileged screen locker. The authentication daemon
// checks the socket peer's UID; this program never changes credentials.
module main

import authclient
import authproto
import os

#include <unistd.h>
#include <errno.h>
#include <string.h>

fn C.getuid() u32
fn C.geteuid() u32
fn C.read(fd int, buffer voidptr, length u64) i64
fn C.explicit_bzero(buffer voidptr, length uint)

fn authenticate() ! {
	if os.args.len != 1 || os.getenv('PAM_TYPE') != 'auth' || C.getuid() != C.geteuid() {
		return error('requires an ordinary PAM authentication caller')
	}
	name := os.getenv('PAM_USER')
	if name == '' { return error('missing PAM user') }
	mut identity := authclient.ask_root(authclient.default_socket, authproto.op_info)!
	defer { identity.close() }
	if identity.code != authproto.status_ok || identity.fields.len < 1 || identity.text(0) != name {
		return error('PAM user is not the authenticated socket peer')
	}
	// PAM supplies raw bytes without a line ending. Preserve them exactly and
	// bound the input by the pinned protocol's maximum field size. Authd owns
	// the password policy, locked-account checks and per-account throttle.
	mut password := []u8{len: authproto.max_field + 1}
	defer {
		C.explicit_bzero(password.data, uint(password.len))
		unsafe { password.free() }
	}
	mut length := 0
	for length < password.len {
		got := unsafe { C.read(0, &password[length], u64(password.len - length)) }
		if got < 0 && C.errno == C.EINTR { continue }
		if got < 0 { return error('cannot read PAM password') }
		if got == 0 { break }
		length += int(got)
	}
	if length == 0 || length > authproto.max_field { return error('invalid password length') }
	mut answer := authclient.ask_root(authclient.default_socket, authproto.op_verify,
		name.bytes(), password[..length])!
	defer { answer.close() }
	if answer.code != authproto.status_ok || answer.fields.len != 2 || answer.text(0) != name
		|| answer.text(1) != C.getuid().str() {
		return error('authentication refused')
	}
}

fn main() {
	authenticate() or { exit(1) }
}
