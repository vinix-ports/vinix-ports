// Exercise the production bridge's inherited-terminal path on a real PTY.
module main

import time

#flag -D_GNU_SOURCE
#include <fcntl.h>
#include <stdlib.h>
#include <unistd.h>
#include <errno.h>

fn C.posix_openpt(i32) i32
fn C.grantpt(i32) i32
fn C.unlockpt(i32) i32
fn C.ptsname(i32) &char
fn C.open(&char, i32, ...voidptr) i32
fn C.close(i32) i32
fn C.dup(i32) i32
fn C.dup2(i32, i32) i32
fn C.fcntl(i32, i32, ...voidptr) i32
fn C.read(i32, voidptr, usize) isize
fn C.write(i32, voidptr, usize) isize
fn C.vxi_open_device(&char) i32
fn C.vxi_raw_keyboard(i32) i32
fn C.vxi_restore_keyboard(i32)

fn main() {
	// This hosted check requires that /dev/console cannot be opened, so a
	// successful read below must use the inherited descriptor, not that path.
	direct := C.open(c'/dev/console', C.O_RDONLY | C.O_NONBLOCK)
	assert direct < 0, 'fixture requires an unavailable or inaccessible host console'
	saved := C.dup(0)
	assert saved >= 0
	defer {
		C.dup2(saved, 0)
		C.close(saved)
	}
	master := C.posix_openpt(C.O_RDWR | C.O_NOCTTY | C.O_NONBLOCK)
	assert master >= 0
	defer { C.close(master) }
	assert C.grantpt(master) == 0 && C.unlockpt(master) == 0
	slave := C.open(C.ptsname(master), C.O_RDWR | C.O_NOCTTY)
	assert slave >= 0
	defer { C.close(slave) }
	assert C.dup2(slave, 0) == 0
	assert C.vxi_open_device(c'/vinix-nonexistent-pointer-fixture') < 0, 'other devices must not fall back to stdin'
	keyboard := C.vxi_open_device(c'/dev/console')
	assert keyboard > 0 && keyboard != slave && keyboard != master
	defer {
		C.vxi_restore_keyboard(keyboard)
		C.close(keyboard)
	}
	assert C.fcntl(keyboard, C.F_GETFL) & C.O_NONBLOCK != 0
	assert C.vxi_raw_keyboard(keyboard) == 1, 'real inherited terminal did not enter raw mode'
	assert C.write(master, c'a', 1) == 1
	mut byte := u8(0)
	mut count := isize(-1)
	for _ in 0 .. 100 {
		count = C.read(keyboard, &byte, 1)
		if count == 1 { break }
		time.sleep(10 * time.millisecond)
	}
	assert count == 1 && byte == `a`, 'production bridge did not read the real PTY byte'
	empty := C.open(c'/dev/null', C.O_RDONLY)
	assert empty >= 0
	defer { C.close(empty) }
	assert C.dup2(empty, 0) == 0
	assert C.vxi_open_device(c'/dev/console') < 0, 'non-terminal stdin must be rejected'
	println('Production bridge: inherited real PTY raw input PASS; other devices and non-terminal stdin rejected')
}
