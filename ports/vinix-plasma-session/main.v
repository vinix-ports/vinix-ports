// SPDX-License-Identifier: GPL-2.0-or-later
// Start Plasma after Vinix's account manager has granted the user the seat.
module main

import crypto.rand
import os
import time

#include <fcntl.h>
#include <signal.h>
#include <unistd.h>
#include <X11/Xlib.h>
#flag -lX11

fn C.getuid() u32
fn C.open(&char, i32, ...voidptr) i32
fn C.close(i32) i32
fn C.dup2(i32, i32) i32
fn C.fcntl(i32, i32, ...voidptr) i32
fn C.signal(i32, fn (i32)) voidptr
fn C.XOpenDisplay(&char) voidptr
fn C.XCloseDisplay(voidptr) i32

@[c: '__atomic_load_n']
fn C.stop_load(&i32, i32) i32

@[c: '__atomic_store_n']
fn C.stop_store(&i32, i32, i32)

__global stopping = i32(0)

fn stop_signal(signal i32) {
	unsafe { C.stop_store(&stopping, signal, 0) }
}

fn stopped() i32 {
	return unsafe { C.stop_load(&stopping, 0) }
}

fn require(ok bool, message string) ! {
	if !ok { return error(message) }
}

fn stop(mut child os.Process) {
	if child.is_alive() { child.signal_term() }
	for _ in 0 .. 50 {
		if !child.is_alive() { break }
		time.sleep(100 * time.millisecond)
	}
	if child.is_alive() { child.signal_kill() }
	child.wait()
	child.close()
}

fn private_log(runtime string) ! {
	path := runtime + '/plasma-session.log'
	fd := C.open(path.str, C.O_WRONLY | C.O_CREAT | C.O_APPEND | C.O_NOFOLLOW, u32(0o600))
	require(fd >= 0, 'cannot open the session log')!
	defer { if fd > 2 { C.close(fd) } }
	require(C.dup2(fd, 1) == 1 && C.dup2(fd, 2) == 2, 'cannot redirect session output')!
}

fn runtime_directory() !string {
	uid := C.getuid()
	require(uid != 0, 'start Plasma through vinix-session as an ordinary account')!
	runtime := os.getenv('XDG_RUNTIME_DIR')
	require(os.is_abs_path(runtime) && !os.is_link(runtime), 'missing private login runtime directory')!
	info := os.lstat(runtime)!
	require(info.mode & 0o170000 == 0o040000 && info.uid == uid && info.mode & 0o077 == 0,
		'the login runtime directory must belong to this user and be private')!
	return runtime
}

