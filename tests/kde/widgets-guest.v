// Run in a disposable Vinix guest with the packaged Qt libraries. The default
// uses the upstream /qt-analogclock. Quick modes load the scene under
// /usr/share/vinix-kde-test and require the packaged DejaVu fonts.
module main

import os
import time

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#include <X11/extensions/XTest.h>
#include <fcntl.h>
#include <linux/fb.h>
#include <sys/ioctl.h>
#include <sys/mman.h>
#include <unistd.h>
#flag -lX11
#flag -lXtst

@[typedef]
struct C.XImage {}

struct C.fb_bitfield {
	offset u32
	length u32
}

struct C.fb_var_screeninfo {
	xres           u32
	yres           u32
	xoffset        u32
	yoffset        u32
	bits_per_pixel u32
	red            C.fb_bitfield
	green          C.fb_bitfield
	blue           C.fb_bitfield
}

struct C.fb_fix_screeninfo {
	line_length u32
}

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
fn C.XTestFakeMotionEvent(voidptr, int, int, int, u64) int
fn C.XTestFakeButtonEvent(voidptr, u32, int, u64) int
fn C.ioctl(int, u64, voidptr) int
fn C.mmap(voidptr, u64, int, int, int, i64) voidptr
fn C.munmap(voidptr, u64) int

enum Demo {
	widgets
	quick_software
	quick_opengl
}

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

fn demo_window(display voidptr, title_fragment string) !u64 {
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
		found := name.to_lower().contains(title_fragment)
		C.XFree(title)
		if found { return window }
	}
	return error('the Qt ${title_fragment} example has not mapped a window')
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
	require(w == width && h == height && depth >= 16,
		'Qt window geometry is ${w}x${h} depth ${depth}; expected ${width}x${height}')!
	image := C.XGetImage(display, window, 0, 0, w, h, ~u64(0), C.ZPixmap)
	require(image != unsafe { nil }, 'XGetImage failed')!
	defer { C.XDestroyImage(image) }
	mut colors := map[u64]bool{}
	for py in 0 .. int(h) {
		for px in 0 .. int(w) {
			colors[C.XGetPixel(image, px, py)] = true
		}
	}
	require(colors.len > 8, 'Qt window has only ${colors.len} colors at ${w}x${h}')!
	println('VINIX QT PAINT ${w}x${h}: ${colors.len} colors')
}

fn pixel(display voidptr, window u64, x int, y int) !u64 {
	image := C.XGetImage(display, window, x, y, 1, 1, ~u64(0), C.ZPixmap)
	require(image != unsafe { nil }, 'cannot read Qt Quick pixel')!
	defer { C.XDestroyImage(image) }
	return C.XGetPixel(image, 0, 0) & 0xffffff
}

fn displayed_pixel(x int, y int) !u32 {
	fd := C.open(c'/dev/fb0', C.O_RDONLY)
	require(fd >= 0, 'cannot open framebuffer for the diagnostic sample')!
	defer { C.close(fd) }
	mut info := C.fb_var_screeninfo{}
	mut fixed := C.fb_fix_screeninfo{}
	require(C.ioctl(fd, C.FBIOGET_VSCREENINFO, &info) == 0
		&& C.ioctl(fd, C.FBIOGET_FSCREENINFO, &fixed) == 0, 'cannot query the framebuffer')!
	require(x >= 0 && y >= 0 && u32(x) < info.xres && u32(y) < info.yres
		&& info.xres <= 16384 && info.yres <= 16384 && info.bits_per_pixel == 32
		&& info.red.length == 8 && info.green.length == 8 && info.blue.length == 8,
		'framebuffer pixel format is outside this diagnostic')!
	pitch := if fixed.line_length == 0 { info.xres * 4 } else { fixed.line_length }
	require(pitch >= info.xres * 4 && pitch <= 65536 && pitch % 4 == 0
		&& info.xoffset == 0 && info.yoffset == 0, 'unsupported framebuffer pitch or offset')!
	length := u64(pitch) * info.yres
	memory := C.mmap(unsafe { nil }, length, C.PROT_READ, C.MAP_SHARED, fd, 0)
	require(memory != unsafe { voidptr(-1) }, 'cannot map the framebuffer read-only')!
	defer { C.munmap(memory, length) }
	value := unsafe { (&u32(memory))[u64(y) * (pitch / 4) + u64(x)] }
	return ((value >> info.red.offset) & 255) << 16 | ((value >> info.green.offset) & 255) << 8 |
		((value >> info.blue.offset) & 255)
}

