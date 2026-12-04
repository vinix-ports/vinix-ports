// Actual Xorg window management and synthetic input in a disposable Vinix VM.
module main

import os
import time

#include <X11/Xlib.h>
#include <X11/Xatom.h>
#include <X11/Xutil.h>
#include <X11/extensions/XTest.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/reboot.h>
#flag -lX11
#flag -lXtst

@[typedef]
struct C.XImage {}

@[typedef]
struct C.XKeyEvent {
	keycode u32
}

@[typedef]
struct C.XEvent {
	type i32
	xkey C.XKeyEvent
}

fn C.XOpenDisplay(&char) voidptr
fn C.XDefaultRootWindow(voidptr) u64
fn C.XInternAtom(voidptr, &char, int) u64
fn C.XGetSelectionOwner(voidptr, u64) u64
fn C.XCreateSimpleWindow(voidptr, u64, int, int, u32, u32, u32, u64, u64) u64
fn C.XStoreName(voidptr, u64, &char) int
fn C.XSelectInput(voidptr, u64, i64) int
fn C.XMapWindow(voidptr, u64) int
fn C.XDestroyWindow(voidptr, u64) int
fn C.XMoveResizeWindow(voidptr, u64, int, int, u32, u32) int
fn C.XQueryTree(voidptr, u64, &u64, &u64, &&u64, &u32) int
fn C.XGetWindowProperty(voidptr, u64, u64, i64, i64, int, u64, &u64, &i32, &u64, &u64, &&u8) int
fn C.XGetGeometry(voidptr, u64, &u64, &i32, &i32, &u32, &u32, &u32, &u32) int
fn C.XTranslateCoordinates(voidptr, u64, u64, int, int, &i32, &i32, &u64) int
fn C.XGetInputFocus(voidptr, &u64, &i32) int
fn C.XGetImage(voidptr, u64, int, int, u32, u32, u64, int) &C.XImage
fn C.XGetPixel(&C.XImage, int, int) u64
fn C.XDestroyImage(&C.XImage) int
fn C.XTestFakeMotionEvent(voidptr, int, int, int, u64) int
fn C.XTestFakeButtonEvent(voidptr, u32, int, u64) int
fn C.XTestFakeKeyEvent(voidptr, u32, int, u64) int
fn C.XStringToKeysym(&char) u64
fn C.XKeysymToKeycode(voidptr, u64) u8
fn C.XPending(voidptr) int
fn C.XNextEvent(voidptr, &C.XEvent) int
fn C.XSync(voidptr, int) int
fn C.XFree(voidptr) int
fn C.XCloseDisplay(voidptr) int
fn C.open(&char, int, ...) int
fn C.dup2(int, int) int
fn C.reboot(int) int

fn require(ok bool, message string) ! {
	if !ok { return error(message) }
}

fn listed(display voidptr, root u64, window u64) !bool {
	mut kind, mut count, mut after := u64(0), u64(0), u64(0)
	mut format := i32(0)
	mut bytes := &u8(unsafe { nil })
	atom := C.XInternAtom(display, c'_NET_CLIENT_LIST', 0)
	require(C.XGetWindowProperty(display, root, atom, 0, 256, 0, C.XA_WINDOW,
		&kind, &format, &count, &after, &bytes) == 0, 'cannot read KWin client list')!
	defer { if bytes != unsafe { nil } { C.XFree(bytes) } }
	if kind == 0 { return false }
	require(kind == C.XA_WINDOW && format == 32 && count < 256 && after == 0, 'invalid KWin client list')!
	for i in 0 .. int(count) {
		if unsafe { (&u64(bytes))[i] } == window { return true }
	}
	return false
}

