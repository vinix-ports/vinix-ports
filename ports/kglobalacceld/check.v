module main

import os
import time

fn checked(args []string) string {
	r := os.exec(args)
	assert r.exit_code == 0, args.str() + '\n' + r.output
	return r.output
}

fn dbus(method string, args []string) string {
	return checked(['timeout', '15s', 'dbus-send', '--session', '--print-reply', '--type=method_call',
		'--dest=org.freedesktop.DBus', '/org/freedesktop/DBus', 'org.freedesktop.DBus.' + method,
		...args])
}

fn main() {
	if os.args[1..] == ['--activate'] {
		// Only the host checker is a bridge. The activated daemon and its X11
		// backend are the real target build, loaded against the installed SDK.
		os.execvp('vinix-run', ['--library-path', os.abs_path('build/bin'),
			os.abs_path('build/bin/kglobalacceld')])!
		return
	}
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root) && os.getenv('DISPLAY') != ''
	service := os.read_file('org.kde.kglobalaccel.service')!
	assert service == '[D-BUS Service]\nName=org.kde.kglobalaccel\nExec=/usr/lib/libexec/kglobalacceld\n'
	assert !os.exists('activation')
	os.mkdir_all('activation/services')!
	directory := os.abs_path('activation')
	assert !directory.contains_any(' \t\r\n<&"'), 'fixture requires an XML-safe private path'
	bridge := os.executable()
	assert !bridge.contains_any(' \t\r\n"\\')
	os.write_file(directory + '/services/org.kde.kglobalaccel.service',
		service.replace('Exec=/usr/lib/libexec/kglobalacceld', 'Exec=' + bridge + ' --activate'))!
	os.write_file(directory + '/bus.conf', '<busconfig><type>session</type><listen>unix:path=' +
		directory + '/bus</listen><servicedir>' + directory + '/services</servicedir>' +
		'<policy context="default"><allow send_destination="*"/><allow receive_sender="*"/>' +
		'<allow own="*"/></policy></busconfig>\n')!
	os.setenv('HOME', directory + '/home', true)
	os.mkdir_all(directory + '/home')!
	os.setenv('XDG_CONFIG_HOME', directory + '/config', true)
	os.setenv('XDG_CACHE_HOME', directory + '/cache', true)
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	os.setenv('QT_QPA_PLATFORM', 'xcb', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	os.setenv('DBUS_SESSION_BUS_ADDRESS', 'unix:path=' + directory + '/bus', true)
	mut bus := os.new_process('dbus-daemon')
	bus.set_args(['--nofork', '--config-file=' + directory + '/bus.conf'])
	bus.set_redirect_stdio()
	bus.run()
	defer {
		if bus.is_alive() { bus.signal_term() }
		bus.wait()
		print(bus.stdout_read() + bus.stderr_read())
		bus.close()
	}
	for _ in 0 .. 100 {
		if os.exists(directory + '/bus') { break }
		time.sleep(20 * time.millisecond)
	}
	assert os.exists(directory + '/bus') && bus.is_alive(), 'private session bus did not start'
	assert dbus('NameHasOwner', ['string:org.kde.kglobalaccel']).contains('boolean false')
	activation := dbus('StartServiceByName', ['string:org.kde.kglobalaccel', 'uint32:0'])
	assert activation.contains('uint32 1'), 'daemon was not automatically activated'
	pid_reply := dbus('GetConnectionUnixProcessID', ['string:org.kde.kglobalaccel'])
	pid_fields := pid_reply.split_into_lines().filter(it.trim_space().starts_with('uint32 '))
	assert pid_fields.len == 1
	pid := pid_fields[0].fields().last()
	assert pid.bytes().all(it.is_digit()) && pid.int() > 1
	defer { os.exec(['kill', '-TERM', pid]) }
	assert dbus('NameHasOwner', ['string:org.kde.kglobalaccel']).contains('boolean true')
	api := checked(['timeout', '15s', 'dbus-send', '--session', '--print-reply', '--type=method_call',
		'--dest=org.kde.kglobalaccel', '/kglobalaccel', 'org.freedesktop.DBus.Introspectable.Introspect'])
	assert api.contains('org.kde.KGlobalAccel') && api.contains('setShortcut'), 'activated target daemon did not export its shortcut API'
	println('Real target X11 daemon automatic D-Bus activation and shortcut API PASS; native Vinix hotkeys remain to be qualified')
}
