// Run in a disposable Vinix guest with the packaged Qt libraries and the
// unmodified Qt analogclock example at /qt-analogclock.
module main

import os
import time

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#flag -lX11

@[typedef]
struct C.XImage {}

@[typedef]
struct C.Display {}

@[typedef]
struct C.XWindowAttributes {
	map_state int
}

@[typedef]
struct C.XErrorEvent {
	error_code   u8
	request_code u8
}

fn C.XOpenDisplay(&char) voidptr
fn C.XDefaultRootWindow(voidptr) u64
fn C.XQueryTree(voidptr, u64, &u64, &u64, &&u64, &u32) int
fn C.XFetchName(voidptr, u64, &&char) int
fn C.XGetGeometry(voidptr, u64, &u64, &int, &int, &u32, &u32, &u32, &u32) int
fn C.XGetWindowAttributes(voidptr, u64, &C.XWindowAttributes) int
fn C.XSetErrorHandler(fn (&C.Display, &C.XErrorEvent) int) voidptr
fn C.XMoveResizeWindow(voidptr, u64, int, int, u32, u32) int
fn C.XClearArea(voidptr, u64, int, int, u32, u32, int) int
fn C.XSync(voidptr, int) int
fn C.XGetImage(voidptr, u64, int, int, u32, u32, u64, int) &C.XImage
fn C.XGetPixel(&C.XImage, int, int) u64
fn C.XDestroyImage(&C.XImage) int
fn C.XFree(voidptr) int
fn C.XCloseDisplay(voidptr) int

fn require(ok bool, message string) ! {
	if !ok { return error(message) }
}

fn x_error(_ &C.Display, event &C.XErrorEvent) int {
	eprintln('Xorg request ${event.request_code} returned error ${event.error_code}')
	return 0
}

fn server_ready() bool {
	mut probe := os.new_process('/usr/bin/xset')
	probe.set_args(['q'])
	probe.set_redirect_stdio()
	probe.run()
	for _ in 0 .. 20 {
		if !probe.is_alive() { break }
		time.sleep(100 * time.millisecond)
	}
	if probe.is_alive() { probe.signal_kill() }
	probe.wait()
	ok := probe.code == 0
	probe.close()
	return ok
}

fn clock_window(display voidptr) !u64 {
	mut root, mut parent := u64(0), u64(0)
	mut children := &u64(unsafe { nil })
	mut count := u32(0)
	require(C.XQueryTree(display, C.XDefaultRootWindow(display), &root, &parent,
		&children, &count) != 0, 'XQueryTree failed')!
	defer { C.XFree(children) }
	for i in 0 .. int(count) {
		window := unsafe { children[i] }
		// Qt sets the title before mapping. XGetImage rejects unmapped windows.
		mut attributes := C.XWindowAttributes{}
		if C.XGetWindowAttributes(display, window, &attributes) == 0
			|| attributes.map_state != C.IsViewable {
			continue
		}
		mut title := &char(unsafe { nil })
		if C.XFetchName(display, window, &title) == 0 || title == unsafe { nil } {
			continue
		}
		name := unsafe { cstring_to_vstring(title) }
		found := name.to_lower().contains('analog')
		C.XFree(title)
		if found { return window }
	}
	return error('the Qt analog clock has not mapped a window')
}

fn painted(display voidptr, window u64, width u32, height u32) ! {
	mut attributes := C.XWindowAttributes{}
	require(C.XGetWindowAttributes(display, window, &attributes) != 0
		&& attributes.map_state == C.IsViewable, 'Qt window is not viewable')!
	mut root := u64(0)
	mut x, mut y := 0, 0
	mut w, mut h, mut border, mut depth := u32(0), u32(0), u32(0), u32(0)
	require(C.XGetGeometry(display, window, &root, &x, &y, &w, &h, &border, &depth) != 0,
		'XGetGeometry failed')!
	require(w == width && h == height && depth >= 16, 'unexpected Qt window geometry')!
	image := C.XGetImage(display, window, 0, 0, w, h, ~u64(0), C.ZPixmap)
	require(image != unsafe { nil }, 'XGetImage failed')!
	defer { C.XDestroyImage(image) }
	mut colors := map[u64]bool{}
	for py in 0 .. int(h) {
		for px in 0 .. int(w) {
			colors[C.XGetPixel(image, px, py)] = true
		}
	}
	require(colors.len > 8, 'Qt window is blank or has not painted the clock')!
	println('VINIX QT WIDGETS PAINT ${w}x${h}: ${colors.len} colors')
}

