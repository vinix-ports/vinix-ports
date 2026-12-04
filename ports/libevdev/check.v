module main

#flag -levdev
#include <libevdev/libevdev.h>

struct C.libevdev {}

struct C.input_absinfo {
mut:
	value      int
	minimum    int
	maximum    int
	fuzz       int
	flat       int
	resolution int
}

fn C.libevdev_new() &C.libevdev
fn C.libevdev_free(dev &C.libevdev)
fn C.libevdev_set_name(dev &C.libevdev, name &char)
fn C.libevdev_get_name(dev &C.libevdev) &char
fn C.libevdev_enable_event_code(dev &C.libevdev, typ u32, code u32, data voidptr) int
fn C.libevdev_disable_event_code(dev &C.libevdev, typ u32, code u32) int
fn C.libevdev_has_event_code(dev &C.libevdev, typ u32, code u32) int
fn C.libevdev_set_event_value(dev &C.libevdev, typ u32, code u32, value int) int
fn C.libevdev_get_event_value(dev &C.libevdev, typ u32, code u32) int
fn C.libevdev_get_abs_minimum(dev &C.libevdev, code u32) int
fn C.libevdev_get_abs_maximum(dev &C.libevdev, code u32) int
fn C.libevdev_event_code_from_name(typ u32, name &char) int
fn C.libevdev_event_code_get_name(typ u32, code u32) &char

fn main() {
	dev := C.libevdev_new()
	assert dev != unsafe { nil }
	defer { C.libevdev_free(dev) }
	C.libevdev_set_name(dev, c'Vinix synthetic input API check')
	assert unsafe { C.libevdev_get_name(dev).vstring() } == 'Vinix synthetic input API check'
	assert C.libevdev_enable_event_code(dev, C.EV_KEY, C.KEY_A, unsafe { nil }) == 0
	assert C.libevdev_has_event_code(dev, C.EV_KEY, C.KEY_A) == 1
	assert C.libevdev_set_event_value(dev, C.EV_KEY, C.KEY_A, 1) == 0
	assert C.libevdev_get_event_value(dev, C.EV_KEY, C.KEY_A) == 1
	mut info := C.input_absinfo{ minimum: -100, maximum: 1000, value: 123, resolution: 10 }
	assert C.libevdev_enable_event_code(dev, C.EV_ABS, C.ABS_X, &info) == 0
	assert C.libevdev_get_abs_minimum(dev, C.ABS_X) == -100
	assert C.libevdev_get_abs_maximum(dev, C.ABS_X) == 1000
	assert C.libevdev_get_event_value(dev, C.EV_ABS, C.ABS_X) == 123
	assert C.libevdev_event_code_from_name(C.EV_KEY, c'KEY_A') == C.KEY_A
	assert unsafe { C.libevdev_event_code_get_name(C.EV_KEY, C.KEY_A).vstring() } == 'KEY_A'
	assert C.libevdev_event_code_from_name(C.EV_KEY, c'VINIX_INVALID_KEY') == -1
	assert C.libevdev_disable_event_code(dev, C.EV_KEY, C.KEY_A) == 0
	assert C.libevdev_has_event_code(dev, C.EV_KEY, C.KEY_A) == 0
	println('libevdev synthetic key/axis state, capabilities and generated event-name mappings passed; hardware access not exercised')
}
