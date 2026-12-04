module main

#flag -lpolkit-gobject-1 -lgio-2.0 -lgobject-2.0 -lglib-2.0
#include <polkit/polkit.h>

@[typedef]
struct C.GError {}

fn C.polkit_unix_process_new_for_owner(pid int, started u64, uid int) voidptr
fn C.polkit_unix_process_get_pid(process voidptr) int
fn C.polkit_unix_process_get_start_time(process voidptr) u64
fn C.polkit_unix_process_get_uid(process voidptr) int
fn C.polkit_unix_session_new(id &char) voidptr
fn C.polkit_unix_session_get_session_id(session voidptr) &char
fn C.polkit_subject_to_string(subject voidptr) &char
fn C.polkit_subject_from_string(text &char, failure &&C.GError) voidptr
fn C.polkit_subject_equal(first voidptr, second voidptr) int
fn C.polkit_subject_hash(subject voidptr) u32
fn C.polkit_unix_user_new(uid int) voidptr
fn C.polkit_unix_user_get_uid(user voidptr) int
fn C.polkit_identity_to_string(identity voidptr) &char
fn C.polkit_identity_from_string(text &char, failure &&C.GError) voidptr
fn C.polkit_identity_equal(first voidptr, second voidptr) int
fn C.g_object_unref(object voidptr)
fn C.g_free(memory voidptr)
fn C.g_error_free(failure &C.GError)

fn roundtrip(subject voidptr) {
	assert subject != unsafe { nil }
	defer { C.g_object_unref(subject) }
	text := C.polkit_subject_to_string(subject)
	assert text != unsafe { nil }
	defer { C.g_free(text) }
	mut failure := unsafe { &C.GError(nil) }
	parsed := C.polkit_subject_from_string(text, &failure)
	assert failure == unsafe { nil } && parsed != unsafe { nil }
	defer { C.g_object_unref(parsed) }
	assert C.polkit_subject_equal(subject, parsed) == 1
	assert C.polkit_subject_hash(subject) == C.polkit_subject_hash(parsed)
}

fn main() {
	process := C.polkit_unix_process_new_for_owner(123, 456, 1000)
	assert process != unsafe { nil }
	assert C.polkit_unix_process_get_pid(process) == 123
	assert C.polkit_unix_process_get_start_time(process) == 456
	assert C.polkit_unix_process_get_uid(process) == 1000
	roundtrip(process)
	session := C.polkit_unix_session_new(c'vinix-42')
	assert session != unsafe { nil }
	assert unsafe { C.polkit_unix_session_get_session_id(session).vstring() } == 'vinix-42'
	roundtrip(session)
	identity := C.polkit_unix_user_new(1000)
	assert identity != unsafe { nil } && C.polkit_unix_user_get_uid(identity) == 1000
	defer { C.g_object_unref(identity) }
	text := C.polkit_identity_to_string(identity)
	assert text != unsafe { nil }
	defer { C.g_free(text) }
	mut failure := unsafe { &C.GError(nil) }
	parsed := C.polkit_identity_from_string(text, &failure)
	assert failure == unsafe { nil } && parsed != unsafe { nil }
	defer { C.g_object_unref(parsed) }
	assert C.polkit_identity_equal(identity, parsed) == 1
	invalid := C.polkit_subject_from_string(c'not-a-subject', &failure)
	assert invalid == unsafe { nil } && failure != unsafe { nil }
	C.g_error_free(failure)
	println('Polkit public process, session and identity APIs preserve IDs and reject invalid subjects')
}