fn session() !int {
	runtime := runtime_directory()!
	for program in ['Xorg', 'xauth', 'dbus-run-session', 'dbus-send', 'startplasma-x11', 'vinix-xinput'] {
		require(os.is_executable('/usr/bin/' + program), 'missing installed program: ' + program)!
	}
	// The native greeter owns this channel. Its desktop child keeps it, but
	// unrelated X11 and D-Bus children must not keep the channel alive.
	if os.getenv('VINIX_SESSION_FD') == '3' {
		require(C.fcntl(3, C.F_SETFD, C.FD_CLOEXEC) == 0, 'cannot protect the login control channel')!
	}
	private_log(runtime)!
	for signal in [C.SIGTERM, C.SIGINT, C.SIGHUP] { C.signal(signal, stop_signal) }
	for key, value in {
		'DISPLAY':               ':0'
		'XDG_SESSION_TYPE':      'x11'
		'XDG_SESSION_DESKTOP':   'KDE'
		'XDG_CURRENT_DESKTOP':   'KDE'
		'KDE_SESSION_VERSION':   '6'
		'KDE_FULL_SESSION':      'true'
		'QT_QPA_PLATFORM':       'xcb'
		'QT_QUICK_BACKEND':      'software'
		'QT_XCB_GL_INTEGRATION': 'none'
		'KWIN_COMPOSE':          'N'
		'QT_QPA_FONTDIR':        '/usr/share/fonts/dejavu'
	} {
		os.setenv(key, value, true)
	}
	// A new cookie belongs to this login only. Never disable X11 access control.
	authority := runtime + '/plasma-Xauthority-' + os.getpid().str()
	fd := C.open(authority.str, C.O_WRONLY | C.O_CREAT | C.O_EXCL | C.O_NOFOLLOW, u32(0o600))
	require(fd >= 0, 'cannot create the private X11 authority file')!
	C.close(fd)
	defer { os.rm(authority) or {} }
	os.setenv('XAUTHORITY', authority, true)
	cookie := rand.bytes(16)!.hex()
	mut xauth := os.new_process('/usr/bin/xauth')
	xauth.set_args(['-q', '-f', authority])
	xauth.set_redirect_stdio()
	xauth.run()
	defer { stop(mut xauth) }
	// Keep the cookie out of command-line arguments and process listings.
	xauth.stdin_write('add :0 MIT-MAGIC-COOKIE-1 ${cookie}\nexit\n')
	for _ in 0 .. 200 {
		if !xauth.is_alive() { break }
		time.sleep(25 * time.millisecond)
	}
	require(!xauth.is_alive(), 'X11 authentication setup timed out')!
	xauth.wait()
	require(xauth.code == 0, 'cannot prepare X11 authentication: ' + xauth.stderr_slurp())!
	mut xorg := os.new_process('/usr/bin/Xorg')
	// The packaged /etc/X11/xorg.conf selects Vinix's real framebuffer driver.
	xorg.set_args([':0', '-auth', authority, '-logfile', runtime + '/Xorg.log', '-nolisten', 'tcp',
		'-noreset', '-dumbSched', '-keeptty'])
	xorg.run()
	defer { stop(mut xorg) }
	mut ready := false
	for _ in 0 .. 240 {
		require(stopped() == 0, 'session startup was interrupted')!
		require(xorg.is_alive(), 'Xorg exited; see the private Xorg.log')!
		display := C.XOpenDisplay(c':0')
		if display != unsafe { nil } {
			C.XCloseDisplay(display)
			ready = true
			break
		}
		time.sleep(250 * time.millisecond)
	}
	require(ready, 'Xorg did not accept the authenticated session connection')!
	mut input := os.new_process('/usr/bin/vinix-xinput')
	input.run()
	defer { stop(mut input) }
	// Always establish a fresh bus; inherited addresses may name the greeter.
	os.unsetenv('DBUS_SESSION_BUS_ADDRESS')
	os.unsetenv('DBUS_SESSION_BUS_PID')
	mut plasma := os.new_process('/usr/bin/dbus-run-session')
	plasma.set_args(['--', '/usr/bin/vinix-plasma-session', '--session-bus'])
	plasma.run()
	defer { stop(mut plasma) }
	for plasma.is_alive() && stopped() == 0 {
		require(xorg.is_alive(), 'Xorg exited during the Plasma session')!
		require(input.is_alive(), 'the native X11 input bridge exited')!
		time.sleep(250 * time.millisecond)
	}
	if stopped() != 0 { return 128 + int(stopped()) }
	plasma.wait()
	return plasma.code
}

fn run() !int {
	args := os.args[1..]
	if args == ['--version'] {
		println('vinix-plasma-session 0.1.0')
		return 0
	}
	if args == ['--help'] {
		println('usage: vinix-plasma-session [--greeter | --register-only]\nStart through the Vinix account manager with the display seat.')
		return 0
	}
	require(os.uname().sysname == 'Vinix', 'this launcher requires the Vinix display seat')!
	if args in [['--greeter'], ['--register-only']] {
		// Reuse Vinix's actual password and first-account protocol unchanged.
		os.execvp('/usr/bin/vinix-desktop', args)!
		return 127
	}
	if args == ['--session-bus'] { return bus_session()! }
	require(args.len == 0, 'unknown session arguments; use --help')!
	return session()!
}

fn main() {
	code := run() or {
		eprintln('vinix-plasma-session: ' + err.msg())
		1
	}
	exit(code)
}
