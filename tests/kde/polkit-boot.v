// Boot a small native identity fixture without copying the complete Qt SDK.
module main

import os

fn checked(args []string, output string) !string {
	mut log := os.open_append(output + '/commands.log')!
	log.writeln(args.map(os.quoted_path(it)).join(' '))!
	log.close()
	result := os.exec(args)
	if result.exit_code != 0 {
		return error('${args[0]} exited ${result.exit_code}: ${result.output}')
	}
	return result.output
}

fn boot(base string, init string, resolver string, output string) ! {
	if os.exists(output) || os.is_link(output) {
		return error('expected new external evidence directory')
	}
	for path in [init, resolver, base + '/vinix', base + '/limine-bios.sys',
		base + '/limine-bios-cd.bin'] {
		if !os.is_file(path) || os.is_link(path) {
			return error('expected regular fixture input: ' + path)
		}
	}
	os.mkdir_all(output + '/image/boot')!
	os.mkdir_all(output + '/root/sbin')!
	os.write_file(output + '/commands.log', '')!
	for binary in [init, resolver] {
		if checked(['readelf', '-lW', binary], output)!.contains('INTERP') {
			return error('the minimal identity fixture requires static binaries')
		}
	}
	root := output + '/root'
	os.cp(init, root + '/sbin/init')!
	os.cp(resolver, root + '/vinix-polkit-session')!
	os.chmod(root + '/sbin/init', 0o755)!
	os.chmod(root + '/vinix-polkit-session', 0o755)!
	for path in ['dev', 'proc', 'sys', 'tmp', 'run', 'etc'] { os.mkdir(root + '/' + path)! }
	os.write_file(root + '/etc/passwd', 'root:x:0:0:root:/root:/bin/sh\n' +
		'_polkitd:x:100:100:Polkit:/var/lib/polkit-1:/sbin/nologin\n')!
	os.write_file(root + '/etc/group', 'root:x:0:\n_polkitd:x:100:\n')!
	os.chmod(root + '/tmp', 0o1777)!
	image := output + '/image'
	for name in ['vinix', 'limine-bios.sys', 'limine-bios-cd.bin'] {
		os.cp(base + '/' + name, image + '/boot/' + name)!
	}
	os.write_file(image + '/boot/limine.conf', 'timeout: 0\nserial: yes\nverbose: yes\n/Native sessions\n' +
		'    protocol: limine\n    kernel_path: boot():/boot/vinix\n    resolution: 1024x768x32\n' +
		'    kaslr: no\n    module_path: boot():/boot/initramfs.tar.gz\n    cmdline: vinix.disk=live\n')!
	checked(['tar', '--format=ustar', '--owner=0', '--group=0', '-czf',
		image + '/boot/initramfs.tar.gz', '-C', root, '.'], output)!
	checked(['xorriso', '-as', 'mkisofs', '-R', '-r', '-b', 'boot/limine-bios-cd.bin', '-no-emul-boot',
		'-boot-load-size', '4', '-boot-info-table', '-o', output + '/guest.iso', image], output)!
	log := output + '/serial.log'
	checked(['timeout', '90s', 'qemu-system-x86_64', '-machine', 'q35', '-vga', 'std', '-cdrom',
		output + '/guest.iso', '-boot', 'd', '-accel', 'kvm', '-cpu', 'host', '-m', '1024', '-smp',
		'2', '-nic', 'none', '-display', 'none', '-monitor',
		'unix:' + output + '/monitor.sock,server=on,wait=off', '-serial', 'file:' + log, '-no-reboot'], output)!
	text := os.read_file(log)!
	if 'VINIX POLKIT SESSION GUEST PASS' !in text.split_into_lines().map(it.trim_space())
		|| text.contains('KERNEL PANIC') || text.contains('VINIX POLKIT SESSION GUEST FAIL') {
		return error('native kernel session qualification failed; see ' + log)
	}
	println('Real Vinix session identity and seat checks passed; see ' + log)
}

fn main() {
	if os.args.len != 5 {
		eprintln('usage: polkit-boot KERNEL_BOOT_DIR STATIC_INIT STATIC_RESOLVER NEW_EVIDENCE_DIRECTORY')
		exit(2)
	}
	boot(os.real_path(os.args[1]), os.real_path(os.args[2]), os.real_path(os.args[3]), os.abs_path(os.args[4])) or {
		eprintln(err)
		exit(1)
	}
}