fn check_widgets() ! {
	C.XSetErrorHandler(x_error)
	os.mkdir_all('/tmp/.X11-unix')!
	os.chmod('/tmp/.X11-unix', 0o1777)!
	os.mkdir_all('/dev/shm')!
	os.chmod('/dev/shm', 0o1777)!
	for directory in ['/tmp/qt-home', '/tmp/qt-runtime'] {
		os.mkdir(directory)!
		os.chown(directory, 65534, 65534)!
		os.chmod(directory, 0o700)!
	}
	os.setenv('DISPLAY', ':72', true)
	os.setenv('HOME', '/tmp/qt-home', true)
	os.setenv('XDG_RUNTIME_DIR', '/tmp/qt-runtime', true)
	os.setenv('QT_QPA_PLATFORM', 'xcb', true)
	os.setenv('QT_XCB_GL_INTEGRATION', 'none', true)
	os.setenv('VINIX_FORCE_SOFTWARE_GL', '1', true)
	os.setenv('QT_DEBUG_PLUGINS', '1', true)
	mut server := os.new_process('/usr/bin/Xorg')
	server.set_args([':72', '-config', '/qt-xorg.conf', '-logfile', '/tmp/qt-xorg.log', '-nolisten',
		'tcp', '-noreset', '-dumbSched', '-ac'])
	server.run()
	println('VINIX QT STARTED XORG')
	defer {
		server.signal_kill()
		server.wait()
		server.close()
	}
	mut ready := false
	for _ in 0 .. 20 {
		require(server.is_alive(), 'Xorg exited before accepting a client')!
		if server_ready() {
			ready = true
			break
		}
		time.sleep(500 * time.millisecond)
	}
	require(ready, 'Xorg did not answer a bounded xset probe')!
	mut app := os.new_process('/bin/busybox')
	app.set_args(['su', '-s', '/bin/sh', '-c',
		'exec /usr/bin/dbus-run-session -- /qt-analogclock -platform xcb', 'nobody'])
	println('VINIX QT STARTING WIDGETS AS NOBODY')
	app.run()
	println('VINIX QT WIDGETS PROCESS ${app.pid}')
	defer {
		app.signal_kill()
		app.wait()
		app.close()
	}
	// Start all children before opening the checker's X connection.
	display := C.XOpenDisplay(c':72')
	require(display != unsafe { nil }, 'Xorg refused the window checker connection')!
	defer { C.XCloseDisplay(display) }
	println('VINIX QT CONNECTED TO XORG')
	println('VINIX QT CHECKING WINDOW TREE')
	mut window := u64(0)
	for _ in 0 .. 120 {
		require(app.is_alive(), 'the Qt Widgets application exited before mapping a window')!
		window = clock_window(display) or { 0 }
		if window != 0 { break }
		time.sleep(500 * time.millisecond)
	}
	require(window != 0, 'Qt did not map an Xorg window within 60 seconds')!
	println('VINIX QT MAPPED WIDGET WINDOW ${window}')
	for dimensions in [[320, 260]!, [400, 300]!] {
		C.XMoveResizeWindow(display, window, 20, 20, u32(dimensions[0]), u32(dimensions[1]))
		// Clear the old contents and request Expose so a stale image cannot pass.
		C.XClearArea(display, window, 0, 0, u32(dimensions[0]), u32(dimensions[1]), 1)
		C.XSync(display, 0)
		mut success := false
		for _ in 0 .. 20 {
			time.sleep(250 * time.millisecond)
			painted(display, window, u32(dimensions[0]), u32(dimensions[1])) or { continue }
			success = true
			break
		}
		require(success && app.is_alive(), 'Qt did not repaint after resizing')!
	}
	xorg_log := os.read_file('/tmp/qt-xorg.log')!
	require(xorg_log.contains('fbdev_drv.so') && xorg_log.contains('FBDEV(0)'),
		'Xorg did not use the packaged framebuffer driver')!
	println('VINIX QT WIDGETS XORG FRAMEBUFFER PASS')
}

fn main() {
	if os.user_os() != 'linux' || os.uname().sysname != 'Vinix' || C.getuid() != 0 {
		eprintln('run this fixture as root inside a disposable Vinix guest')
		exit(2)
	}
	defer { os.exec(['/bin/busybox', 'poweroff', '-f']) }
	check_widgets() or {
		eprintln(err)
		if log := os.read_file('/tmp/qt-xorg.log') { eprintln(log) }
		return
	}
	println('VPAC FIXTURE GUEST PASS')
}
