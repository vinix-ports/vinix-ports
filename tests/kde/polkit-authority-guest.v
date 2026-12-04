// Static init for an actual Vinix system bus and Polkit authorization service.
module main

import os
import strconv
import time

#include <fcntl.h>
#include <grp.h>
#include <signal.h>
#include <sys/reboot.h>
#include <sys/syscall.h>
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
fn C.alarm(seconds u32) u32
fn C.reboot(command int) int
fn C.syscall(number i64, ...) i64
fn C._exit(code int)

struct Login {
	pid     int
	session u32
	gate    int
}

struct Result {
	status i32
	output string
}

fn require(ok bool, message string) ! {
	if !ok { return error(message) }
}

fn write_proc(path string, value string) ! {
	fd := C.open(&char(path.str), C.O_WRONLY)
	require(fd >= 0, 'cannot open ' + path)!
	defer { C.close(fd) }
	require(C.write(fd, value.str, u64(value.len)) == value.len, 'kernel rejected write: ' + path)!
}

fn read_proc(path string) !string {
	fd := C.open(&char(path.str), C.O_RDONLY)
	require(fd >= 0, 'cannot read ' + path)!
	defer { C.close(fd) }
	mut data := [1024]u8{}
	count := C.read(fd, &data[0], sizeof(data))
	require(count > 0 && count < data.len, 'invalid bounded proc response')!
	return data[..int(count)].bytestr()
}

fn read_all(fd int) !string {
	mut data := []u8{}
	mut block := [512]u8{}
	for {
		got := C.read(fd, &block[0], sizeof(block))
		if got == 0 { break }
		require(got > 0, 'cannot read child output')!
		data << block[..int(got)]
		require(data.len <= 65536, 'oversized child response')!
	}
	return data.bytestr()
}

fn drop(uid u32) {
	if C.setgroups(0, unsafe { nil }) != 0 || C.setgid(uid) != 0 || C.setuid(uid) != 0 {
		C._exit(120)
	}
}

fn login(uid u32, labeled bool) !Login {
	mut info := [2]i32{}
	mut gate := [2]i32{}
	require(C.pipe(&info[0]) == 0 && C.pipe(&gate[0]) == 0, 'cannot create login channels')!
	pid := C.fork()
	require(pid >= 0, 'cannot fork login')!
	if pid == 0 {
		C.close(info[0])
		C.close(gate[1])
		if labeled { write_proc('/proc/self/loginuid', uid.str()) or { C._exit(121) } }
		session := read_proc('/proc/self/sessionid') or {
			C._exit(122)
			return error('unreachable')
		}
		drop(uid)
		if C.write(info[1], session.str, u64(session.len)) != session.len { C._exit(123) }
		C.close(info[1])
		mut token := [1]u8{}
		if C.read(gate[0], &token[0], 1) != 1 { C._exit(124) }
		C._exit(0)
	}
	C.close(info[1])
	C.close(gate[0])
	session := strconv.parse_uint(read_all(info[0])!.trim_space(), 10, 32)!
	C.close(info[0])
	return Login{pid, u32(session), gate[1]}
}

fn release(child Login) {
	token := [u8(1)]!
	C.write(child.gate, &token[0], 1)
	C.close(child.gate)
	mut status := i32(0)
	C.waitpid(child.pid, &status, 0)
}

fn capture(uid u32, program string, arguments []string) !Result {
	mut output := [2]i32{}
	require(C.pipe(&output[0]) == 0, 'cannot create command channel')!
	pid := C.fork()
	require(pid >= 0, 'cannot fork command')!
	if pid == 0 {
		C.close(output[0])
		if C.dup2(output[1], 1) < 0 || C.dup2(output[1], 2) < 0 { C._exit(120) }
		C.close(output[1])
		C.alarm(15)
		drop(uid)
		os.execvp(program, arguments) or {
			eprintln(err)
			C._exit(121)
		}
		C._exit(122)
	}
	C.close(output[1])
	text := read_all(output[0])!
	C.close(output[0])
	mut status := i32(0)
	require(C.waitpid(pid, &status, 0) == pid, 'cannot wait for command')!
	return Result{status, text}
}

