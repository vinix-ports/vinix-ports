// Preserve the freshly installed signed client and boot a separate test image.
module main

import os

fn checked(args []string, output string) ! {
	mut log := os.open_append(output + '/commands.log')!
	log.writeln(args.map(os.quoted_path(it)).join(' '))!
	log.close()
	r := os.exec(args)
	if r.exit_code != 0 { return error(args[0] + ': ' + r.output) }
}

fn main() {
	assert os.args.len == 5, 'usage: kwin-boot SIGNED_CLIENT GUEST_FIXTURE XORG_CONFIG NEW_OUTPUT'
	client, fixture, config, output := os.args[1], os.args[2], os.args[3], os.args[4]
	assert !os.exists(output) && !os.is_link(output)
	assert os.is_dir(client + '/db/local') && os.is_file(client + '/root/usr/bin/kwin_x11')
	os.mkdir_all(output + '/image/boot')!
	os.write_file(output + '/commands.log', '')!
	audit := os.exec(['installed-root', 'x86_64', client])
	os.write_file(output + '/installed-root.log', audit.output)!
	assert audit.exit_code == 0, 'fresh signed runtime audit failed: ' + audit.output
	for path in ['usr/bin/gcc', 'usr/bin/g++', 'var/lib/vinix/repository'] {
		assert !os.exists(client + '/root/' + path) && !os.is_link(client + '/root/' + path), 'unexpected compiler or offline repository in the runtime root: ' + path
	}
	root := output + '/root'
	// This root is read only after staging. Unlink init before replacing it;
	// keep the signed client files intact while reusing their bytes.
	checked(['cp', '-al', '--', client + '/root', root], output)!
	for dir in ['dev', 'proc', 'sys', 'tmp', 'run', 'etc', 'sbin'] {
		os.mkdir_all(root + '/' + dir)!
	}
	// BusyBox's init applet may own this link; never follow it when replacing init.
	if os.exists(root + '/sbin/init') || os.is_link(root + '/sbin/init') {
		os.rm(root + '/sbin/init')!
	}
	os.cp(fixture, root + '/kwin-guest')!
	os.chmod(root + '/kwin-guest', 0o755)!
	os.symlink('/kwin-guest', root + '/sbin/init')!
	os.cp(config, root + '/kwin-xorg.conf')!
	assert os.read_file(root + '/etc/passwd')!.contains('nobody:')
	os.cp(root + '/usr/lib/vinix/boot/vinix', output + '/image/boot/vinix')!
	for name in ['limine-bios.sys', 'limine-bios-cd.bin'] {
		os.cp(root + '/usr/lib/vinix/boot/limine/' + name, output + '/image/boot/' + name)!
	}
	os.write_file(output + '/image/boot/limine.conf', 'timeout: 0\nserial: yes\nverbose: yes\n/Native KWin Xorg\n' +
		'    protocol: limine\n    kernel_path: boot():/boot/vinix\n    resolution: 1024x768x32\n' +
		'    kaslr: no\n    module_path: boot():/boot/initramfs.tar\n    cmdline: vinix.disk=live\n')!
	// Match the release builder's uncompressed initramfs format. Qualification
	// of the kernel's optional gzip decoder is separate from the desktop check.
	checked(['tar', '--format=ustar', '--owner=0', '--group=0', '-cf',
		output + '/image/boot/initramfs.tar', '-C', root, '.'], output)!
	checked(['xorriso', '-as', 'mkisofs', '-R', '-r', '-b', 'boot/limine-bios-cd.bin', '-no-emul-boot',
		'-boot-load-size', '4', '-boot-info-table', '-o', output + '/guest.iso', output + '/image'], output)!
	checked(['timeout', '240s', 'qemu-system-x86_64', '-machine', 'q35', '-vga', 'std', '-cdrom',
		output + '/guest.iso', '-boot', 'd', '-accel', 'kvm', '-cpu', 'host', '-m', '4096', '-smp',
		'2', '-nic', 'none', '-display', 'none', '-monitor', 'none', '-serial',
		'file:' + output + '/serial.log', '-no-reboot'], output)!
	text := os.read_file(output + '/serial.log')!
	assert text.split_into_lines().map(it.trim_space()).contains('VINIX KWIN XORG GUEST PASS')
	assert !text.contains('KERNEL PANIC') && !text.contains('VINIX KWIN GUEST FAIL')
	println('Actual Vinix unprivileged KWin window management and XTest input passed: ' + output)
}
