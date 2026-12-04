// Static init for a tiny, disposable native Vinix session-identity guest.
module main

import os
import strconv

#include <fcntl.h>
#include <grp.h>
#include <sys/reboot.h>
#include <sys/wait.h>
#include <unistd.h>

fn C.open(path &char, flags int, ...) int
fn C.read(fd int, data voidptr, size u64) i64
fn C.write(fd int, data voidptr, size u64) i64
fn C.pipe(fds &i32) int
fn C.fork() int
fn C.waitpid(pid int, status &i32, options int) int
fn C.dup2(oldfd int, newfd int) int
fn C.setgroups(size u64, groups voidptr) int
fn C.setgid(gid u32) int
fn C.setuid(uid u32) int
fn C.reboot(command int) int
fn C._exit(code int)

struct Login {
	pid     int
	session u32
mut:
	gate int
	done bool
}

fn require(ok bool, message string) ! {
	if !ok { return error(message) }
}

fn read_pipe(fd int, limit int) !string {
	mut result := []u8{}
	mut block := [256]u8{}
	for {
		n := C.read(fd, &block[0], sizeof(block))
		if n < 0 { return error('pipe read failed') }
		if n == 0 { break }
		result << block[..int(n)]
		if result.len > limit { return error('oversized fixture response') }
		// Both fixture protocols are exactly one newline-terminated record.
		if result.contains(u8(`\n`)) {
			if result[result.len - 1] != `\n` || result.filter(it == `\n`).len != 1 {
				return error('expected one complete fixture response')
			}
			break
		}
	}
	return result.bytestr()
}

fn child_fail() {
	C._exit(120)
}

fn write_proc(path string, value string) ! {
	fd := C.open(&char(path.str), C.O_WRONLY)
	if fd < 0 { return error('cannot open ' + path) }
	defer { C.close(fd) }
	if C.write(fd, value.str, u64(value.len)) != value.len {
		return error('kernel rejected write to ' + path)
	}
}

fn read_proc(path string) !string {
	fd := C.open(&char(path.str), C.O_RDONLY)
	if fd < 0 { return error('cannot read ' + path) }
	defer { C.close(fd) }
	mut bytes := [256]u8{}
	n := C.read(fd, &bytes[0], sizeof(bytes))
	if n <= 0 || n >= bytes.len { return error('invalid bounded proc record') }
	return bytes[..int(n)].bytestr()
}

fn login(uid u32) !Login {
	// POSIX writes C int descriptors. V int is wider in the pinned compiler.
	mut info := [2]i32{}
	mut gate := [2]i32{}
	require(C.pipe(&info[0]) == 0 && C.pipe(&gate[0]) == 0, 'cannot create login pipes')!
	pid := C.fork()
	require(pid >= 0, 'cannot fork a kernel login')!
	if pid == 0 {
		C.close(info[0])
		C.close(gate[1])
		write_proc('/proc/self/loginuid', uid.str()) or {
			eprintln(err)
			child_fail()
		}
		mut blocked := false
		write_proc('/proc/self/loginuid', (uid + 100).str()) or { blocked = true }
		if !blocked { child_fail() }
		raw_session := read_proc('/proc/self/sessionid') or {
			child_fail()
			return error('unreachable')
		}
		session := raw_session.trim_space() + '\n'
		if C.setgroups(0, unsafe { nil }) != 0 || C.setgid(uid) != 0 || C.setuid(uid) != 0 {
			child_fail()
		}
		written := C.write(info[1], session.str, u64(session.len))
		if written != session.len { child_fail() }
		C.close(info[1])
		mut token := [1]u8{}
		if C.read(gate[0], &token[0], 1) != 1 { child_fail() }
		C.close(gate[0])
		C._exit(0)
	}
	C.close(info[1])
	C.close(gate[0])
	text := read_pipe(info[0], 64)!
	C.close(info[0])
	session := strconv.parse_uint(text.trim_space(), 10, 32)!
	require(session != 0, 'kernel returned an unlabeled login')!
	return Login{pid, u32(session), gate[1], false}
}

fn release(mut child Login) ! {
	if child.done { return }
	mut status := i32(0)
	if C.waitpid(child.pid, &status, C.WNOHANG) == child.pid {
		child.done = true
		C.close(child.gate)
		return error('login process exited before release: ${status}')
	}
	mut byte := [u8(1)]!
	require(C.write(child.gate, &byte[0], 1) == 1, 'cannot release login')!
	C.close(child.gate)
	require(C.waitpid(child.pid, &status, 0) == child.pid && status == 0, 'login exited unsuccessfully')!
	child.done = true
}

fn query(args []string, expected string, success bool) ! {
	query_as(65534, args, expected, success)!
}

