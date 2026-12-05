// Start the real mandatory Activities provider before Plasma loads its shell.
module main

import os
import time

fn session_bus_call(destination string, path string, method string, args []string) !string {
	result := os.exec(['/usr/bin/dbus-send', '--session', '--print-reply', '--reply-timeout=2000',
		'--dest=' + destination, path, method, ...args])
	if result.exit_code != 0 { return error(result.output.trim_space()) }
	return result.output
}

fn activities_ready() ! {
	// NameHasOwner does not trigger a competing activation while our child
	// is still initializing. Then require an actual method reply as well.
	owner := session_bus_call('org.freedesktop.DBus', '/org/freedesktop/DBus',
		'org.freedesktop.DBus.NameHasOwner', ['string:org.kde.ActivityManager'])!
	if !owner.contains('boolean true') { return error('Activities has not acquired its bus name') }
	reply := session_bus_call('org.kde.ActivityManager', '/ActivityManager/Activities',
		'org.kde.ActivityManager.Activities.ListActivities', [])!
	if !reply.contains('array [') { return error('Activities returned an unexpected list reply') }
}

fn bus_session() !int {
	runtime_directory()!
	require(os.getenv('DBUS_SESSION_BUS_ADDRESS').starts_with('unix:'),
		'the desktop child requires its private local session bus')!
	require(os.is_executable('/usr/libexec/kactivitymanagerd'), 'missing Activities daemon')!
	for signal in [C.SIGTERM, C.SIGINT, C.SIGHUP] { C.signal(signal, stop_signal) }
	mut activities := os.new_process('/usr/libexec/kactivitymanagerd')
	activities.run()
	defer { stop(mut activities) }
	mut ready := false
	mut last_error := ''
	// Bound the whole startup wait with the monotonic clock, as well as each
	// individual D-Bus query. Failure returns to the account manager.
	started := time.sys_mono_now()
	for time.sys_mono_now() - started < u64(120 * time.second) {
		require(stopped() == 0, 'Activities startup was interrupted')!
		activities_ready() or {
			last_error = err.msg()
			require(activities.is_alive(), 'Activities exited during startup: ' + last_error)!
			time.sleep(250 * time.millisecond)
			continue
		}
		ready = true
		break
	}
	require(ready, 'Activities did not become ready: ' + last_error)!
	println('vinix-plasma-session: real Activities daemon and list method are ready')
	mut plasma := os.new_process('/usr/bin/startplasma-x11')
	plasma.run()
	defer { stop(mut plasma) }
	for plasma.is_alive() && stopped() == 0 { time.sleep(250 * time.millisecond) }
	if stopped() != 0 { return 128 + int(stopped()) }
	plasma.wait()
	return plasma.code
}
