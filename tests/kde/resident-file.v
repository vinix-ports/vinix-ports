// Inspect file-cache residency without reading file contents or faulting pages.
module main

import os

#include <fcntl.h>
#include <sys/mman.h>
#include <unistd.h>

fn C.open(&char, i32, ...) i32
fn C.mmap(voidptr, usize, i32, i32, i32, i64) voidptr
fn C.mincore(voidptr, usize, &u8) i32
fn C.munmap(voidptr, usize) i32
fn C.sysconf(i32) i64

fn main() {
	assert os.args.len > 1, 'usage: resident-file FILE...'
	page := u64(C.sysconf(C._SC_PAGESIZE))
	assert page > 0
	println('bytes\tresident_pages\ttotal_pages\tfile')
	for path in os.args[1..] {
		size := u64(os.file_size(path))
		assert size > 0 && os.is_file(path), 'requires a nonempty regular file: ' + path
		fd := C.open(path.str, C.O_RDONLY)
		assert fd >= 0
		mapped := C.mmap(unsafe { nil }, usize(size), C.PROT_NONE, C.MAP_PRIVATE, fd, 0)
		assert mapped != unsafe { voidptr(-1) }
		mut pages := []u8{len: int((size + page - 1) / page)}
		assert C.mincore(mapped, usize(size), pages.data) == 0
		resident := pages.filter((it & 1) != 0).len
		assert C.munmap(mapped, usize(size)) == 0
		C.close(fd)
		println('${size}\t${resident}\t${pages.len}\t${path}')
	}
}