fn session() ! {
	require(C.getuid() == 65534, 'window manager fixture must run unprivileged')!
	mut wm := os.new_process('/usr/bin/kwin_x11')
	wm.run()
	defer {
		if wm.is_alive() { wm.signal_term() }
		for _ in 0 .. 30 {
			if !wm.is_alive() { break }
			time.sleep(100 * time.millisecond)
		}
		if wm.is_alive() { wm.signal_kill() }
		wm.wait()
		wm.close()
	}
	display := C.XOpenDisplay(c':72')
	require(display != unsafe { nil }, 'cannot open the native Xorg display')!
	defer { C.XCloseDisplay(display) }
	root := C.XDefaultRootWindow(display)
	selection := C.XInternAtom(display, c'WM_S0', 0)
	mut owner := u64(0)
	for _ in 0 .. 120 {
		require(wm.is_alive(), 'KWin exited before owning the screen')!
		owner = C.XGetSelectionOwner(display, selection)
		if owner != 0 { break }
		time.sleep(500 * time.millisecond)
	}
	require(owner != 0, 'KWin did not own WM_S0 within 60 seconds')!
	println('VINIX KWIN UNPRIVILEGED SCREEN OWNER PASS')
	window := C.XCreateSimpleWindow(display, root, 120, 120, 240, 160, 0, 0, 0x2040f0)
	require(window != 0, 'cannot create the test client')!
	mut destroyed := false
	defer { if !destroyed { C.XDestroyWindow(display, window) } }
	C.XStoreName(display, window, c'Vinix KWin native input fixture')
	C.XSelectInput(display, window, C.KeyPressMask)
	C.XMapWindow(display, window)
	C.XSync(display, 0)
	mut managed := false
	for _ in 0 .. 120 {
		require(wm.is_alive(), 'KWin exited while managing its first client')!
		if listed(display, root, window)! {
			managed = true
			break
		}
		time.sleep(250 * time.millisecond)
	}
	require(managed, 'KWin did not register the mapped client')!
	mut tree_root, mut parent := u64(0), u64(0)
	mut children := &u64(unsafe { nil })
	mut child_count := u32(0)
	require(C.XQueryTree(display, window, &tree_root, &parent, &children, &child_count) != 0,
		'cannot query managed client frame')!
	if children != unsafe { nil } { C.XFree(children) }
	require(parent != root && parent != 0, 'client was not reparented into a KWin frame')!
	println('VINIX KWIN CLIENT REGISTRATION AND FRAME PASS')
	C.XMoveResizeWindow(display, window, 140, 140, 320, 220)
	C.XSync(display, 0)
	mut resized := false
	for _ in 0 .. 40 {
		mut r := u64(0)
		mut x, mut y := i32(0), i32(0)
		mut w, mut h, mut border, mut depth := u32(0), u32(0), u32(0), u32(0)
		if C.XGetGeometry(display, window, &r, &x, &y, &w, &h, &border, &depth) != 0 && w == 320 && h == 220 {
			resized = true
			break
		}
		time.sleep(100 * time.millisecond)
	}
	require(resized, 'KWin did not process the client resize request')!
	image := C.XGetImage(display, window, 20, 20, 1, 1, ~u64(0), C.ZPixmap)
	require(image != unsafe { nil }, 'cannot read the mapped client pixel')!
	color := C.XGetPixel(image, 0, 0) & 0xffffff
	C.XDestroyImage(image)
	require(color == 0x2040f0, 'managed Xorg client did not paint its background')!
	println('VINIX KWIN CONFIGURE AND CLIENT PAINT PASS')
	mut pointer_x, mut pointer_y := i32(0), i32(0)
	mut child := u64(0)
	require(C.XTranslateCoordinates(display, window, root, 20, 20, &pointer_x, &pointer_y, &child) != 0,
		'cannot locate managed client on the screen')!
	require(C.XTestFakeMotionEvent(display, -1, pointer_x, pointer_y, 0) != 0, 'XTest pointer motion failed')!
	require(C.XTestFakeButtonEvent(display, 1, 1, 0) != 0, 'XTest button press failed')!
	require(C.XTestFakeButtonEvent(display, 1, 0, 0) != 0, 'XTest button release failed')!
	C.XSync(display, 0)
	mut focused := false
	for _ in 0 .. 40 {
		mut focus := u64(0)
		mut revert := i32(0)
		C.XGetInputFocus(display, &focus, &revert)
		if focus == window {
			focused = true
			break
		}
		time.sleep(100 * time.millisecond)
	}
	require(focused, 'KWin did not focus the clicked client')!
	key := u32(C.XKeysymToKeycode(display, C.XStringToKeysym(c'a')))
	require(key != 0 && C.XTestFakeKeyEvent(display, key, 1, 0) != 0, 'XTest key press failed')!
	require(C.XTestFakeKeyEvent(display, key, 0, 0) != 0, 'XTest key release failed')!
	C.XSync(display, 0)
	mut received := false
	for _ in 0 .. 40 {
		for C.XPending(display) > 0 {
			mut event := C.XEvent{}
			C.XNextEvent(display, &event)
			if event.@type == C.KeyPress && event.xkey.keycode == key { received = true }
		}
		if received { break }
		time.sleep(100 * time.millisecond)
	}
	require(received, 'focused client did not receive the XTest keyboard event')!
	println('VINIX KWIN FOCUS AND XTEST KEYBOARD PASS')
	C.XDestroyWindow(display, window)
	destroyed = true
	C.XSync(display, 0)
	mut removed := false
	for _ in 0 .. 40 {
		if !listed(display, root, window)! {
			removed = true
			break
		}
		time.sleep(100 * time.millisecond)
	}
	require(removed && wm.is_alive(), 'KWin failed the client removal lifecycle')!
	println('VINIX KWIN CLIENT REMOVAL PASS')
}

