// Compare the packaged Qt Quick scene on Linux, using the guest's Xvfb,
// libraries and fonts. This is diagnostic evidence, not a Vinix graphics test.
module main

import os
import time

fn checked(args []string) !string {
	result := os.exec(args)
	if result.exit_code != 0 {
		return error('${args[0]} exited ${result.exit_code}: ${result.output}')
	}
	return result.output
}

fn stop(mut process os.Process) {
	if process.is_alive() { process.signal_term() }
	for _ in 0 .. 50 {
		if !process.is_alive() { break }
		time.sleep(100 * time.millisecond)
	}
	if process.is_alive() { process.signal_kill() }
	process.wait()
}

fn reference(root string, probe string, output string) ! {
	if os.exists(output) || os.uname().sysname != 'Linux' || C.getuid() != 0 {
		return error('run on a Linux builder as root with a new output directory')
	}
	os.mkdir(output)!
	mut nodes := []string{}
	defer {
		for path in nodes { os.rm(path) or {} }
	}
	for name, minor in {
		'null':    3
		'zero':    5
		'random':  8
		'urandom': 9
	} {
		path := os.join_path(root, 'dev', name)
		if os.exists(path) { continue }
		checked(['mknod', '-m', '666', path, 'c', '1', minor.str()])!
		nodes << path
	}
	for path in ['tmp/.X11-unix', 'dev/shm'] {
		os.mkdir_all(os.join_path(root, path))!
		os.chmod(os.join_path(root, path), 0o1777)!
	}
	for path in ['tmp/qt-linux-home', 'tmp/qt-linux-runtime'] {
		os.mkdir_all(os.join_path(root, path))!
		os.chown(os.join_path(root, path), 65534, 65534)!
		os.chmod(os.join_path(root, path), 0o700)!
	}
	target_probe := os.join_path(root, 'qt-linux-paint-probe')
	if os.exists(target_probe) { return error('probe already exists') }
	os.cp(probe, target_probe)!
	os.chmod(target_probe, 0o755)!
	defer { os.rm(target_probe) or {} }
	chroot := os.find_abs_path_of_executable('chroot')!
	mut server := os.new_process(chroot)
	server.set_args([root, '/usr/bin/Xvfb', ':174', '-screen', '0', '1024x768x24', '-nolisten',
		'tcp', '-noreset', '-ac'])
	server.set_redirect_stdio()
	server.run()
	defer {
		stop(mut server)
		os.write_file(os.join_path(output, 'xvfb.log'), server.stdout_read() + server.stderr_read()) or {}
		server.close()
	}
	for _ in 0 .. 50 {
		if !server.is_alive() { return error('reference Xvfb exited') }
		if os.exists(os.join_path(root, 'tmp/.X11-unix/X174')) { break }
		time.sleep(100 * time.millisecond)
	}
	os.setenv('DISPLAY', ':174', true)
	os.setenv('HOME', '/tmp/qt-linux-home', true)
	os.setenv('XDG_CACHE_HOME', '/tmp/qt-linux-home/.cache', true)
	os.setenv('XDG_RUNTIME_DIR', '/tmp/qt-linux-runtime', true)
	os.setenv('QT_QPA_PLATFORM', 'xcb', true)
	os.setenv('QT_XCB_GL_INTEGRATION', 'none', true)
	os.setenv('QT_QUICK_BACKEND', 'software', true)
	os.setenv('QT_QUICK_CONTROLS_STYLE', 'Basic', true)
	os.setenv('QSG_INFO', '1', true)
	mut app := os.new_process(chroot)
	app.set_args(['--userspec=65534:65534', root, '/usr/bin/dbus-run-session', '--',
		'/usr/lib/qt6/bin/qml', '-platform', 'xcb', '/usr/share/vinix-kde-test/Quick.qml'])
	app.set_redirect_stdio()
	app.run()
	defer {
		stop(mut app)
		os.write_file(os.join_path(output, 'qml.log'), app.stdout_read() + app.stderr_read()) or {}
		app.close()
	}
	time.sleep(5 * time.second)
	if !app.is_alive() { return error('reference application exited ${app.code}') }
	os.write_file(os.join_path(output, 'processes.txt'), checked(['ps', '-L', '-p', app.pid.str(),
		'--ppid', app.pid.str(), '-o', 'pid,ppid,uid,gid,stat,comm,wchan:32'])!)!
	print(checked(['timeout', '15s', chroot, root, '/qt-linux-paint-probe', ':174', 'Vinix Quick',
		'/tmp/linux-reference-paint.tsv'])!)
	os.cp(os.join_path(root, 'tmp/linux-reference-paint.tsv'), os.join_path(output, 'paint.tsv'))!
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: linux-reference GUEST_ROOT TARGET_PAINT_PROBE NEW_OUTPUT')
		exit(2)
	}
	reference(os.real_path(os.args[1]), os.real_path(os.args[2]), os.abs_path(os.args[3])) or {
		eprintln(err)
		exit(1)
	}
}
