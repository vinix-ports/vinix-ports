module main

import os
import time
import x.json2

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
	files := os.walk_ext('build', '')
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	assert libraries.len > 0
	path := libraries.join(':')
	os.mkdir_all('test-runtime')!
	runtime := os.abs_path('test-runtime')
	os.chmod(runtime, 0o700)!
	os.setenv('XDG_RUNTIME_DIR', runtime, true)
	os.setenv('PIPEWIRE_RUNTIME_DIR', runtime, true)
	os.setenv('PIPEWIRE_CONFIG_DIR', os.abs_path('build/src/daemon'), true)
	os.setenv('PIPEWIRE_MODULE_DIR', os.abs_path('build/src/modules'), true)
	os.setenv('SPA_PLUGIN_DIR', os.abs_path('build/spa/plugins'), true)
	for name in ['test-client', 'test-lib', 'test-spa', 'test-pw-utils', 'test-loop'] {
		program := 'build/test/' + name
		assert os.is_executable(program), 'missing actual upstream target test: ' + name
		r := os.exec(['timeout', '180s', 'vinix-run', '--library-path', path, program])
		print(r.output)
		assert r.exit_code == 0 && r.output.contains('status: PASS'), 'upstream target PipeWire tests failed: ' + name
		for status in ['SKIP', 'FAIL', 'TIMEOUT', 'ERROR'] {
			assert !r.output.contains('status: ' + status), 'upstream tests failed or skipped: ' + name
		}
	}
	mut daemon := os.new_process('vinix-run')
	daemon.set_args(['--library-path', path, 'build/src/daemon/pipewire'])
	daemon.run()
	defer { stop(mut daemon) }
	started := time.sys_mono_now()
	for !os.exists(runtime + '/pipewire-0') && time.sys_mono_now() - started < u64(30 * time.second) {
		assert daemon.is_alive(), 'actual PipeWire server exited before creating its socket'
		time.sleep(100 * time.millisecond)
	}
	assert daemon.is_alive() && os.exists(runtime + '/pipewire-0'), 'server did not become ready'
	graph := os.exec(['timeout', '30s', 'vinix-run', '--library-path', path, 'build/src/tools/pw-dump'])
	print(graph.output)
	assert graph.exit_code == 0
	objects := json2.decode[[]json2.Any](graph.output)!
	cores := objects.filter(it.as_map()['type']!.str() == 'PipeWire:Interface:Core')
	assert cores.len == 1, 'real client did not receive exactly one actual server Core'
	info := cores[0].as_map()['info']!.as_map()
	assert info['version']!.str() == '1.6.12'
	factories := objects.filter(it.as_map()['type']!.str() == 'PipeWire:Interface:Factory')
	assert factories.len > 0, 'real server modules did not expose graph factories'
	println('PASS target upstream tests and actual PipeWire server/client graph round trip; native Vinix audio, capture devices and session integration remain to be qualified')
}