fn start_daemon(program string, arguments []string, log string) !int {
	pid := C.fork()
	require(pid >= 0, 'cannot fork daemon')!
	if pid == 0 {
		fd := C.open(&char(log.str), C.O_WRONLY | C.O_CREAT | C.O_TRUNC, 0o600)
		if fd < 0 || C.dup2(fd, 1) < 0 || C.dup2(fd, 2) < 0 { C._exit(120) }
		if fd > 2 { C.close(fd) }
		os.execvp(program, arguments) or {
			eprintln(err)
			C._exit(121)
		}
		C._exit(122)
	}
	return pid
}

fn check(uid u32, subject Login, action string, status i32) ! {
	result := capture(uid, '/usr/bin/pkcheck', ['--action-id', action, '--process',
		selector(subject, uid)!])!
	eprintln('VINIX POLKIT AUTHORITY CASE ' + action + ' status=' + result.status.str() + ': ' + result.output)
	require(result.status == status, 'authorization returned wrong status for ' + action)!
}

fn selector(subject Login, uid u32) !string {
	stat := read_proc('/proc/' + subject.pid.str() + '/stat')!
	end := stat.last_index(')') or { return error('missing process comm terminator') }
	fields := stat[end + 2..].fields()
	require(fields.len > 19, 'incomplete process creation record')!
	return subject.pid.str() + ',' + fields[19] + ',' + uid.str()
}

