module main

import os
import accountcore

fn checked(args []string, output string) !string {
	mut log := os.open_append(output + '/commands.log')!
	log.writeln(args.map(os.quoted_path(it)).join(' '))!
	log.close()
	result := os.exec(args)
	if result.exit_code != 0 { return error(args[0] + ' failed: ' + result.output) }
	return result.output
}

fn copy_entry(source string, target string) ! {
	os.mkdir_all(os.dir(target))!
	if os.is_link(source) {
		if os.exists(target) || os.is_link(target) { os.rm(target)! }
		os.symlink(os.readlink(source)!, target)!
	} else {
		os.cp(source, target)!
		os.chmod(target, int(os.stat(source)!.mode) & 0o7777)!
	}
}

fn libraries(source string, target string) ! {
	for path in os.walk_ext(source, '') {
		if !os.is_file(path) && !os.is_link(path) { continue }
		name := os.base(path)
		if name.ends_with('.so') || name.contains('.so.') {
			copy_entry(path, target + path[source.len..])!
		}
	}
}

fn boot(args []string) ! {
	if args.len != 11 {
		return error('usage: polkit-authority-boot BOOT_BASE SDK_ROOT POLKIT_STAGE AUTH_ARCHIVE INIT API LAUNCHER RESOLVER DBUS_WRAPPER PORT_DIR NEW_OUTPUT')
	}
	base, sdk, stage, archive, init, api, launcher, resolver, bus_wrapper, port, output := args[0], args[1], args[2], args[3], args[4], args[5], args[6], args[7], args[8], args[9], args[10]
	if os.exists(output) || os.is_link(output) {
		return error('requires a new external evidence directory')
	}
	for path in [base + '/vinix', base + '/limine-bios.sys', base + '/limine-bios-cd.bin', archive,
		init, api, launcher, resolver, bus_wrapper] {
		if !os.is_file(path) { return error('missing fixture input: ' + path) }
	}
	os.mkdir_all(output + '/image/boot')!
	os.mkdir_all(output + '/root')!
	os.write_file(output + '/commands.log', '')!
	root := output + '/root'
	if os.getenv('VINIX_POLKIT_PASSWORD_FIXTURE') == '1' {
		os.write_file(root + '/authentication-fixture', 'Isolated native password qualification.\n')!
		probe := os.getenv('VINIX_PAM_FDS_PROBE')
		if !os.is_file(probe) { return error('password fixture requires VINIX_PAM_FDS_PROBE') }
		copy_entry(probe, root + '/pam-fds-probe')!
	}
	if os.getenv('VINIX_POLKIT_DIRECT_DAEMON') == '1' {
		os.write_file(root + '/root-polkit-start', 'Direct root startup; activation and PAM remain separately unqualified.\n')!
	}
	for dir in ['dev', 'proc', 'sys', 'tmp', 'run', 'etc', 'run/dbus', 'var/lib/dbus', 'usr/bin',
		'usr/sbin', 'usr/libexec', 'usr/lib/polkit-1', 'etc/pam.d', 'etc/polkit-1/rules.d',
		'usr/share/polkit-1/actions'] {
		os.mkdir_all(root + '/' + dir)!
	}
	libraries(sdk + '/lib', root + '/lib')!
	libraries(sdk + '/usr/lib', root + '/usr/lib')!
	libraries(stage + '/usr/lib', root + '/usr/lib')!
	os.cp_all(sdk + '/usr/share/dbus-1', root + '/usr/share/dbus-1', true)!
	if os.is_dir(sdk + '/etc/dbus-1') {
		os.cp_all(sdk + '/etc/dbus-1', root + '/etc/dbus-1', true)!
	}
	os.cp_all(stage + '/usr/share/polkit-1', root + '/usr/share/polkit-1', true)!
	os.cp_all(stage + '/usr/share/dbus-1/system.d', root + '/usr/share/dbus-1/system.d', true)!
	for name in ['dbus-send', 'dbus-uuidgen'] {
		copy_entry(sdk + '/usr/bin/' + name, root + '/usr/bin/' + name)!
	}
	copy_entry(sdk + '/usr/libexec/dbus-daemon-launch-helper', root + '/usr/libexec/dbus-daemon-launch-helper')!
	copy_entry(sdk + '/usr/bin/dbus-daemon', root + '/usr/libexec/vinix-dbus-daemon')!
	copy_entry(bus_wrapper, root + '/usr/bin/dbus-daemon')!
	for name in ['pkcheck', 'pkaction', 'pkexec', 'pkttyagent'] {
		copy_entry(stage + '/usr/bin/' + name, root + '/usr/bin/' + name)!
	}
	for name in ['polkitd', 'polkit-agent-helper-1'] {
		copy_entry(stage + '/usr/lib/polkit-1/' + name, root + '/usr/lib/polkit-1/' + name)!
	}
	os.chmod(root + '/usr/bin/pkexec', 0o4755)!
	os.chmod(root + '/usr/lib/polkit-1/polkit-agent-helper-1', 0o4755)!
	checked(['bsdtar', '-xf', archive, '-C', root, 'usr/sbin/vinix-authd', 'usr/bin/vinix-auth'], output)!
	copy_entry(init, root + '/sbin/init')!
	copy_entry(init, root + '/credentials-probe')!
	os.chmod(root + '/credentials-probe', 0o4755)!
	copy_entry(api, root + '/polkit-session-api')!
	copy_entry(launcher, root + '/usr/lib/polkit-1/vinix-polkit-launch')!
	copy_entry(resolver, root + '/usr/lib/polkit-1/vinix-polkit-session')!
	copy_entry(port + '/org.freedesktop.PolicyKit1.service', root + '/usr/share/dbus-1/system-services/org.freedesktop.PolicyKit1.service')!
	copy_entry(port + '/polkit-1.pam', root + '/etc/pam.d/polkit-1')!
	os.write_file(root + '/etc/passwd', 'root:x:0:0:root:/root:/bin/sh\n' +
		'native-admin:x:1000:1000:Test administrator:/home/native-admin:/bin/sh\n' +
		'native-other:x:1001:1001:Other test user:/home/native-other:/bin/sh\n')!
	os.write_file(root + '/etc/group', 'root:x:0:\nwheel:x:10:native-admin\nnative-admin:x:1000:\nnative-other:x:1001:\n')!
	// Generate the isolated fixture's normal-cost hash on the host. The actual
	// shipped authd still performs password verification inside native Vinix.
	admin_hash := if os.getenv('VINIX_POLKIT_PASSWORD_FIXTURE') == '1' {
		accountcore.hash_password('native-polkit-fixture-only'.bytes(), accountcore.default_cost)!
	} else {
		'*'
	}
	os.write_file(root + '/etc/shadow', 'root:!:0:0:99999:7:::\nnative-admin:' + admin_hash + ':0::::::\nnative-other:*:0::::::\n')!
	os.chmod(root + '/etc/shadow', 0o600)!
	os.chmod(root + '/tmp', 0o1777)!
	os.write_file(root + '/etc/machine-id', '19f7504d63d04746893f819f319fd488\n')!
	os.write_file(root + '/var/lib/dbus/machine-id', '19f7504d63d04746893f819f319fd488\n')!
	policy := '<?xml version="1.0"?><!DOCTYPE policyconfig PUBLIC "-//freedesktop//DTD PolicyKit Policy Configuration 1.0//EN" "http://www.freedesktop.org/standards/PolicyKit/1/policyconfig.dtd">\n' +
		'<policyconfig><action id="org.vinix.fixture.active"><description>Native session fixture</description>' +
		'<message>Native fixture</message><defaults><allow_any>yes</allow_any><allow_inactive>no</allow_inactive>' +
		'<allow_active>yes</allow_active></defaults></action>' +
		'<action id="org.vinix.fixture.authenticate"><description>Native password fixture</description>' +
		'<message>Authenticate isolated fixture</message><defaults><allow_any>no</allow_any>' +
		'<allow_inactive>no</allow_inactive><allow_active>auth_admin_keep</allow_active></defaults></action></policyconfig>\n'
	os.write_file(root + '/usr/share/polkit-1/actions/org.vinix.fixture.policy', policy)!
	image := output + '/image'
	for name in ['vinix', 'limine-bios.sys', 'limine-bios-cd.bin'] {
		os.cp(base + '/' + name, image + '/boot/' + name)!
	}
	os.write_file(image + '/boot/limine.conf', 'timeout: 0\nserial: yes\nverbose: yes\n/Native Polkit authority\n' +
		'    protocol: limine\n    kernel_path: boot():/boot/vinix\n    resolution: 1024x768x32\n' +
		'    kaslr: no\n    module_path: boot():/boot/initramfs.tar.gz\n    cmdline: vinix.disk=live\n')!
	checked(['tar', '--format=ustar', '--owner=0', '--group=0', '-czf',
		image + '/boot/initramfs.tar.gz', '-C', root, '.'], output)!
	checked(['xorriso', '-as', 'mkisofs', '-R', '-r', '-b', 'boot/limine-bios-cd.bin', '-no-emul-boot',
		'-boot-load-size', '4', '-boot-info-table', '-o', output + '/guest.iso', image], output)!
	log := output + '/serial.log'
	limit := if os.getenv('VINIX_POLKIT_PASSWORD_FIXTURE') == '1' { '360s' } else { '120s' }
	checked(['timeout', limit, 'qemu-system-x86_64', '-machine', 'q35', '-vga', 'std', '-cdrom',
		output + '/guest.iso', '-boot', 'd', '-accel', 'kvm', '-cpu', 'host', '-m', '2048', '-smp',
		'2', '-nic', 'none', '-display', 'none', '-monitor',
		'unix:' + output + '/monitor.sock,server=on,wait=off', '-serial', 'file:' + log, '-no-reboot'], output)!
	text := os.read_file(log)!
	if 'VINIX POLKIT AUTHORITY GUEST PASS' !in text.split_into_lines().map(it.trim_space())
		|| text.contains('KERNEL PANIC') || text.contains('VINIX POLKIT AUTHORITY GUEST FAIL') {
		return error('actual Vinix authority qualification failed: ' + log)
	}
	if os.getenv('VINIX_POLKIT_PASSWORD_FIXTURE') == '1'
		&& 'VINIX POLKIT NATIVE PASSWORD PASS' !in text.split_into_lines().map(it.trim_space()) {
		return error('native password qualification did not pass: ' + log)
	}
	println('Actual Vinix system bus and Polkit session authorization passed: ' + log)
}

fn main() {
	boot(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
}
