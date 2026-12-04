// Reuse a prepared x86_64 guest image when only the fixture changes.
// Every run keeps its own copy of the raw initramfs, ISO and serial log.
module main

import os

fn checked(args []string, output string) !string {
	mut log := os.open_append(os.join_path(output, 'commands.log'))!
	log.writeln(args.map(os.quoted_path(it)).join(' '))!
	log.close()
	result := os.exec(args)
	if result.exit_code != 0 {
		return error('${args[0]} exited ${result.exit_code}: ${result.output}')
	}
	return result.output
}

fn recheck(base string, root string, fixture string, output string, payload []string) ! {
	if os.exists(output) || !os.is_file(os.join_path(base, 'image/boot/initramfs.tar.gz'))
		|| !os.is_file(fixture) || payload.len == 0 {
		return error('expected a prepared boot directory, fixture, new output and payload files')
	}
	for path in payload {
		if os.is_abs_path(path) || path.split('/').any(it in ['', '.', '..'])
			|| !os.is_file(os.join_path(root, path)) || os.is_link(os.join_path(root, path)) {
			return error('expected regular payload files relative to the guest root: ' + path)
		}
	}
	os.mkdir(output)!
	os.write_file(os.join_path(output, 'commands.log'), '')!
	checked(['cp', '-a', '--reflink=auto', os.join_path(base, 'image'), os.join_path(output, 'image')], output)!
	overrides := os.join_path(output, 'overrides')
	os.mkdir(overrides)!
	os.cp(fixture, os.join_path(overrides, 'userland-check.sh'))!
	os.chmod(os.join_path(overrides, 'userland-check.sh'), 0o755)!
	boot := os.join_path(output, 'image/boot')
	archive := os.join_path(boot, 'initramfs.tar.gz')
	// The kernel needs parent directory entries before new files. Adding
	// directories without recursion preserves the rest of the prepared root.
	// tar refuses compressed input rather than modifying it.
	mut parents := []string{}
	for path in payload {
		mut parent := os.dir(path)
		for parent != '.' {
			if parent !in parents { parents << parent }
			parent = os.dir(parent)
		}
	}
	parents.sort()
	if parents.len > 0 {
		checked(['tar', '--format=ustar', '--owner=0', '--group=0', '--no-recursion', '-rf', archive,
			'-C', root, ...parents], output)!
	}
	checked(['tar', '--format=ustar', '--owner=0', '--group=0', '-rf', archive, '-C', root, ...payload,
		'-C', overrides, './userland-check.sh'], output)!
	iso := os.join_path(output, 'guest.iso')
	checked(['xorriso', '-as', 'mkisofs', '-R', '-r', '-b', 'boot/limine-bios-cd.bin', '-no-emul-boot',
		'-boot-load-size', '4', '-boot-info-table', '-o', iso, os.join_path(output, 'image')], output)!
	log := os.join_path(output, 'serial.log')
	// BIOS loading of the complete diagnostic SDK can take over six minutes.
	// This bounds boot time; the in-guest rendering assertions keep their own deadlines.
	checked(['timeout', '600s', 'qemu-system-x86_64', '-machine', 'q35', '-vga', 'std', '-cdrom',
		iso, '-boot', 'd', '-accel', 'kvm', '-cpu', 'host', '-m', '4096', '-smp', '2', '-nic',
		'none', '-display', 'none', '-monitor', 'none', '-serial', 'file:' + log, '-no-reboot'], output)!
	if 'VPAC FIXTURE GUEST PASS' !in os.read_lines(log)!.map(it.trim_space()) {
		return error('guest verification failed; see ' + log)
	}
	println('Vinix x86_64 fixture passed; see ' + log)
}

fn main() {
	if os.args.len < 6 {
		eprintln('usage: recheck BASE_BOOT GUEST_ROOT FIXTURE NEW_OUTPUT PAYLOAD...')
		exit(2)
	}
	recheck(os.real_path(os.args[1]), os.real_path(os.args[2]), os.real_path(os.args[3]),
		os.abs_path(os.args[4]), os.args[5..]) or {
		eprintln(err)
		exit(1)
	}
}
