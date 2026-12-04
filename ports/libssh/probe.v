module main

import os

#flag -lssh
#include "libssh/libssh.h"

struct C.ssh_key_struct {}

fn C.ssh_init() int
fn C.ssh_finalize() int
fn C.ssh_new() voidptr
fn C.ssh_free(session voidptr)
fn C.ssh_options_set(session voidptr, option int, value voidptr) int
fn C.ssh_options_parse_config(session voidptr, filename &char) int
fn C.ssh_options_get(session voidptr, option int, value &&char) int
fn C.ssh_options_get_port(session voidptr, port &u32) int
fn C.ssh_pki_generate(kind int, parameter int, key &&C.ssh_key_struct) int
fn C.ssh_pki_export_pubkey_base64(key &C.ssh_key_struct, text &&char) int
fn C.ssh_pki_import_pubkey_base64(text &char, kind int, key &&C.ssh_key_struct) int
fn C.ssh_key_cmp(first &C.ssh_key_struct, second &C.ssh_key_struct, mode int) int
fn C.ssh_key_free(key &C.ssh_key_struct)
fn C.ssh_string_free_char(text &char)

fn main() {
	assert C.ssh_init() == C.SSH_OK
	defer { C.ssh_finalize() }
	mut key := unsafe { &C.ssh_key_struct(nil) }
	assert C.ssh_pki_generate(C.SSH_KEYTYPE_ED25519, 0, &key) == C.SSH_OK
	defer { C.ssh_key_free(key) }
	mut encoded := unsafe { &char(nil) }
	assert C.ssh_pki_export_pubkey_base64(key, &encoded) == C.SSH_OK
	defer { C.ssh_string_free_char(encoded) }
	mut imported := unsafe { &C.ssh_key_struct(nil) }
	assert C.ssh_pki_import_pubkey_base64(encoded, C.SSH_KEYTYPE_ED25519, &imported) == C.SSH_OK
	defer { C.ssh_key_free(imported) }
	assert C.ssh_key_cmp(key, imported, C.SSH_KEY_CMP_PUBLIC) == 0
	println('Target libssh Ed25519 public key export/import passed')
	session := C.ssh_new()
	assert session != unsafe { nil }
	defer { C.ssh_free(session) }
	assert C.ssh_options_set(session, C.SSH_OPTIONS_HOST, c'vinix-config-probe') == C.SSH_OK
	path := os.abs_path('ssh-config-probe')
	os.write_file(path, 'Host vinix-config-probe\n  HostName 127.0.0.1\n  User vinix-test-user\n  Port 2222\n') or {
		panic(err)
	}
	defer { os.rm(path) or {} }
	assert C.ssh_options_parse_config(session, &char(path.str)) == C.SSH_OK
	mut user := unsafe { &char(nil) }
	assert C.ssh_options_get(session, C.SSH_OPTIONS_USER, &user) == C.SSH_OK
	defer { C.ssh_string_free_char(user) }
	assert unsafe { user.vstring() } == 'vinix-test-user'
	mut host := unsafe { &char(nil) }
	assert C.ssh_options_get(session, C.SSH_OPTIONS_HOST, &host) == C.SSH_OK
	defer { C.ssh_string_free_char(host) }
	assert unsafe { host.vstring() } == '127.0.0.1'
	mut port := u32(0)
	assert C.ssh_options_get_port(session, &port) == C.SSH_OK && port == 2222
	println('Target libssh Host, HostName, User and Port configuration passed')
}
