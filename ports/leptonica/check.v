module main

#flag -lleptonica
#include <allheaders.h>
#include <stdlib.h>

@[typedef]
struct C.PIX {}

fn C.pixCreate(i32, i32, i32) &C.PIX
fn C.pixDestroy(&&C.PIX)
fn C.pixSetPixel(&C.PIX, i32, i32, u32) i32
fn C.pixGetPixel(&C.PIX, i32, i32, &u32) i32
fn C.pixGetWidth(&C.PIX) i32
fn C.pixGetHeight(&C.PIX) i32
fn C.pixRotate90(&C.PIX, i32) &C.PIX
fn C.pixWriteMemPng(&&u8, &uint, &C.PIX, f32) i32
fn C.pixReadMemPng(&u8, uint) &C.PIX
fn C.getImagelibVersions() &char

fn pixel(x i32, y i32) u32 {
	return u32((x * 7 + y * 13) & 255)
}

fn main() {
	mut image := C.pixCreate(64, 32, 8)
	assert image != unsafe { nil }
	defer { C.pixDestroy(&image) }
	for y in i32(0) .. 32 {
		for x in i32(0) .. 64 {
			assert C.pixSetPixel(image, x, y, pixel(x, y)) == 0
		}
	}
	mut rotated := C.pixRotate90(image, 1)
	assert rotated != unsafe { nil }
	defer { C.pixDestroy(&rotated) }
	assert C.pixGetWidth(rotated) == 32 && C.pixGetHeight(rotated) == 64
	mut encoded := unsafe { &u8(nil) }
	mut size := uint(0)
	assert C.pixWriteMemPng(&encoded, &size, image, 0) == 0 && size > 0
	defer { unsafe { C.free(encoded) } }
	mut decoded := C.pixReadMemPng(encoded, size)
	assert decoded != unsafe { nil }
	defer { C.pixDestroy(&decoded) }
	assert C.pixGetWidth(decoded) == 64 && C.pixGetHeight(decoded) == 32
	for y in i32(0) .. 32 {
		for x in i32(0) .. 64 {
			mut value := u32(0)
			assert C.pixGetPixel(rotated, 31 - y, x, &value) == 0 && value == pixel(x, y)
			assert C.pixGetPixel(decoded, x, y, &value) == 0 && value == pixel(x, y)
		}
	}
	versions := C.getImagelibVersions()
	assert versions != unsafe { nil }
	defer { unsafe { C.free(versions) } }
	println(unsafe { versions.vstring() })
	println('PASS target Leptonica: all 2048 pixels survive PNG encode/decode and rotate to their expected coordinates; native Vinix execution and other codecs remain to be qualified')
}
