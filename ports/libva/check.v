module main

#include <va/va.h>
#include <va/va_drm.h>
#flag -lva-drm -lva

fn C.vaDisplayIsValid(voidptr) i32
fn C.vaInitialize(voidptr, &i32, &i32) i32
fn C.vaTerminate(voidptr) i32
fn C.vaErrorStr(i32) &char
fn C.vaGetDisplayDRM(i32) voidptr

fn main() {
	mut major := i32(-1)
	mut minor := i32(-1)
	assert C.vaDisplayIsValid(unsafe { nil }) == 0
	assert C.vaInitialize(unsafe { nil }, &major, &minor) == C.VA_STATUS_ERROR_INVALID_DISPLAY
	assert C.vaTerminate(unsafe { nil }) == C.VA_STATUS_ERROR_INVALID_DISPLAY
	assert C.vaGetDisplayDRM(-1) == unsafe { nil }
	message := C.vaErrorStr(C.VA_STATUS_ERROR_INVALID_DISPLAY)
	assert message != unsafe { nil }
	assert unsafe { cstring_to_vstring(message) }.len > 0
	println('PASS target libva core and DRM shared APIs reject invalid displays and file descriptors; actual GPU acceleration remains unqualified')
}
