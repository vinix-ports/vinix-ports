module main

#flag -linput
#include <libinput.h>

struct C.libinput {}

struct C.libinput_event {}

struct C.libinput_interface {
	open_restricted  fn (&char, i32, voidptr) i32
	close_restricted fn (i32, voidptr)
}

fn C.libinput_path_create_context(callbacks &C.libinput_interface, data voidptr) &C.libinput
fn C.libinput_get_user_data(input &C.libinput) voidptr
fn C.libinput_set_user_data(input &C.libinput, data voidptr)
fn C.libinput_get_fd(input &C.libinput) int
fn C.libinput_dispatch(input &C.libinput) int
fn C.libinput_get_event(input &C.libinput) &C.libinput_event
fn C.libinput_suspend(input &C.libinput)
fn C.libinput_resume(input &C.libinput) int
fn C.libinput_ref(input &C.libinput) &C.libinput
fn C.libinput_unref(input &C.libinput) &C.libinput

fn deny_open(_ &char, _ i32, _ voidptr) i32 {
	return -13
}

fn unexpected_close(_ i32, _ voidptr) {
	assert false, 'an empty input context must not open device descriptors'
}

fn main() {
	callbacks := C.libinput_interface{ open_restricted: deny_open, close_restricted: unexpected_close }
	mut first := 123
	mut second := 456
	input := C.libinput_path_create_context(&callbacks, &first)
	assert input != unsafe { nil }
	assert C.libinput_get_user_data(input) == voidptr(&first)
	C.libinput_set_user_data(input, &second)
	assert C.libinput_get_user_data(input) == voidptr(&second)
	assert C.libinput_get_fd(input) >= 0
	assert C.libinput_dispatch(input) == 0
	assert C.libinput_get_event(input) == unsafe { nil }
	C.libinput_suspend(input)
	assert C.libinput_resume(input) == 0
	assert C.libinput_dispatch(input) == 0
	assert C.libinput_get_event(input) == unsafe { nil }
	assert voidptr(C.libinput_ref(input)) == voidptr(input)
	assert voidptr(C.libinput_unref(input)) == voidptr(input)
	assert C.libinput_unref(input) == unsafe { nil }
	println('libinput real context, poll descriptor, dispatch, user data, suspend/resume and reference lifetime passed; physical devices not exercised')
}
