// Resolve Polkit session facts from Vinix's immutable kernel login labels.
module main

import os
import strconv

#include <unistd.h>

fn C.read(fd int, buffer voidptr, size u64) i64

struct Identity {
	pid     u32
	started u64
	uid     u32
	session u32
}

struct Session {
	id     u32
	uid    u32
	active bool
}

// Bound each procfs read and avoid stdio's read-until-EOF and seeking paths.
fn proc_text(path string) !string {
	mut file := os.open(path)!
	defer { file.close() }
	mut buffer := [8192]u8{}
	got := C.read(file.fd, &buffer[0], sizeof(buffer))
	if got <= 0 || got >= buffer.len {
		return error('unreadable or oversized proc record: ' + path)
	}
	return buffer[..int(got)].bytestr()
}

fn decimal(value string) !u32 {
	if value == '' || !value.bytes().all(it.is_digit()) {
		return error('expected a decimal identifier')
	}
	parsed := strconv.parse_uint(value, 10, 32)!
	if parsed.str() != value { return error('noncanonical identifier') }
	return u32(parsed)
}

fn read_id(path string) !u32 {
	return decimal(proc_text(path)!.trim_space())
}

fn process_stamp(raw string, pid u32) !u64 {
	if raw.all_before(' (') != pid.str() { return error('process identifier changed') }
	close := raw.last_index(') ') or { return error('malformed process stat record') }
	fields := raw[close + 2..].fields()
	if fields.len < 20 || fields[0] !in ['R', 'S', 'D', 'T', 't', 'I', 'P'] {
		return error('process is unavailable or has exited')
	}
	if !fields[19].bytes().all(it.is_digit()) { return error('invalid process creation time') }
	return strconv.parse_uint(fields[19], 10, 64)
}

fn process_identity(root string, pid u32) !Identity {
	if pid == 0 { return error('no such process') }
	base := root + '/' + pid.str()
	before := process_stamp(proc_text(base + '/stat')!, pid)!
	session := read_id(base + '/sessionid')!
	uid := read_id(base + '/loginuid')!
	if session == 0 || uid == u32(0xffffffff) {
		return error('process has no kernel login session')
	}
	if read_id(base + '/sessionid')! != session || read_id(base + '/loginuid')! != uid
		|| process_stamp(proc_text(base + '/stat')!, pid)! != before {
		return error('process identity changed during session lookup')
	}
	return Identity{pid, before, uid, session}
}

fn seat(root string) !u32 {
	return read_id(root + '/sys/kernel/seat_session')
}

fn session_for_pid(root string, pid u32) !Session {
	before := seat(root)!
	identity := process_identity(root, pid)!
	if seat(root)! != before { return error('seat changed during session lookup') }
	return Session{identity.session, identity.uid, before != 0 && before == identity.session}
}

fn session_by_id(root string, id u32) !Session {
	if id == 0 { return error('no such login session') }
	before := seat(root)!
	entries := os.ls(root)!
	if entries.len > 100000 { return error('process inventory exceeds session lookup limit') }
	mut owner := u32(0)
	mut found := false
	for entry in entries {
		pid := decimal(entry) or { continue }
		if read_id(root + '/' + entry + '/sessionid') or { continue } != id { continue }
		identity := process_identity(root, pid) or { continue }
		if identity.session != id { continue }
		if found && identity.uid != owner { return error('inconsistent kernel session owner') }
		owner = identity.uid
		found = true
	}
	if !found { return error('no live process belongs to the login session') }
	if seat(root)! != before { return error('seat changed during session lookup') }
	return Session{id, owner, before != 0 && before == id}
}

fn (s Session) record() string {
	// The kernel proves locality for its current seat. It does not expose a
	// session's historical locality: report that distinction explicitly so a
	// policy adapter cannot mistake an unknown background session for a remote
	// one and choose its allow_any policy accidentally.
	local := if s.active { '1' } else { 'unknown' }
	flag := if s.active { '1' } else { '0' }
	return 'vinix-${s.id}\t${s.uid}\t${local}\t${flag}'
}