fn boot() ! {
	require(C.getuid() == 0 && os.getpid() == 1, 'root mode must be the disposable guest init')!
	os.setenv('PATH', '/usr/bin:/bin:/usr/sbin:/sbin', true)
	for dir in ['/tmp/.X11-unix', '/dev/shm'] {
		os.mkdir_all(dir)!
		os.chmod(dir, 0o1777)!
	}
	for dir in ['/tmp/kwin-home', '/tmp/kwin-runtime'] {
		os.mkdir_all(dir)!
		os.chown(dir, 65534, 65534)!
		os.chmod(dir, 0o700)!
	}
	for key, value in {
		'DISPLAY':                 ':72'
		'HOME':                    '/tmp/kwin-home'
		'XDG_RUNTIME_DIR':         '/tmp/kwin-runtime'
		'QT_QPA_PLATFORM':         'xcb'
		'QT_QUICK_BACKEND':        'software'
		'QT_XCB_GL_INTEGRATION':   'none'
		'KWIN_COMPOSE':            'N'
		'QT_QUICK_CONTROLS_STYLE': 'Basic'
	} {
		os.setenv(key, value, true)
	}
	mut server := os.new_process('/usr/bin/Xorg')
	server.set_args([':72', '-config', '/kwin-xorg.conf', '-logfile', '/tmp/kwin-xorg.log', '-nolisten',
		'tcp', '-noreset', '-dumbSched', '-ac'])
	server.run()
	defer {
		if server.is_alive() { server.signal_kill() }
		server.wait()
		server.close()
	}
	mut ready := false
	for _ in 0 .. 40 {
		require(server.is_alive(), 'native Xorg exited')!
		display := C.XOpenDisplay(c':72')
		if display != unsafe { nil } {
			C.XCloseDisplay(display)
			ready = true
			break
		}
		time.sleep(250 * time.millisecond)
	}
	require(ready, 'native Xorg did not accept a client')!
	// Inherit serial output: a D-Bus-activated service must not keep a captured
	// pipe open after the session checker has exited.
	mut child := os.new_process('/bin/busybox')
	child.set_args(['su', '-m', '-s', '/bin/sh', '-c',
		'exec /usr/bin/dbus-run-session -- /kwin-guest --session', 'nobody'])
	child.run()
	for _ in 0 .. 1200 {
		if !child.is_alive() { break }
		time.sleep(100 * time.millisecond)
	}
	if child.is_alive() { child.signal_kill() }
	child.wait()
	status := child.code
	child.close()
	require(status == 0, 'unprivileged native window management failed')!
	xorg := os.read_file('/tmp/kwin-xorg.log')!
	require(xorg.contains('fbdev_drv.so') && xorg.contains('FBDEV(0)'), 'expected actual Xorg framebuffer driver')!
}

fn main() {
	if os.args[1..] == ['--session'] {
		session() or {
			eprintln('VINIX KWIN SESSION FAIL: ' + err.msg())
			exit(1)
		}
		return
	}
	assert os.uname().sysname == 'Vinix', 'only run inside a disposable Vinix VM'
	assert C.getuid() == 0 && os.getpid() == 1, 'root mode must be the disposable guest init'
	fd := C.open(c'/dev/com1', C.O_WRONLY)
	assert fd >= 0 && C.dup2(fd, 1) >= 0 && C.dup2(fd, 2) >= 0
	if fd > 2 { C.close(fd) }
	boot() or {
		eprintln('VINIX KWIN GUEST FAIL: ' + err.msg())
		eprintln(os.read_file('/tmp/kwin-xorg.log') or { '' })
		C.reboot(C.RB_POWER_OFF)
		exit(1)
	}
	println('VINIX KWIN XORG GUEST PASS')
	C.reboot(C.RB_POWER_OFF)
}