fn proc_excerpt(path string, limit int) {
	println('VINIX QT TASK READING ${path}')
	fd := C.open(path.str, C.O_RDONLY | C.O_CLOEXEC)
	if fd < 0 {
		eprintln('VINIX QT TASK FILE ${path}: open failed')
		return
	}
	defer { C.close(fd) }
	// A procfs file need not have a seekable size or stable EOF. Issue one
	// bounded read rather than reading a live pseudo-file until EOF.
	mut buffer := []u8{len: limit}
	count := int(C.read(fd, buffer.data, usize(limit)))
	if count < 0 {
		eprintln('VINIX QT TASK FILE ${path}: read failed')
		return
	}
	println('VINIX QT TASK FILE ${path}\n' + buffer[..count].bytestr())
}

fn dump_qt_tasks() {
	processes := os.ls('/proc') or { return }
	for pid in processes {
		if pid == '' || pid.bytes().any(it < `0` || it > `9`) { continue }
		base := '/proc/' + pid
		name := os.read_file(base + '/comm') or { continue }
		if name.trim_space() !in ['qml', 'qml6', 'Xorg'] { continue }
		println('VINIX QT TASK SNAPSHOT BEGIN ${pid} ${name.trim_space()}')
		mut tasks := os.ls(base + '/task') or { []string{} }
		tasks.sort()
		for i, tid in tasks {
			if i >= 64 { break }
			if tid == '' || tid.bytes().any(it < `0` || it > `9`) { continue }
			for entry in ['comm', 'status', 'syscall'] {
				proc_excerpt(base + '/task/' + tid + '/' + entry, 8192)
			}
		}
		// Collect every syscall before requesting remote memory samples.
		for i, tid in tasks {
			if i >= 64 { break }
			if tid == '' || tid.bytes().any(it < `0` || it > `9`) { continue }
			proc_excerpt(base + '/task/' + tid + '/user_stack', 8192)
		}
		if name.trim_space() != 'Xorg' { proc_excerpt(base + '/maps', 131072) }
		println('VINIX QT TASK SNAPSHOT END ${pid}')
	}
}

fn check_quick_input(display voidptr, window u64) ! {
	mut geometry_root := u64(0)
	mut x, mut y := 0, 0
	mut w, mut h, mut border, mut depth := u32(0), u32(0), u32(0), u32(0)
	require(C.XGetGeometry(display, window, &geometry_root, &x, &y, &w, &h, &border, &depth) != 0,
		'cannot query input window geometry')!
	println('VINIX QT INPUT WINDOW ${x},${y} ${w}x${h}')
	// The QML animation changes this square independently of window exposure.
	first := pixel(display, window, 25, 25)!
	require(first in [u64(0x2040f0), 0xf0c020], 'Qt Quick animation square is missing')!
	mut animated := false
	for _ in 0 .. 20 {
		time.sleep(100 * time.millisecond)
		next := pixel(display, window, 25, 25)!
		if next != first && next in [u64(0x2040f0), 0xf0c020] {
			animated = true
			break
		}
	}
	require(animated, 'Qt Quick timer did not animate the scene')!
	require(pixel(display, window, 10, 250)! == 0xc83040, 'Qt Quick initial background is wrong')!
	// XTest exercises Qt's X11 event path; it does not qualify physical input.
	require(C.XTestFakeMotionEvent(display, -1, 220, 270, 0) != 0, 'cannot move XTest pointer')!
	require(C.XTestFakeButtonEvent(display, 1, 1, 0) != 0, 'cannot press XTest button')!
	require(C.XTestFakeButtonEvent(display, 1, 0, 0) != 0, 'cannot release XTest button')!
	C.XSync(display, 0)
	mut clicked := false
	mut observed := u64(0)
	mut square := u64(0)
	for _ in 0 .. 20 {
		time.sleep(100 * time.millisecond)
		observed = pixel(display, window, 10, 250)!
		square = pixel(display, window, 25, 25)!
		if observed == 0x20b050 {
			clicked = true
			break
		}
	}
	if !clicked && os.uname().sysname == 'Vinix' {
		if color := displayed_pixel(x + 10, y + 250) {
			println('VINIX QT DISPLAYED FRAMEBUFFER AFTER CLICK ${color:06x}; XGetImage ${observed:06x}')
		} else {
			eprintln('VINIX QT FRAMEBUFFER DIAGNOSTIC: ${err}')
		}
		// Sample only after the original repaint deadline has failed. These
		// diagnostics cannot turn a late frame into a passing assertion.
		dump_qt_tasks()
	}
	require(clicked, 'Qt Quick did not react to an X11 click; last background ${observed:x}, animation ${square:x}')!
	println('VINIX QT QUICK ANIMATION AND XTEST CLICK PASS')
}