fn verify() ! {
	require(os.uname().sysname == 'Vinix', 'requires actual Vinix kernel')!
	version := capture(1000, '/usr/bin/dbus-daemon', ['--version'])!
	require(version.status == 0 && version.output.contains('1.16.4'), 'unprivileged D-Bus CLI forwarding failed')!
	denied := capture(1000, '/usr/bin/dbus-daemon', ['--prepare-system'])!
	require(denied.status == 256 && denied.output.contains('the system bus requires root setup'), 'unprivileged system-bus setup was not explicitly rejected')!
	require(!os.read_file('/etc/passwd')!.contains('messagebus:'), 'test requires first-start service-account creation')!
	first := login(1000, true)!
	defer { release(first) }
	second := login(1001, true)!
	defer { release(second) }
	unknown := login(1001, false)!
	defer { release(unknown) }
	require(first.session != 0 && second.session != 0 && first.session != second.session, 'invalid native login labels')!
	require(unknown.session == 0, 'unknown test subject unexpectedly has a session label')!
	write_proc('/proc/sys/kernel/seat_session', first.session.str())!
	daemon := start_daemon('/usr/bin/dbus-daemon', ['--system', '--nofork', '--nopidfile'], '/run/dbus.log')!
	for _ in 0 .. 100 {
		if os.exists('/run/dbus/system_bus_socket') { break }
		time.sleep(100 * time.millisecond)
	}
	require(os.exists('/run/dbus/system_bus_socket'), 'system bus did not start, pid=' + daemon.str())!
	require(os.read_file('/etc/passwd')!.contains('messagebus:'), 'system bus did not create its native account')!
	prepared := capture(0, '/usr/bin/dbus-daemon', ['--prepare-system'])!
	require(prepared.status == 0, 'system bus setup is not idempotent')!
	accounts := os.read_file('/etc/passwd')!
	bus_line := accounts.split_into_lines().filter(it.starts_with('messagebus:'))
	require(bus_line.len == 1, 'missing unique bus identity')!
	bus_uid := u32(strconv.parse_uint(bus_line[0].split(':')[2], 10, 32)!)
	helper := os.stat('/usr/libexec/dbus-daemon-launch-helper')!
	eprintln('VINIX DBUS HELPER mode=' + (helper.mode & 0o7777).str() + ' uid=' + helper.uid.str() + ' gid=' + helper.gid.str())
	eprintln('VINIX DBUS ACCOUNT ' + bus_line[0])
	os.chmod('/credentials-probe', 0o4755)!
	probe := os.stat('/credentials-probe')!
	require(probe.uid == 0 && probe.mode & 0o7777 == 0o4755, 'setuid probe ownership or mode was lost')!
	credentials := capture(bus_uid, '/credentials-probe', ['--credentials'])!
	eprintln('VINIX DBUS SUID PROBE status=' + credentials.status.str() + ': ' + credentials.output)
	pidfd := capture(1000, '/sbin/init', ['--pidfd', first.pid.str()])!
	eprintln('VINIX DBUS PIDFD METADATA status=' + pidfd.status.str() + ': ' + pidfd.output)
	require(pidfd.status == 0, 'cannot collect native pidfd metadata')!
	direct := os.exists('/root-polkit-start')
	if direct {
		start_daemon('/usr/lib/polkit-1/vinix-polkit-launch', [], '/run/polkit.log')!
		mut ready := false
		for _ in 0 .. 100 {
			owner := capture(0, '/usr/bin/dbus-send', ['--system', '--type=method_call', '--print-reply',
				'--reply-timeout=1000', '--dest=org.freedesktop.DBus', '/org/freedesktop/DBus',
				'org.freedesktop.DBus.NameHasOwner', 'string:org.freedesktop.PolicyKit1'])!
			if owner.status == 0 && owner.output.contains('boolean true') {
				ready = true
				break
			}
			time.sleep(100 * time.millisecond)
		}
		require(ready, 'Polkit did not claim its bus name after explicit root startup')!
	}
	api := capture(1000, '/polkit-session-api', [first.pid.str(), 'vinix-' + first.session.str()])!
	print(api.output)
	require(api.status == 0, 'native public session API failed')!
	check(1000, first, 'org.vinix.fixture.active', 0)!
	// allow_any=yes is deliberate: an unproved subject must still return an error.
	result := capture(1001, '/usr/bin/pkcheck', ['--action-id', 'org.vinix.fixture.active', '--process',
		selector(unknown, 1001)!])!
	eprintln('VINIX POLKIT AUTHORITY CASE unknown: ' + result.status.str() + ': ' + result.output)
	require(result.status == 32512
		&& result.output.contains('Error checking for authorization org.vinix.fixture.active:')
		&& result.output.contains('Code1: Child process exited with code 1'),
		'unknown session reached policy allow_any or failed without an explicit authority error')!
	write_proc('/proc/sys/kernel/seat_session', second.session.str())!
	check(1000, first, 'org.vinix.fixture.active', 256)!
	check(1001, second, 'org.vinix.fixture.active', 0)!
	api_inactive := capture(1000, '/polkit-session-api', [first.pid.str(),
		'vinix-' + first.session.str()])!
	require(api_inactive.status == 0, 'inactive native session disappeared from public API')!
	write_proc('/proc/sys/kernel/seat_session', first.session.str())!
	check(1000, first, 'org.vinix.fixture.active', 0)!
	if direct {
		eprintln('VINIX POLKIT DIRECT AUTHORITY CASES PASS; activation and PAM not qualified')
	}
	require(credentials.status == 0 && credentials.output.trim_space() == 'uid=' + bus_uid.str() + ' euid=0',
		'native setuid execution did not preserve the service real UID and gain effective root')!
}

fn main() {
	if os.args.len == 3 && os.args[1] == '--pidfd' {
		pid := strconv.atoi(os.args[2])!
		fd := C.syscall(C.SYS_pidfd_open, int(pid), int(0))
		assert fd >= 0
		defer { C.close(int(fd)) }
		println(read_proc('/proc/self/fdinfo/' + fd.str())!)
		return
	}
	if os.args[1..] == ['--credentials'] {
		println('uid=' + C.getuid().str() + ' euid=' + C.geteuid().str())
		return
	}
	fd := C.open(c'/dev/com1', C.O_WRONLY)
	if fd < 0 || C.dup2(fd, 1) < 0 || C.dup2(fd, 2) < 0 { C._exit(122) }
	if fd > 2 { C.close(fd) }
	verify() or {
		eprintln('VINIX POLKIT AUTHORITY GUEST FAIL: ' + err.msg())
		eprintln(os.read_file('/run/dbus.log') or { '' })
		eprintln(os.read_file('/run/polkit.log') or { '' })
		C.reboot(C.RB_POWER_OFF)
		C._exit(1)
	}
	eprintln('VINIX POLKIT AUTHORITY GUEST PASS')
	C.reboot(C.RB_POWER_OFF)
}
