// Read a titled X11 window for comparisons with the same Qt package on Linux.
module main

import os
import time

#include <X11/Xlib.h>
#include <X11/Xutil.h>
#flag -lX11

@[typedef]
struct C.XImage {}

fn C.XOpenDisplay(&char) voidptr
fn C.XDefaultRootWindow(voidptr) u64
fn C.XQueryTree(voidptr, u64, &u64, &u64, &&u64, &u32) int
fn C.XFetchName(voidptr, u64, &&char) int
fn C.XGetGeometry(voidptr, u64, &u64, &int, &int, &u32, &u32, &u32, &u32) int
fn C.XGetImage(voidptr, u64, int, int, u32, u32, u64, int) &C.XImage
fn C.XGetPixel(&C.XImage, int, int) u64
fn C.XDestroyImage(&C.XImage) int
fn C.XFree(voidptr) int
fn C.XCloseDisplay(voidptr) int

fn probe(display_name string, title_fragment string, output string) ! {
	if os.exists(output) { return error('output already exists: ' + output) }
	display := C.XOpenDisplay(display_name.str)
	if display == unsafe { nil } { return error('cannot open ' + display_name) }
	defer { C.XCloseDisplay(display) }
	mut window := u64(0)
	for _ in 0 .. 100 {
		mut root, mut parent := u64(0), u64(0)
		mut children := &u64(unsafe { nil })
		mut count := u32(0)
		if C.XQueryTree(display, C.XDefaultRootWindow(display), &root, &parent,
			&children, &count) == 0 {
			return error('cannot query windows')
		}
		for i in 0 .. int(count) {
			candidate := unsafe { children[i] }
			mut title := &char(unsafe { nil })
			if C.XFetchName(display, candidate, &title) == 0 || title == unsafe { nil } { continue }
			name := unsafe { cstring_to_vstring(title) }
			found := name.contains(title_fragment)
			C.XFree(title)
			if found {
				window = candidate
				break
			}
		}
		C.XFree(children)
		if window != 0 { break }
		time.sleep(100 * time.millisecond)
	}
	if window == 0 { return error('no matching window') }
	time.sleep(time.second)
	mut root := u64(0)
	mut x, mut y := 0, 0
	mut w, mut h, mut border, mut depth := u32(0), u32(0), u32(0), u32(0)
	if C.XGetGeometry(display, window, &root, &x, &y, &w, &h, &border, &depth) == 0 {
		return error('cannot read geometry')
	}
	image := C.XGetImage(display, window, 0, 0, w, h, ~u64(0), C.ZPixmap)
	if image == unsafe { nil } { return error('cannot read pixels') }
	defer { C.XDestroyImage(image) }
	mut colors := map[u64]int{}
	for py in 0 .. int(h) {
		for px in 0 .. int(w) { colors[C.XGetPixel(image, px, py) & 0xffffff]++ }
	}
	mut report := ['width\theight\tdepth\tcolors', '${w}\t${h}\t${depth}\t${colors.len}',
		'pixel_rgb\tcount']
	mut palette := colors.keys()
	palette.sort()
	for color in palette { report << '${color}\t${colors[color]}' }
	os.write_file(output, report.join('\n') + '\n')!
	println('${w}x${h} depth ${depth}: ${colors.len} colors; see ${output}')
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: paint-probe DISPLAY TITLE NEW_OUTPUT')
		exit(2)
	}
	probe(os.args[1], os.args[2], os.args[3]) or {
		eprintln(err)
		exit(1)
	}
}
