module main

#flag -lmtdev
#include <mtdev-plumbing.h>

struct C.mtdev {}

struct C.input_event {
mut:
	type  u16
	code  u16
	value int
}

fn C.mtdev_new() &C.mtdev
fn C.mtdev_init(dev &C.mtdev) int
fn C.mtdev_close_delete(dev &C.mtdev)
fn C.mtdev_set_mt_event(dev &C.mtdev, code int, value int)
fn C.mtdev_set_abs_minimum(dev &C.mtdev, code int, value int)
fn C.mtdev_set_abs_maximum(dev &C.mtdev, code int, value int)
fn C.mtdev_get_abs_minimum(dev &C.mtdev, code int) int
fn C.mtdev_get_abs_maximum(dev &C.mtdev, code int) int
fn C.mtdev_has_mt_event(dev &C.mtdev, code int) int
fn C.mtdev_put_event(dev &C.mtdev, event &C.input_event)
fn C.mtdev_get_event(dev &C.mtdev, event &C.input_event)
fn C.mtdev_empty(dev &C.mtdev) int

fn put(dev &C.mtdev, typ int, code int, value int) {
	event := C.input_event{ type: u16(typ), code: u16(code), value: value }
	C.mtdev_put_event(dev, &event)
}

fn main() {
	dev := C.mtdev_new()
	assert dev != unsafe { nil }
	assert C.mtdev_init(dev) == 0
	defer { C.mtdev_close_delete(dev) }
	for code in [C.ABS_MT_POSITION_X, C.ABS_MT_POSITION_Y] {
		C.mtdev_set_mt_event(dev, code, 1)
		C.mtdev_set_abs_minimum(dev, code, 0)
		C.mtdev_set_abs_maximum(dev, code, 1000)
		assert C.mtdev_has_mt_event(dev, code) == 1
		assert C.mtdev_get_abs_minimum(dev, code) == 0
		assert C.mtdev_get_abs_maximum(dev, code) == 1000
	}
	assert C.mtdev_empty(dev) == 1
	// A type-A frame with two contacts must produce slot/tracking events.
	for x in [100, 700] {
		put(dev, C.EV_ABS, C.ABS_MT_POSITION_X, x)
		put(dev, C.EV_ABS, C.ABS_MT_POSITION_Y, x + 20)
		put(dev, C.EV_SYN, C.SYN_MT_REPORT, 0)
	}
	put(dev, C.EV_SYN, C.SYN_REPORT, 0)
	mut xs := []int{}
	mut ys := []int{}
	mut tracking := []int{}
	mut reports := 0
	mut count := 0
	for C.mtdev_empty(dev) == 0 {
		assert count < 64
		count++
		mut event := C.input_event{}
		C.mtdev_get_event(dev, &event)
		if event.@type == C.EV_ABS {
			match int(event.code) {
				C.ABS_MT_POSITION_X { xs << event.value }
				C.ABS_MT_POSITION_Y { ys << event.value }
				C.ABS_MT_TRACKING_ID { tracking << event.value }
				else {}
			}
		}
		if event.@type == C.EV_SYN && event.code == C.SYN_REPORT { reports++ }
	}
	xs.sort()
	ys.sort()
	assert xs == [100, 700] && ys == [120, 720]
	assert tracking.len == 2 && tracking[0] >= 0 && tracking[1] >= 0 && tracking[0] != tracking[1]
	assert reports == 1 && C.mtdev_empty(dev) == 1
	println('mtdev synthetic type-A multitouch conversion, coordinates, unique tracking IDs and frame boundary passed; hardware access not exercised')
}
