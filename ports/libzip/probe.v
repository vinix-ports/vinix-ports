module main

import os

#flag -lzip
#include <zip.h>

fn C.zip_open(path &char, flags int, result &i32) voidptr
fn C.zip_close(archive voidptr) int
fn C.zip_source_buffer(archive voidptr, data voidptr, length u64, free_data int) voidptr
fn C.zip_file_add(archive voidptr, name &char, source voidptr, flags u32) i64
fn C.zip_set_file_compression(archive voidptr, index u64, method i32, flags u32) int
fn C.zip_file_set_encryption(archive voidptr, index u64, method u16, password &char) int
fn C.zip_fopen_encrypted(archive voidptr, name &char, flags u32, password &char) voidptr
fn C.zip_fread(file voidptr, buffer voidptr, length u64) i64
fn C.zip_fclose(file voidptr) int

fn main() {
	path := os.abs_path('libzip-roundtrip.zip')
	defer { os.rm(path) or {} }
	mut code := i32(0)
	archive := C.zip_open(&char(path.str), C.ZIP_CREATE | C.ZIP_TRUNCATE, &code)
	assert archive != unsafe { nil }
	data := 'Vinix ZIP compression and AES round trip\n'
	source := C.zip_source_buffer(archive, data.str, u64(data.len), 0)
	assert source != unsafe { nil }
	index := C.zip_file_add(archive, c'probe.txt', source, C.ZIP_FL_ENC_UTF_8)
	assert index >= 0
	assert C.zip_set_file_compression(archive, u64(index), C.ZIP_CM_DEFLATE, 6) == 0
	assert C.zip_file_set_encryption(archive, u64(index), C.ZIP_EM_AES_256, c'fixture-password') == 0
	assert C.zip_close(archive) == 0
	reader := C.zip_open(&char(path.str), C.ZIP_RDONLY, &code)
	assert reader != unsafe { nil }
	assert C.zip_fopen_encrypted(reader, c'probe.txt', 0, c'wrong-password') == unsafe { nil }
	file := C.zip_fopen_encrypted(reader, c'probe.txt', 0, c'fixture-password')
	assert file != unsafe { nil }
	mut buffer := [128]u8{}
	count := C.zip_fread(file, &buffer[0], u64(buffer.len))
	assert count == data.len
	assert buffer[..int(count)].bytestr() == data
	assert C.zip_fread(file, &buffer[0], u64(buffer.len)) == 0
	assert C.zip_fclose(file) == 0
	assert C.zip_close(reader) == 0
	println('Target libzip ZIP/Deflate/AES round trip and wrong-password rejection passed')
}
