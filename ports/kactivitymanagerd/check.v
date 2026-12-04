module main

import os
import time

fn call_at(path string, method string, args []string) !string {
	r := os.exec(['timeout', '5s', 'vinix-run', os.getenv('VPAC_MAKEPKG_ROOT') + '/usr/bin/dbus-send',
		'--session', '--print-reply', '--reply-timeout=1000', '--dest=org.kde.ActivityManager',
		path, method, ...args])
	if r.exit_code != 0 { return error(r.output) }
	return r.output
}

fn activity(method string, args []string) !string {
	return call_at('/ActivityManager/Activities', 'org.kde.ActivityManager.Activities.' + method, args)
}

fn string_reply(text string) !string {
	for line in text.split_into_lines() {
		value := line.trim_space()
		if value.starts_with('string "') && value.ends_with('"') {
			return value[8..value.len - 1]
		}
	}
	return error('missing string in the actual activity-manager reply: ' + text)
}

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.getenv('DBUS_SESSION_BUS_ADDRESS') != '', 'requires an isolated session bus'
	for name in ['config', 'cache', 'data', 'runtime'] { os.mkdir_all('test-home/' + name)! }
	os.chmod('test-home/runtime', 0o700)!
	for pair in [['HOME', ''], ['XDG_CONFIG_HOME', '/config'], ['XDG_CACHE_HOME', '/cache'],
		['XDG_DATA_HOME', '/data'], ['XDG_RUNTIME_DIR', '/runtime']] {
		os.setenv(pair[0], os.abs_path('test-home') + pair[1], true)
	}
	os.setenv('XDG_DATA_DIRS', root + '/usr/share', true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	os.setenv('QT_PLUGIN_PATH', os.abs_path('build/bin') + ':' + root + '/usr/lib/qt6/plugins', true)
	files := os.walk_ext('build', '').filter(os.is_file(it))
	matches := files.filter(os.base(it) == 'kactivitymanagerd')
	assert matches.len == 1, 'expected the actual upstream daemon'
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	mut service := os.new_process(os.find_abs_path_of_executable('vinix-run')!)
	service.set_args(['--library-path', libraries.join(':'), os.abs_path(matches[0])])
	service.run()
	defer {
		if service.is_alive() { service.signal_term() }
		for _ in 0 .. 20 {
			if !service.is_alive() { break }
			time.sleep(100 * time.millisecond)
		}
		if service.is_alive() { service.signal_kill() }
		service.wait()
		service.close()
	}
	mut ready := false
	for _ in 0 .. 30 {
		assert service.is_alive(), 'activity manager exited during startup'
		activity('ListActivities', []) or {
			time.sleep(100 * time.millisecond)
			continue
		}
		ready = true
		break
	}
	assert ready, 'activity manager did not register its real D-Bus service'
	baseline := string_reply(activity('AddActivity', ['string:Vinix packaging baseline'])!)!
	name := 'Vinix packaging activity'
	id := string_reply(activity('AddActivity', ['string:' + name])!)!
	assert id.len > 20 && id.contains('-')
	assert activity('ListActivities', [])!.contains(id)
	assert string_reply(activity('ActivityName', ['string:' + id])!)! == name
	assert activity('SetCurrentActivity', ['string:' + id])!.contains('boolean true')
	assert string_reply(activity('CurrentActivity', [])!)! == id
	stats := call_at('/ActivityManager/Resources/Scoring',
		'org.freedesktop.DBus.Introspectable.Introspect', [])!
	assert stats.contains('org.kde.ActivityManager.ResourcesScoring'), 'the real SQLite resource-scoring plugin did not register'
	assert activity('SetCurrentActivity', ['string:' + baseline])!.contains('boolean true')
	activity('RemoveActivity', ['string:' + id])!
	mut removed := false
	for _ in 0 .. 30 {
		if !activity('ListActivities', [])!.contains(id) {
			removed = true
			break
		}
		time.sleep(100 * time.millisecond)
	}
	assert removed, 'activity removal did not complete'
	println('Real activity daemon: create, list, name, activate, current, SQLite plugin registration and remove passed; native Vinix session remains unqualified')
}
