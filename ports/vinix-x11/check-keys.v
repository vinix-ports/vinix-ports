// Observe real XTest events produced by the actual bridge object.
module main

#include <X11/Xlib.h>
#include <X11/keysym.h>
#include <X11/extensions/XTest.h>

@[typedef]
struct C.XKeyEvent {
	state   u32
	keycode u32
}

@[typedef]
struct C.XEvent {
	@type i32
	xkey  C.XKeyEvent
}

fn C.XOpenDisplay(&char) voidptr
fn C.XCloseDisplay(voidptr) i32
fn C.XDefaultRootWindow(voidptr) u64
fn C.XCreateSimpleWindow(voidptr, u64, i32, i32, u32, u32, u32, u64, u64) u64
fn C.XDestroyWindow(voidptr, u64) i32
fn C.XSelectInput(voidptr, u64, i64) i32
fn C.XMapWindow(voidptr, u64) i32
fn C.XSetInputFocus(voidptr, u64, i32, u64) i32
fn C.XSync(voidptr, i32) i32
fn C.XPending(voidptr) i32
fn C.XNextEvent(voidptr, &C.XEvent) i32
fn C.XLookupKeysym(&C.XKeyEvent, i32) u64
fn C.XTestQueryExtension(voidptr, &i32, &i32, &i32, &i32) i32
fn C.xinputcore__type_ascii(voidptr, u8)

struct Case {
	label     string
	byte      u8
	symbol    u64
	modifiers u32
}

fn main() {
	display := C.XOpenDisplay(unsafe { nil })
	assert display != unsafe { nil }, 'real hosted X server is required'
	defer { C.XCloseDisplay(display) }
	mut event_base, error_base, major, minor := i32(0), i32(0), i32(0), i32(0)
	assert C.XTestQueryExtension(display, &event_base, &error_base, &major, &minor) != 0
	window := C.XCreateSimpleWindow(display, C.XDefaultRootWindow(display), 0, 0, 64, 64, 0, 0, 0)
	assert window != 0
	defer { C.XDestroyWindow(display, window) }
	C.XSelectInput(display, window, i64(C.KeyPressMask | C.KeyReleaseMask))
	C.XMapWindow(display, window)
	C.XSync(display, 0)
	C.XSetInputFocus(display, window, C.RevertToParent, C.CurrentTime)
	C.XSync(display, 0)
	cases := [
		Case{'Enter CR', 13, u64(C.XK_Return), 0},
		Case{'Enter LF', 10, u64(C.XK_Return), 0},
		Case{'Tab', 9, u64(C.XK_Tab), 0},
		Case{'Backspace BS', 8, u64(C.XK_BackSpace), 0},
		Case{'Backspace DEL', 127, u64(C.XK_BackSpace), 0},
		Case{'Ctrl A', 1, u64(C.XK_a), u32(C.ControlMask)},
		Case{'Ctrl C', 3, u64(C.XK_c), u32(C.ControlMask)},
		Case{'Ctrl Z', 26, u64(C.XK_z), u32(C.ControlMask)},
		Case{'letter a', `a`, u64(C.XK_a), 0},
		Case{'letter A', `A`, u64(C.XK_a), u32(C.ShiftMask)},
		Case{'exclamation', `!`, u64(C.XK_1), u32(C.ShiftMask)},
	]
	for test in cases {
		C.xinputcore__type_ascii(display, test.byte)
		C.XSync(display, 0)
		mut presses, releases := 0, 0
		mut event := C.XEvent{}
		for C.XPending(display) > 0 {
			C.XNextEvent(display, &event)
			if event.@type !in [C.KeyPress, C.KeyRelease] { continue }
			symbol := C.XLookupKeysym(&event.xkey, 0)
			if symbol in [u64(C.XK_Control_L), u64(C.XK_Shift_L)] { continue }
			assert symbol == test.symbol, '${test.label}: wrong X11 keysym ${symbol}'
			assert event.xkey.state & u32(C.ControlMask | C.ShiftMask) == test.modifiers, '${test.label}: wrong X11 modifiers ${event.xkey.state}'
			if event.@type == C.KeyPress { presses++ } else { releases++ }
		}
		assert presses == 1 && releases == 1, '${test.label}: expected exactly one key press and release'
		println('PASS production bridge real XTest events: ' + test.label)
	}
}
