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

fn reference(root string, probe string, output string, backend string, debugger string) ! {
	if os.exists(output) || os.uname().sysname != 'Linux' || C.getuid() != 0
		|| backend !in ['software', 'opengl'] {
		return error('run on a Linux builder as root with a new output directory and software or opengl backend')
	}
	os.mkdir(output)!
	os.write_file(os.join_path(output, 'backend.txt'), backend + '\n')!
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
	xserver := if backend == 'opengl' { '/usr/bin/Xvfb-glx' } else { '/usr/bin/Xvfb' }
	server.set_args([root, xserver, ':174', '-screen', '0', '1024x768x24', '-nolisten', 'tcp',
		'-noreset', '-ac'])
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
	if backend == 'opengl' {
		os.unsetenv('QT_XCB_GL_INTEGRATION')
		os.unsetenv('QT_QUICK_BACKEND')
		os.setenv('QSG_RHI_BACKEND', 'opengl', true)
		os.setenv('LIBGL_ALWAYS_SOFTWARE', 'true', true)
		os.setenv('LIBGL_DEBUG', 'verbose', true)
		os.setenv('QT_LOGGING_RULES', 'qt.qpa.gl=true;qt.rhi.general=true', true)
		if library_path := os.getenv_opt('VINIX_QT_GL_LIBRARY_PATH') {
			if !os.is_abs_path(library_path) {
				return error('client library path must be absolute')
			}
			os.setenv('LD_LIBRARY_PATH', library_path, true)
			os.write_file(os.join_path(output, 'client-library-path.txt'), library_path + '\n')!
		}
		if driver_path := os.getenv_opt('VINIX_QT_GL_DRIVER_PATH') {
			if !os.is_abs_path(driver_path) { return error('client driver path must be absolute') }
			os.setenv('LIBGL_DRIVERS_PATH', driver_path, true)
			os.write_file(os.join_path(output, 'client-driver-path.txt'), driver_path + '\n')!
		}
		result := os.exec([chroot, '--userspec=65534:65534', root, '/usr/bin/glxinfo', '-B'])
		os.write_file(os.join_path(output, 'glxinfo.log'), result.output)!
		os.write_file(os.join_path(output, 'glxinfo.exit'), result.exit_code.str() + '\n')!
		if result.exit_code != 0 {
			return error('reference GLX query exited ${result.exit_code}; see glxinfo.log')
		}
	} else {
		os.setenv('QT_XCB_GL_INTEGRATION', 'none', true)
		os.setenv('QT_QUICK_BACKEND', 'software', true)
		os.unsetenv('QSG_RHI_BACKEND')
		os.unsetenv('QT_LOGGING_RULES')
	}
	os.setenv('QT_QUICK_CONTROLS_STYLE', 'Basic', true)
	os.setenv('QSG_INFO', '1', true)
	mut program := chroot
	mut app_args := ['--userspec=65534:65534', root, '/usr/bin/dbus-run-session', '--',
		'/usr/lib/qt6/bin/qml', '-platform', 'xcb', '/usr/share/vinix-kde-test/Quick.qml']
	if debugger != '' {
		program = debugger + '/usr/bin/gdb'
		if !os.is_file(program) { return error('missing native GDB: ' + program) }
		os.setenv('LD_LIBRARY_PATH', debugger + '/usr/lib/x86_64-linux-gnu', true)
		mut symbol_dirs := [root + '/lib', root + '/usr/lib', root + '/usr/lib/xorg/modules/dri']
		if library_path := os.getenv_opt('VINIX_QT_GL_LIBRARY_PATH') {
			symbol_dirs.prepend(root + library_path)
		}
		for path in os.walk_ext(root + '/usr/lib/qt6', '.so') {
			directory := os.dir(path)
			if directory !in symbol_dirs { symbol_dirs << directory }
		}
		// Run QML directly so GDB follows its crash rather than the D-Bus daemon.
		app_args = ['--nx', '--nh', '--batch', '--quiet', '--return-child-result', '-iex',
			'set auto-load off', '-iex', 'set debuginfod enabled off', '-ex', 'set pagination off',
			'-ex', 'set confirm off', '-ex', 'set sysroot /', '-ex',
			'set solib-search-path ' + symbol_dirs.join(':'), '-ex', 'unset environment LD_LIBRARY_PATH',
			'-ex', 'handle SIGPIPE nostop noprint pass', '-ex', 'run', '-ex', 'info symbol $pc',
			'-ex', 'thread apply all bt 12', '--args', chroot, '--userspec=65534:65534', root,
			'/usr/lib/qt6/bin/qml', '-platform', 'xcb', '/usr/share/vinix-kde-test/Quick.qml']
		if library_path := os.getenv_opt('VINIX_QT_GL_LIBRARY_PATH') {
			position := app_args.index('unset environment LD_LIBRARY_PATH')
			if position < 0 { return error('missing debugger environment command') }
			app_args[position] = 'set environment LD_LIBRARY_PATH = ' + library_path
		}
	}
	mut app := os.new_process(program)
	if preload := os.getenv_opt('VINIX_QT_GLX_PRELOAD') {
		path := os.real_path(root + preload)
		if !os.is_abs_path(preload) || !path.starts_with(root + '/') || !os.is_file(path) {
			return error('the diagnostic preload must be a regular library inside the guest root')
		}
		position := app_args.index('/usr/bin/dbus-run-session')
		if position < 0 { return error('missing target application launcher') }
		mut wrapped := app_args[..position].clone()
		wrapped << ['/bin/busybox', 'env', 'LD_PRELOAD=' + preload]
		wrapped << app_args[position..]
		app_args = wrapped.clone()
	}
	app.set_args(app_args)
	app.set_redirect_stdio()
	app.run()
	defer {
		stop(mut app)
		os.write_file(os.join_path(output, 'qml.log'), app.stdout_read() + app.stderr_read()) or {}
		app.close()
	}
	if debugger != '' {
		for _ in 0 .. 300 {
			if !app.is_alive() {
				return error('debugged application exited ${app.code}; see qml.log')
			}
			time.sleep(100 * time.millisecond)
		}
		return error('debugged application did not exit within 30 seconds; see qml.log')
	}
	time.sleep(5 * time.second)
	if !app.is_alive() { return error('reference application exited ${app.code}') }
	os.write_file(os.join_path(output, 'processes.txt'), checked(['ps', '-L', '-p', app.pid.str(),
		'--ppid', app.pid.str(), '-o', 'pid,ppid,uid,gid,stat,comm,wchan:32'])!)!
	target_result := '/tmp/linux-reference-paint-' + os.getpid().str() + '.tsv'
	result_path := root + target_result
	if os.exists(result_path) { return error('reference result already exists: ' + result_path) }
	defer { os.rm(result_path) or {} }
	print(checked(['timeout', '15s', chroot, root, '/qt-linux-paint-probe', ':174', 'Vinix Quick',
		target_result])!)
	os.cp(result_path, os.join_path(output, 'paint.tsv'))!
	rows := os.read_lines(result_path)!
	if rows.len < 4 || rows[0] != 'width\theight\tdepth\tcolors'
		|| rows[2] != 'pixel_rgb\tcount' {
		return error('invalid reference pixel report')
	}
	geometry := rows[1].split('\t')
	mut palette := map[u64]int{}
	for row in rows[3..] {
		fields := row.split('\t')
		if fields.len != 2 { return error('invalid reference pixel histogram') }
		palette[fields[0].u64()] = fields[1].int()
	}
	mut bright_pixels := 0
	for color, count in palette {
		if (color >> 16) & 255 >= 192 && (color >> 8) & 255 >= 192 && color & 255 >= 192 {
			bright_pixels += count
		}
	}
	if geometry.len != 4 || geometry[0] != '320' || geometry[1] != '260'
		|| geometry[2] != '24' || palette.len < 20 || palette[0xc83040] < 40000
		|| (palette[0x2040f0] < 1000 && palette[0xf0c020] < 1000)
		|| bright_pixels < 50 {
		return error('reference did not paint the expected background, animation square and text; see paint.tsv')
	}
	println('Linux reference painted the expected Qt Quick scene using ' + backend)
	if input_probe := os.getenv_opt('VINIX_QT_INPUT_PROBE') {
		result := os.exec(['timeout', '15s', chroot, root, input_probe, '--probe-quick-input',
			':174', 'vinix quick'])
		os.write_file(os.join_path(output, 'input.log'), result.output)!
		if result.exit_code != 0 {
			return error('reference input probe exited ${result.exit_code}; see input.log')
		}
		print(result.output)
	}
}

fn main() {
	if os.args.len !in [4, 5, 6] {
		eprintln('usage: linux-reference GUEST_ROOT TARGET_PAINT_PROBE NEW_OUTPUT [software|opengl] [NATIVE_GDB_ROOT]')
		exit(2)
	}
	backend := if os.args.len >= 5 { os.args[4] } else { 'software' }
	debugger := if os.args.len == 6 { os.real_path(os.args[5]) } else { '' }
	reference(os.real_path(os.args[1]), os.real_path(os.args[2]), os.abs_path(os.args[3]), backend, debugger) or {
		eprintln(err)
		exit(1)
	}
}