fn query_as(uid u32, args []string, expected string, success bool) ! {
	mut output := [2]i32{}
	require(C.pipe(&output[0]) == 0, 'cannot create resolver output pipe')!
	pid := C.fork()
	require(pid >= 0, 'cannot fork service identity')!
	if pid == 0 {
		C.close(output[0])
		if C.dup2(output[1], 1) < 0 || C.dup2(output[1], 2) < 0 { child_fail() }
		C.close(output[1])
		// Model the unprivileged Polkit daemon, with no inherited root groups.
		if C.setgroups(0, unsafe { nil }) != 0 || C.setgid(uid) != 0 || C.setuid(uid) != 0 {
			child_fail()
		}
		os.execvp('/vinix-polkit-session', args) or { child_fail() }
		C._exit(121)
	}
	C.close(output[1])
	actual := read_pipe(output[0], 4096)!.trim_space()
	C.close(output[0])
	mut status := i32(0)
	require(C.waitpid(pid, &status, 0) == pid, 'cannot wait for resolver')!
	require((status == 0) == success, '${args}: unexpected exit ${status}: ${actual}')!
	if success { require(actual == expected, '${args}: expected ${expected}, got ${actual}')! }
	if !success {
		require(status == 256 && actual.starts_with('vinix-polkit-session: '),
			'${args}: helper failed without an explicit rejection: ${status}: ${actual}')!
	}
	eprintln('VINIX POLKIT SESSION CASE ${args.join(' ')}: ${actual}')
}

fn create_cache(suffix string, owner u32) !string {
	parent := '/run/vinix-polkit'
	os.mkdir_all(parent, mode: 0o755)!
	path := parent + '/session-cache.' + suffix
	os.mkdir(path, mode: 0o700)!
	os.chown(path, int(owner), int(owner))!
	return path
}

fn verify() ! {
	require(os.uname().sysname == 'Vinix', 'requires a real Vinix kernel')!
	query(['pid', os.getpid().str()], '', false)!
	mut first := login(1000)!
	defer { release(mut first) or {} }
	mut second := login(1001)!
	defer { release(mut second) or {} }
	require(first.session != second.session, 'distinct logins shared a kernel session id')!
	cache := create_cache('NativeFixture', 100)!
	fresh := create_cache('FreshFixture', 100)!
	foreign := create_cache('ForeignFixture', 1000)!
	write_proc('/proc/sys/kernel/seat_session', first.session.str())!
	query(['pid', first.pid.str()], 'vinix-${first.session}\t1000\t1\t1', true)!
	query_as(100, ['policy', 'pid', first.pid.str(), cache], 'vinix-${first.session}\t1000\t1\t1', true)!
	query_as(100, ['policy', 'session', 'vinix-${second.session}', cache], '', false)!
	query_as(1001, ['policy', 'pid', first.pid.str(), cache], '', false)!
	query_as(100, ['policy', 'pid', first.pid.str(), foreign], '', false)!
	query_as(100, ['policy', 'pid', first.pid.str(), '/tmp/forged-cache'], '', false)!
	query(['session', 'vinix-${second.session}'], 'vinix-${second.session}\t1001\tunknown\t0', true)!
	write_proc('/proc/sys/kernel/seat_session', second.session.str())!
	query_as(100, ['policy', 'session', 'vinix-${first.session}', cache], 'vinix-${first.session}\t1000\t1\t0', true)!
	query_as(100, ['policy', 'session', 'vinix-${first.session}', fresh], '', false)!
	query_as(100, ['observe', cache], second.session.str(), true)!
	query_as(100, ['policy', 'pid', second.pid.str(), cache], 'vinix-${second.session}\t1001\t1\t1', true)!
	query(['session', 'vinix-${first.session}'], 'vinix-${first.session}\t1000\tunknown\t0', true)!
	query(['pid', second.pid.str()], 'vinix-${second.session}\t1001\t1\t1', true)!
	release(mut first)!
	query(['pid', first.pid.str()], '', false)!
	query(['session', 'vinix-${first.session}'], '', false)!
	query_as(100, ['policy', 'session', 'vinix-${first.session}', cache], '', false)!
	write_proc('/proc/sys/kernel/seat_session', '0')!
	query_as(100, ['observe', cache], '0', true)!
	query_as(100, ['policy', 'pid', second.pid.str(), cache], 'vinix-${second.session}\t1001\t1\t0', true)!
	query(['pid', second.pid.str()], 'vinix-${second.session}\t1001\tunknown\t0', true)!
	query(['seat'], '0', true)!
	query(['pid', '../1'], '', false)!
	query(['session', 'other-1'], '', false)!
	release(mut second)!
}

fn main() {
	fd := C.open(c'/dev/com1', C.O_WRONLY)
	if fd < 0 || C.dup2(fd, 1) < 0 || C.dup2(fd, 2) < 0 { C._exit(122) }
	if fd > 2 { C.close(fd) }
	verify() or {
		eprintln('VINIX POLKIT SESSION GUEST FAIL: ' + err.msg())
		C.reboot(C.RB_POWER_OFF)
		C._exit(1)
	}
	eprintln('VINIX POLKIT SESSION GUEST PASS')
	C.reboot(C.RB_POWER_OFF)
}
