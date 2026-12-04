// Reuse the immutable password fixture's shipped accounts, daemon and libraries.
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
	assert os.args.len == 6, 'usage: screenlock-pam-boot FROZEN_PASSWORD_ROOT BOOT_BASE INIT ADAPTER NEW_OUTPUT'
	reference, base, init, adapter, output := os.args[1], os.args[2], os.args[3], os.args[4], os.args[5]
	assert !os.exists(output) && !os.is_link(output)
	os.mkdir_all(output + '/image/boot')!
	os.write_file(output + '/commands.log', '')!
	root := output + '/root'
	// Absolute loader links are resolved inside the guest, not on the host.
	checked(['cp', '-a', '--', reference, root], output)!
	os.cp(init, root + '/sbin/init')!
	os.chmod(root + '/sbin/init', 0o755)!
	os.cp(adapter, root + '/usr/libexec/vinix-screenlock-auth')!
	os.chmod(root + '/usr/libexec/vinix-screenlock-auth', 0o755)!
	os.write_file(root + '/etc/pam.d/vinix-screenlock', '#%PAM-1.0\n' +
		'auth requisite pam_exec.so expose_authtok /usr/libexec/vinix-screenlock-auth\n' +
		'account required pam_deny.so\npassword required pam_deny.so\nsession required pam_deny.so\n')!
	for name in ['vinix', 'limine-bios.sys', 'limine-bios-cd.bin'] {
		os.cp(base + '/' + name, output + '/image/boot/' + name)!
	}
	os.write_file(output + '/image/boot/limine.conf', 'timeout: 0\nserial: yes\nverbose: yes\n/Native screenlock PAM\n' +
		'    protocol: limine\n    kernel_path: boot():/boot/vinix\n    resolution: 1024x768x32\n' +
		'    kaslr: no\n    module_path: boot():/boot/initramfs.tar.gz\n    cmdline: vinix.disk=live\n')!
	checked(['tar', '--format=ustar', '--owner=0', '--group=0', '-czf',
		output + '/image/boot/initramfs.tar.gz', '-C', root, '.'], output)!
	checked(['xorriso', '-as', 'mkisofs', '-R', '-r', '-b', 'boot/limine-bios-cd.bin', '-no-emul-boot',
		'-boot-load-size', '4', '-boot-info-table', '-o', output + '/guest.iso', output + '/image'], output)!
	checked(['timeout', '240s', 'qemu-system-x86_64', '-machine', 'q35', '-vga', 'std', '-cdrom',
		output + '/guest.iso', '-boot', 'd', '-accel', 'kvm', '-cpu', 'host', '-m', '2048', '-smp',
		'2', '-nic', 'none', '-display', 'none', '-monitor', 'none', '-serial',
		'file:' + output + '/serial.log', '-no-reboot'], output)!
	text := os.read_file(output + '/serial.log')!
	assert text.split_into_lines().map(it.trim_space()).contains('VINIX SCREENLOCK PAM PASS')
	assert !text.contains('KERNEL PANIC') && !text.contains('VINIX SCREENLOCK PAM FAIL')
	println('Actual Vinix unprivileged screenlock PAM flow passed: ' + output)
}
