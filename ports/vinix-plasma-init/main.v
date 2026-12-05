// SPDX-License-Identifier: GPL-2.0-or-later
module main

import os
import time

#include <signal.h>
#include <errno.h>
#include <sys/wait.h>
#include <sys/reboot.h>
#include <unistd.h>
#include <fcntl.h>

fn C.fork() i32
fn C.waitpid(i32, &i32, i32) i32
fn C.kill(i32, i32) i32
fn C.signal(i32, voidptr) voidptr
fn C.reboot(i32) i32
fn C.sync()
fn C._exit(i32)
fn C.open(&char, i32, ...voidptr) i32
fn C.dup2(i32, i32) i32
fn C.close(i32) i32
fn C.isatty(i32) i32

@[c: '__atomic_load_n']
fn C.request_load(&i32, i32) i32

@[c: '__atomic_store_n']
fn C.request_store(&i32, i32, i32)

__global requested = i32(0)

fn request(signal i32) {
	unsafe { C.request_store(&requested, signal, 0) }
}

fn pending() i32 {
	return unsafe { C.request_load(&requested, 0) }
}

// Fork without an os.Process handle: PID 1 must also reap adopted children.
fn start(program string, args []string) i32 {
	pid := C.fork()
	if pid == 0 {
		for signal in [C.SIGHUP, C.SIGTERM, C.SIGUSR1, C.SIGUSR2, C.SIGINT, C.SIGPIPE] {
			unsafe { C.signal(signal, C.SIG_DFL) }
		}
		if program == '/usr/sbin/vinix-session' {
			// Reopen through VFS as the system so the inherited handle is
			// seat-gated. Only the current login may read it after dropping root.
			console := C.open(c'/dev/console', C.O_RDONLY | C.O_NONBLOCK | C.O_NOFOLLOW)
			if console < 0 || C.isatty(console) == 0 || C.dup2(console, 0) != 0 {
				eprintln('plasma-init: cannot attach the login console')
				C._exit(126)
			}
			if console > 2 { C.close(console) }
		}
		os.execvp(program, args) or {
			eprintln('plasma-init: cannot execute ' + program + ': ' + err.msg())
		}
		C._exit(127)
	}
	if pid < 0 { eprintln('plasma-init: cannot fork a service') }
	return pid
}

fn prepare(program string, args []string) {
	if !os.is_executable(program) { return }
	pid := start(program, args)
	if pid <= 0 { return }
	mut status := i32(0)
	for C.waitpid(pid, &status, 0) < 0 {
		if pending() != 0 || C.errno != C.EINTR { return }
	}
	if status != 0 { eprintln('plasma-init: optional boot preparation failed: ' + program) }
}

fn prepare_ice_directory() ! {
	// libICE requires this shared socket directory to be created by root.
	path := '/tmp/.ICE-unix'
	if !os.exists(path) { os.mkdir(path, mode: 0o1777)! }
	info := os.lstat(path)!
	if info.mode & 0o170000 != 0o040000 || info.uid != 0 {
		return error('the ICE socket directory must be a root-owned directory')
	}
	os.chmod(path, 0o1777)!
}

fn boot() ! {
	if os.getpid() != 1 || os.uname().sysname != 'Vinix' {
		return error('the supervisor may only run as Vinix PID 1')
	}
	for program in ['/usr/sbin/vinix-session', '/usr/bin/vinix-plasma-session', '/usr/bin/dbus-daemon'] {
		if !os.is_executable(program) { return error('missing boot service: ' + program) }
	}
	prepare_ice_directory()!
	for key, value in {
		'HOME':                 '/root'
		'USER':                 'root'
		'LOGNAME':              'root'
		'TERM':                 'linux'
		'PATH':                 '/usr/local/bin:/bin:/sbin:/usr/bin:/usr/sbin'
		'SHELL':                '/bin/zsh'
		'XDG_RUNTIME_DIR':      '/run'
		'VINIX_SYSTEM_SESSION': '1'
	} {
		os.setenv(key, value, true)
	}
	os.chdir('/root')!
	for signal in [C.SIGHUP, C.SIGTERM, C.SIGUSR1, C.SIGUSR2] {
		unsafe { C.signal(signal, voidptr(request)) }
	}
	unsafe { C.signal(C.SIGPIPE, C.SIG_IGN) }
	prepare('/usr/bin/vinix-wine-host', ['--prepare-socket-parent'])
	prepare('/usr/sbin/vinix-volume', ['boot-restore'])
	for program in ['/usr/libexec/vinix-security-audit-supervise', '/usr/sbin/vinix-security-events',
		'/usr/libexec/vinix-diagnostics-boot'] {
		if os.is_executable(program) { start(program, []) }
	}
	mut bus := i32(0)
	mut manager := i32(0)
	mut bus_after := i64(0)
	mut manager_after := i64(0)
	mut power_deadline := i64(0)
	mut power_signal := i32(0)
	for {
		signal := pending()
		if signal != 0 {
			unsafe { C.request_store(&requested, 0, 0) }
			if signal == C.SIGHUP {
				if manager > 0 { C.kill(manager, signal) }
			} else if power_signal == 0 {
				power_signal = signal
				power_deadline = time.sys_mono_now() + 20 * time.second
				// The account manager revokes seats, ends users' sessions and
				// performs its normal shutdown before the fallback below.
				if manager > 0 { C.kill(manager, signal) }
			}
		}
		mut status := i32(0)
		for {
			pid := C.waitpid(-1, &status, C.WNOHANG)
			if pid <= 0 { break }
			if pid == bus {
				bus = 0
				bus_after = time.sys_mono_now() + 3 * time.second
				eprintln('plasma-init: system bus exited; retrying in three seconds')
			}
			if pid == manager {
				manager = 0
				manager_after = time.sys_mono_now() + time.second
				eprintln('plasma-init: graphical manager exited')
			}
		}
		now := time.sys_mono_now()
		if power_signal != 0 {
			if manager == 0 || now >= power_deadline {
				C.kill(-1, C.SIGTERM)
				time.sleep(time.second)
				C.kill(-1, C.SIGKILL)
				C.sync()
				command := if power_signal == C.SIGTERM {
					C.RB_AUTOBOOT
				} else if power_signal == C.SIGUSR1 {
					C.RB_HALT_SYSTEM
				} else {
					C.RB_POWER_OFF
				}
				C.reboot(command)
				eprintln('plasma-init: kernel refused the power request')
				// A failed shutdown cannot safely start another login manager.
				for { time.sleep(time.second) }
			}
		} else {
			if bus <= 0 && now >= bus_after {
				bus = start('/usr/bin/dbus-daemon', ['--system', '--nofork', '--nopidfile'])
				bus_after = now + 3 * time.second
			}
			if manager <= 0 && now >= manager_after {
				println('Vinix: starting Plasma through the account manager')
				manager = start('/usr/sbin/vinix-session', ['graphical', '--desktop',
					'/usr/bin/vinix-plasma-session'])
				manager_after = now + 3 * time.second
			}
		}
		time.sleep(100 * time.millisecond)
	}
}

fn main() {
	if os.args[1..] == ['--version'] {
		println('vinix-plasma-init 0.1.0')
		return
	}
	if os.args[1..] == ['--help'] {
		println('usage: vinix-plasma-init\nVinix PID 1 for the Plasma image.')
		return
	}
	if os.args.len != 1 {
		eprintln('plasma-init: unknown arguments')
		exit(2)
	}
	boot() or {
		eprintln('plasma-init: ' + err.msg())
		if os.getpid() == 1 {
			for { time.sleep(time.second) }
		}
		exit(1)
	}
}
