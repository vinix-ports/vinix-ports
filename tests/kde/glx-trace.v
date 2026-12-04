// Diagnostic-only preload: bracket real GLX swaps without changing their result.
// Build with -enable-globals -shared -gc none -d no_backtrace for the target libc.
module main

import sync.stdatomic

#include <dlfcn.h>
#include <errno.h>
#include <stdio.h>
#flag -ldl

__global (
	swap_calls u64
)

fn C.dlsym(voidptr, &char) voidptr
fn C.__errno_location() &int
fn C.fputs(&char, voidptr) int
fn C._exit(int)

type SwapBuffers = fn (voidptr, u64)

@[export: 'glXSwapBuffers']
fn trace_swap_buffers(display voidptr, drawable u64) {
	mut errno_slot := C.__errno_location()
	previous_errno := unsafe { *errno_slot }
	address := C.dlsym(unsafe { voidptr(C.RTLD_NEXT) }, c'glXSwapBuffers')
	if address == unsafe { nil } {
		C.fputs(c'VINIX GLX SWAP RESOLVE FAILED\n', C.stderr)
		C._exit(127)
		return
	}
	trace := stdatomic.add_u64(&swap_calls, 1) < 128
	if trace { C.fputs(c'VINIX GLX SWAP ENTER\n', C.stderr) }
	unsafe { *errno_slot = previous_errno }
	actual := unsafe { SwapBuffers(address) }
	actual(display, drawable)
	result_errno := unsafe { *errno_slot }
	if trace { C.fputs(c'VINIX GLX SWAP EXIT\n', C.stderr) }
	unsafe { *errno_slot = result_errno }
}