fn probe_input(display_name string, title string) ! {
	C.XSetErrorHandler(x_error)
	display := C.XOpenDisplay(display_name.str)
	require(display != unsafe { nil }, 'cannot open input probe display')!
	defer { C.XCloseDisplay(display) }
	window := demo_window(display, title)!
	require(window != 0, 'input probe window is missing')!
	C.XMoveResizeWindow(display, window, 20, 20, 400, 300)
	C.XSync(display, 0)
	mut ready := false
	for _ in 0 .. 20 {
		time.sleep(250 * time.millisecond)
		painted(display, window, 400, 300) or { continue }
		ready = true
		break
	}
	require(ready, 'input probe did not get a painted window')!
	check_quick_input(display, window)!
}

fn check_demo(demo Demo) ! {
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
	os.setenv('XDG_CACHE_HOME', '/tmp/qt-home/.cache', true)
	os.setenv('XDG_RUNTIME_DIR', '/tmp/qt-runtime', true)
	os.setenv('QT_QPA_PLATFORM', 'xcb', true)
	os.setenv('VINIX_FORCE_SOFTWARE_GL', '1', true)
	if demo == .quick_opengl {
		os.unsetenv('QT_XCB_GL_INTEGRATION')
		os.unsetenv('QT_QUICK_BACKEND')
		os.setenv('QSG_RHI_BACKEND', 'opengl', true)
		os.setenv('QT_DEBUG_PLUGINS', '1', true)
		os.setenv('LIBGL_DEBUG', 'verbose', true)
		os.setenv('QT_LOGGING_RULES', 'qt.qpa.gl=true;qt.rhi.general=true;qt.scenegraph.general=true', true)
	} else {
		os.setenv('QT_XCB_GL_INTEGRATION', 'none', true)
		if demo == .quick_software { os.setenv('QT_QUICK_BACKEND', 'software', true) }
	}
	os.setenv('QSG_INFO', '1', true)
	os.setenv('QT_QUICK_CONTROLS_STYLE', 'Basic', true)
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
	mut command := if demo == .widgets {
		'exec /usr/bin/dbus-run-session -- /qt-analogclock -platform xcb'
	} else {
		'exec /usr/bin/dbus-run-session -- /usr/lib/qt6/bin/qml -platform xcb /usr/share/vinix-kde-test/Quick.qml'
	}
	if demo == .quick_opengl && os.is_file('/usr/lib/vinix-qt-glx-probe/libGL.so.1') {
		command = 'exec /bin/busybox env LD_LIBRARY_PATH=/usr/lib/vinix-qt-glx-probe LIBGL_DRIVERS_PATH=/usr/lib/mesa24/dri LIBGL_ALWAYS_SOFTWARE=true /usr/bin/dbus-run-session -- /usr/lib/qt6/bin/qml -platform xcb /usr/share/vinix-kde-test/Quick.qml'
		println('VINIX QT USING MATCHED MESA 24.2.8 GLX CLIENT AND DRI DRIVER')
		if os.is_file('/usr/lib/vinix-qt-glx-probe/libglx-trace.so') {
			command = command.replace('env LD_LIBRARY_PATH=',
				'env LD_PRELOAD=/usr/lib/vinix-qt-glx-probe/libglx-trace.so LD_LIBRARY_PATH=')
			println('VINIX QT USING BOUNDED GLX SWAP TRACE')
		}
	}
	app.set_args(['su', '-m', '-s', '/bin/sh', '-c', command, 'nobody'])
	println('VINIX QT STARTING ${demo} AS NOBODY')
	if demo == .quick_opengl {
		if memory := os.read_file('/proc/meminfo') {
			println('VINIX QT MEMORY BEFORE APP\n' + memory)
		}
	}
	app.run()
	println('VINIX QT PROCESS ${app.pid}')
	defer {
		if app.is_alive() { app.signal_kill() }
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
		if !app.is_alive() {
			app.wait()
			return error('the Qt application exited ${app.code} before mapping a window')
		}
		window = demo_window(display, if demo == .widgets { 'analog' } else { 'vinix quick' }) or { 0 }
		if window != 0 { break }
		time.sleep(500 * time.millisecond)
	}
	require(window != 0, 'Qt did not map an Xorg window within 60 seconds')!
	println('VINIX QT MAPPED WINDOW ${window}')
	// Mapping can precede the first scene-graph frame. Qualify that frame
	// before requesting an expose, so initialization cannot race the check.
	mut paint_error := ''
	if demo != .widgets {
		mut first_frame := false
		for _ in 0 .. 120 {
			require(app.is_alive(), 'Qt exited before its first painted frame')!
			painted(display, window, 320, 260) or {
				paint_error = err.msg()
				time.sleep(500 * time.millisecond)
				continue
			}
			first_frame = true
			break
		}
		require(first_frame, 'Qt did not paint its first frame: ${paint_error}')!
	}
	for dimensions in [[320, 260]!, [400, 300]!] {
		C.XMoveResizeWindow(display, window, 20, 20, u32(dimensions[0]), u32(dimensions[1]))
		// Clear the old contents and request Expose so a stale image cannot pass.
		C.XClearArea(display, window, 0, 0, u32(dimensions[0]), u32(dimensions[1]), 1)
		C.XSync(display, 0)
		mut success := false
		for _ in 0 .. 20 {
			time.sleep(250 * time.millisecond)
			painted(display, window, u32(dimensions[0]), u32(dimensions[1])) or {
				paint_error = err.msg()
				continue
			}
			success = true
			break
		}
		require(success && app.is_alive(), 'Qt did not repaint after resizing: ${paint_error}')!
	}
	if demo != .widgets { check_quick_input(display, window)! }
	xorg_log := os.read_file('/tmp/qt-xorg.log')!
	require(xorg_log.contains('fbdev_drv.so') && xorg_log.contains('FBDEV(0)'),
		'Xorg did not use the packaged framebuffer driver')!
	label := if demo == .widgets { 'WIDGETS' } else { 'QUICK ${demo}' }
	println('VINIX QT ${label} XORG FRAMEBUFFER PASS')
}

