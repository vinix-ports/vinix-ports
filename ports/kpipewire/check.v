module main

import os
import time

fn stop(mut child os.Process) {
	if child.is_alive() { child.signal_term() }
	for _ in 0 .. 30 {
		if !child.is_alive() { break }
		time.sleep(100 * time.millisecond)
	}
	if child.is_alive() { child.signal_kill() }
	child.wait()
	child.close()
}

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root)
	os.mkdir_all('test-runtime')!
	runtime := os.abs_path('test-runtime')
	os.chmod(runtime, 0o700)!
	os.setenv('XDG_RUNTIME_DIR', runtime, true)
	os.setenv('PIPEWIRE_RUNTIME_DIR', runtime, true)
	os.setenv('PIPEWIRE_CONFIG_DIR', root + '/usr/share/pipewire', true)
	os.setenv('PIPEWIRE_MODULE_DIR', root + '/usr/lib/pipewire-0.3', true)
	os.setenv('SPA_PLUGIN_DIR', root + '/usr/lib/spa-0.2', true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_QUICK_BACKEND', 'software', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	mut daemon := os.new_process('vinix-run')
	daemon.set_args([root + '/usr/bin/pipewire'])
	daemon.run()
	defer { stop(mut daemon) }
	started := time.sys_mono_now()
	for !os.exists(runtime + '/pipewire-0') && time.sys_mono_now() - started < u64(30 * time.second) {
		assert daemon.is_alive(), 'actual installed PipeWire server exited during startup'
		time.sleep(100 * time.millisecond)
	}
	assert daemon.is_alive() && os.exists(runtime + '/pipewire-0')
	files := os.walk_ext('build', '')
	programs := files.filter(os.base(it) == 'TestEncoder' && os.is_executable(it))
	assert programs.len == 1
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	r := os.exec(['timeout', '120s', 'vinix-run', '--library-path', libraries.join(':'), programs[0],
		'testEncoder:gif'])
	print(r.output)
	assert r.exit_code == 0 && r.output.contains('PASS   :') && r.output.contains('TestEncoder::testEncoder(gif)')
	assert !r.output.contains('SKIP   :'), 'actual upstream GIF encoder initialization was skipped'
	println('PASS target upstream GIF encoder initialization with the real PipeWire server; other codecs, actual capture, native GPU paths and session integration remain unqualified')
}
