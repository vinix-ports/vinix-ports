// Actual native PAM -> unprivileged adapter -> shipped Vinix authd check.
module main

import os
import time

#flag -lpam
#include <security/pam_appl.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <grp.h>
#include <signal.h>
#include <sys/reboot.h>
#include <sys/wait.h>
#include <unistd.h>

struct C.pam_message {
	msg_style i32
	msg       &char
}

struct C.pam_response {
mut:
	resp         &char
	resp_retcode i32
}

struct C.pam_conv {
	conv        fn (i32, &&C.pam_message, &&C.pam_response, voidptr) i32
	appdata_ptr voidptr
}

@[typedef]
struct C.pam_handle_t {}

fn C.pam_start(service &char, user &char, conversation &C.pam_conv, handle &&C.pam_handle_t) int
fn C.pam_authenticate(handle &C.pam_handle_t, flags int) int
fn C.pam_end(handle &C.pam_handle_t, status int) int
fn C.calloc(count uint, size uint) voidptr
fn C.strdup(text &char) &char
fn C.free(memory voidptr)
fn C.fork() int
fn C.waitpid(pid int, status &i32, options int) int
fn C.setgroups(count uint, groups voidptr) int
fn C.setgid(gid u32) int
fn C.setuid(uid u32) int
fn C.open(path &char, flags int, ...) int
fn C.dup2(oldfd int, newfd int) int
fn C.kill(pid int, signal int) int
fn C.reboot(command int) int
fn C._exit(code int)

struct Secret {
	value string
}

fn converse(count i32, messages &&C.pam_message, output &&C.pam_response, context voidptr) i32 {
	if count <= 0 || count > 16 { return C.PAM_CONV_ERR }
	secret := unsafe { &Secret(context) }
	responses := unsafe { &C.pam_response(C.calloc(uint(count), sizeof(C.pam_response))) }
	if responses == unsafe { nil } { return C.PAM_BUF_ERR }
	for i in 0 .. count {
		message := unsafe { messages[i] }
		if message.msg_style == C.PAM_PROMPT_ECHO_OFF {
			unsafe { responses[i].resp = C.strdup(secret.value.str) }
		} else if message.msg_style !in [C.PAM_ERROR_MSG, C.PAM_TEXT_INFO] {
			for j in 0 .. count {
				unsafe { C.free(responses[j].resp) }
			}
			C.free(responses)
			return C.PAM_CONV_ERR
		}
	}
	unsafe { *output = responses }
	return C.PAM_SUCCESS
}

fn pam_case(user string, mode string) int {
	secret := Secret{
		value: match mode {
			'correct' { 'native-polkit-fixture-only' }
			'oversized' { 'x'.repeat(257) }
			else { 'incorrect-screenlock-fixture' }
		}
	}
	conversation := C.pam_conv{ conv: converse, appdata_ptr: unsafe { &secret } }
	mut handle := unsafe { &C.pam_handle_t(nil) }
	started := C.pam_start(c'vinix-screenlock', user.str, &conversation, &handle)
	if started != C.PAM_SUCCESS { return 100 }
	result := C.pam_authenticate(handle, 0)
	C.pam_end(handle, result)
	return if result == C.PAM_SUCCESS { 0 } else { 1 }
}

fn run_case(uid u32, name string, user string, secret string, allowed bool) ! {
	pid := C.fork()
	assert pid >= 0
	if pid == 0 {
		if C.setgroups(0, unsafe { nil }) != 0 || C.setgid(uid) != 0 || C.setuid(uid) != 0 {
			C._exit(120)
		}
		os.execvp('/sbin/init', ['--case', user, secret]) or { C._exit(121) }
		C._exit(122)
	}
	mut status := i32(0)
	assert C.waitpid(pid, &status, 0) == pid
	println('SCREENLOCK PAM ' + name + ': status=' + status.str())
	assert status == if allowed { 0 } else { 256 }, 'unexpected native PAM result: ' + name
}

fn verify() ! {
	assert os.uname().sysname == 'Vinix'
	assert os.stat('/usr/libexec/vinix-screenlock-auth')!.mode & 0o6000 == 0
	pid := C.fork()
	assert pid >= 0
	if pid == 0 {
		os.execvp('/usr/sbin/vinix-authd', ['--foreground']) or { C._exit(121) }
		C._exit(122)
	}
	for _ in 0 .. 100 {
		if os.exists('/run/vinix/auth.sock') { break }
		time.sleep(100 * time.millisecond)
	}
	assert os.exists('/run/vinix/auth.sock')
	run_case(1000, 'own correct password', 'native-admin', 'correct', true)!
	run_case(1001, 'other caller cannot verify admin', 'native-admin', 'correct', false)!
	run_case(1000, 'different PAM user', 'native-other', 'correct', false)!
	run_case(1000, 'unknown PAM user', 'missing-fixture-user', 'correct', false)!
	run_case(1000, 'wrong password', 'native-admin', 'wrong', false)!
	run_case(1000, 'oversized password', 'native-admin', 'oversized', false)!
	assert C.kill(pid, C.SIGTERM) == 0
	mut status := i32(0)
	assert C.waitpid(pid, &status, 0) == pid
	run_case(1000, 'unavailable service fails closed', 'native-admin', 'correct', false)!
}

fn main() {
	if os.args.len == 4 && os.args[1] == '--case' {
		assert C.getuid() != 0 && C.geteuid() == C.getuid()
		exit(pam_case(os.args[2], os.args[3]))
	}
	fd := C.open(c'/dev/com1', C.O_WRONLY)
	if fd < 0 || C.dup2(fd, 1) < 0 || C.dup2(fd, 2) < 0 { C._exit(122) }
	if fd > 2 { C.close(fd) }
	verify() or {
		eprintln('VINIX SCREENLOCK PAM FAIL: ' + err.msg())
		C.reboot(C.RB_POWER_OFF)
		C._exit(1)
	}
	println('VINIX SCREENLOCK PAM PASS')
	C.reboot(C.RB_POWER_OFF)
}
