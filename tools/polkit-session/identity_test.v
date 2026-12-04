module main

import os

fn fixture() string {
	result := os.exec(['mktemp', '-d', os.temp_dir() + '/vinix-polkit-session.XXXXXXXX'])
	assert result.exit_code == 0
	root := result.output.trim_space()
	os.mkdir_all(root + '/sys/kernel') or { panic(err) }
	os.write_file(root + '/sys/kernel/seat_session', '42\n') or { panic(err) }
	return root
}

fn stat_record(pid u32, state string, started u64) string {
	mut fields := []string{len: 20, init: '0'}
	fields[0] = state
	fields[19] = started.str()
	return '${pid} (a tricky) process name) ' + fields.join(' ') + '\n'
}

fn add_process(root string, pid u32, uid u32, session u32) {
	base := root + '/' + pid.str()
	os.mkdir(base) or { panic(err) }
	os.write_file(base + '/stat', stat_record(pid, 'S', 12345)) or { panic(err) }
	os.write_file(base + '/loginuid', uid.str() + '\n') or { panic(err) }
	os.write_file(base + '/sessionid', session.str() + '\n') or { panic(err) }
}

fn test_real_labels_define_owner_and_active_seat() {
	root := fixture()
	defer { os.rmdir_all(root) or {} }
	add_process(root, 101, 1000, 42)
	add_process(root, 102, 1000, 42)
	add_process(root, 103, 1001, 43)
	assert session_for_pid(root, 101)!.record() == 'vinix-42\t1000\t1\t1'
	assert session_by_id(root, 42)!.record() == 'vinix-42\t1000\t1\t1'
	assert session_for_pid(root, 103)!.record() == 'vinix-43\t1001\tunknown\t0'
	os.write_file(root + '/sys/kernel/seat_session', '43\n')!
	assert session_by_id(root, 42)!.record() == 'vinix-42\t1000\tunknown\t0'
	assert session_by_id(root, 43)!.record() == 'vinix-43\t1001\t1\t1'
	os.write_file(root + '/sys/kernel/seat_session', '0\n')!
	assert session_by_id(root, 43)!.record() == 'vinix-43\t1001\tunknown\t0'
}

fn test_no_login_and_missing_process_fail_closed() {
	root := fixture()
	defer { os.rmdir_all(root) or {} }
	add_process(root, 101, u32(0xffffffff), 0)
	if _ := session_for_pid(root, 101) {
		assert false
	}
	if _ := session_for_pid(root, 999) {
		assert false
	}
	if _ := session_by_id(root, 0) {
		assert false
	}
	if _ := session_by_id(root, 42) {
		assert false
	}
}

fn test_inconsistent_owner_and_exited_process_fail_closed() {
	root := fixture()
	defer { os.rmdir_all(root) or {} }
	add_process(root, 101, 1000, 42)
	add_process(root, 102, 1001, 42)
	if _ := session_by_id(root, 42) {
		assert false
	}
	os.write_file(root + '/102/sessionid', '43\n')!
	os.write_file(root + '/101/stat', stat_record(101, 'Z', 12345))!
	if _ := session_for_pid(root, 101) {
		assert false
	}
	if _ := session_by_id(root, 42) {
		assert false
	}
}

fn test_malformed_and_oversized_kernel_records_fail_closed() {
	root := fixture()
	defer { os.rmdir_all(root) or {} }
	add_process(root, 101, 1000, 42)
	os.write_file(root + '/sys/kernel/seat_session', 'not-an-id\n')!
	if _ := session_for_pid(root, 101) {
		assert false
	}
	os.write_file(root + '/sys/kernel/seat_session', '42\n')!
	os.write_file(root + '/101/stat', stat_record(202, 'S', 12345))!
	if _ := session_for_pid(root, 101) {
		assert false
	}
	os.write_file(root + '/101/stat', 'X'.repeat(8192))!
	if _ := session_for_pid(root, 101) {
		assert false
	}
}

fn test_stat_parser_and_identifiers() {
	assert process_stamp(stat_record(101, 'S', 12345), 101)! == 12345
	for text in ['', '01', '-1', '+1', '4294967296', '1/../../2', '1;ignored'] {
		if _ := decimal(text) {
			assert false, text
		}
	}
	assert decimal('4294967295')! == u32(0xffffffff)
	if _ := command(['session', 'other-42']) {
		assert false
	}
	if _ := command(['pid', '../42']) {
		assert false
	}
}