fn main() {
	// This mode only probes an existing test window; it never boots or powers off.
	if os.args.len == 4 && os.args[1] == '--probe-quick-input' {
		probe_input(os.args[2], os.args[3]) or {
			eprintln(err)
			exit(1)
		}
		println('QT QUICK INPUT PROBE PASS')
		return
	}
	if os.user_os() != 'linux' || os.uname().sysname != 'Vinix' || C.getuid() != 0 {
		eprintln('run this fixture as root inside a disposable Vinix guest')
		exit(2)
	}
	if os.args.len > 2 {
		eprintln('usage: qt-widgets-guest [--quick-software|--quick-opengl|--quick-opengl-basic|--quick-opengl-no-vsync|--quick-opengl-single-worker]')
		exit(2)
	}
	mode := if os.args.len == 1 { '' } else { os.args[1] }
	if mode == '--quick-opengl-basic' {
		os.setenv('QSG_RENDER_LOOP', 'basic', true)
		println('VINIX QT REQUESTED BASIC RENDER LOOP')
	}
	if mode == '--quick-opengl-no-vsync' {
		os.setenv('QSG_NO_VSYNC', '1', true)
		os.setenv('vblank_mode', '0', true)
		println('VINIX QT REQUESTED OPENGL WITHOUT VBLANK WAITING')
	}
	if mode == '--quick-opengl-single-worker' {
		os.setenv('LP_NUM_THREADS', '1', true)
		println('VINIX QT REQUESTED ONE LLVMPIPE WORKER')
	}
	demo := match mode {
		'' { Demo.widgets }
		'--quick-software' { Demo.quick_software }
		'--quick-opengl' { Demo.quick_opengl }
		'--quick-opengl-basic' { Demo.quick_opengl }
		'--quick-opengl-no-vsync' { Demo.quick_opengl }
		'--quick-opengl-single-worker' { Demo.quick_opengl }
		else {
			eprintln('usage: qt-widgets-guest [--quick-software|--quick-opengl|--quick-opengl-basic|--quick-opengl-no-vsync|--quick-opengl-single-worker]')
			exit(2)
		}
	}
	defer { os.exec(['/bin/busybox', 'poweroff', '-f']) }
	check_demo(demo) or {
		eprintln(err)
		if log := os.read_file('/tmp/qt-xorg.log') { eprintln(log) }
		return
	}
	println('VPAC FIXTURE GUEST PASS')
}
