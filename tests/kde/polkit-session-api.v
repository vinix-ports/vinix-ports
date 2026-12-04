module main

import os
import strconv

#flag -lpolkit-gobject-1 -lgio-2.0 -lgobject-2.0 -lglib-2.0
#include <polkit/polkit.h>

@[typedef]
struct C.GError {
	message &char
}

fn C.polkit_unix_session_new_for_process_sync(pid int, cancellable voidptr, error &&C.GError) voidptr
fn C.polkit_unix_session_get_session_id(session voidptr) &char
fn C.polkit_subject_exists_sync(subject voidptr, cancellable voidptr, error &&C.GError) int
fn C.g_object_unref(object voidptr)

fn main() {
	assert os.args.len == 3
	pid := strconv.atoi(os.args[1])!
	mut failure := unsafe { &C.GError(nil) }
	session := C.polkit_unix_session_new_for_process_sync(pid, unsafe { nil }, &failure)
	if failure != unsafe { nil } { eprintln(unsafe { failure.message.vstring() }) }
	assert session != unsafe { nil } && failure == unsafe { nil }
	defer { C.g_object_unref(session) }
	assert unsafe { C.polkit_unix_session_get_session_id(session).vstring() } == os.args[2]
	assert C.polkit_subject_exists_sync(session, unsafe { nil }, &failure) == 1
	assert failure == unsafe { nil }
	println('Native Polkit public PID/session/exists API passed')
}
