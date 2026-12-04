module main

import os

#flag -lpam
#flag -D_GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <security/pam_modutil.h>
#include <sys/wait.h>
#include <unistd.h>

fn C.open(path &char, flags int, ...) int
fn C.fcntl(fd int, command int, ...) int
fn C.pipe(fds &i32) int
fn C.fork() int
fn C.waitpid(pid int, status &i32, options int) int
fn C.dup2(fd int, target int) int
fn C.read(fd int, data voidptr, size u64) i64
fn C.write(fd int, data voidptr, size u64) i64
fn C.alarm(seconds u32) u32
fn C.pam_modutil_sanitize_helper_fds(handle voidptr, stdin_mode int, stdout_mode int, stderr_mode int) int
fn C._exit(code int)

fn main() {
	fd := C.open(c'/dev/null', C.O_RDWR)
	assert fd >= 0
	high := C.fcntl(fd, C.F_DUPFD, int(40))
	assert high >= 40
	mut channel := [2]i32{}
	assert C.pipe(&channel[0]) == 0
	pid := C.fork()
	assert pid >= 0
	if pid == 0 {
		C.close(channel[0])
		assert C.dup2(channel[1], 1) == 1
		C.alarm(10)
		ignore := C.PAM_MODUTIL_IGNORE_FD
		assert C.pam_modutil_sanitize_helper_fds(unsafe { nil }, ignore, ignore, ignore) == 0
		assert C.fcntl(high, C.F_GETFD) == -1 && C.errno == C.EBADF
		token := u8(1)
		assert C.write(1, &token, 1) == 1
		C._exit(0)
	}
	C.close(channel[1])
	mut token := u8(0)
	assert C.read(channel[0], &token, 1) == 1 && token == 1
	C.close(channel[0])
	mut status := i32(0)
	assert C.waitpid(pid, &status, 0) == pid && status == 0
	assert C.fcntl(high, C.F_GETFD) >= 0 && C.fcntl(fd, C.F_GETFD) >= 0
	C.close(high)
	C.close(fd)
	println('PAM fork helper closed inherited descriptors and preserved its parent table')
}
