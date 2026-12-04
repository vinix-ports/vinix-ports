module main

import json2
import os
import time

struct PublishedPackage {
	name      string
	version   string
	arch      string
	filename  string
	url       string
	signature string
}

fn request(base string, route string) !string {
	result := os.exec(['curl', '--silent', '--show-error', '--path-as-is', '--max-time', '2', '--output',
		'/dev/null', '--write-out', '%{http_code}\t%{redirect_url}', base + route])
	if result.exit_code != 0 { return error(result.output) }
	return result.output
}

fn main() {
	assert os.args.len == 5, 'usage: feed-rollover SERVER EXISTING_FEED NEW_EXTERNAL_RESULTS PORT'
	binary := os.real_path(os.args[1])
	root := os.real_path(os.args[2])
	results := os.abs_path(os.args[3])
	port := os.args[4]
	assert port.bytes().all(it.is_digit()) && port.int() > 0 && port.int() < 65536
	assert !os.exists(results) && !results.starts_with(os.real_path(os.getwd()) + '/')
	os.mkdir_all(results)!
	packages := json2.decode[[]PublishedPackage](os.read_file(root + '/packages.json')!)!
	selected := packages.filter(it.name == 'kglobalacceld')
	assert selected.len == 2 && selected.all(it.version == '6.7.6-2')
	mut server := os.new_process(binary)
	server.set_args(['serve', root, port])
	server.set_redirect_stdio()
	server.run()
	defer {
		server.signal_term()
		server.wait()
		os.write_file(results + '/server-stdout.log', server.stdout_slurp()) or {}
		os.write_file(results + '/server-stderr.log', server.stderr_slurp()) or {}
		server.close()
	}
	base := 'http://127.0.0.1:' + port
	mut ready := false
	for _ in 0 .. 40 {
		if !server.is_alive() { break }
		response := request(base, '/') or {
			time.sleep(100 * time.millisecond)
			continue
		}
		if response == '200\t' {
			ready = true
			break
		}
		time.sleep(100 * time.millisecond)
	}
	assert ready, 'candidate feed server did not become ready'
	mut records := []string{}
	for pkg in selected {
		for suffix in ['', '.sig'] {
			current_route := '/${pkg.arch}/${pkg.filename}${suffix}'
			current_expected := if suffix == '' { pkg.url } else { pkg.signature }
			current := request(base, current_route)!
			assert current == '302\t' + current_expected, current
			records << current_route + '\t' + current
			old_route := current_route.replace('6.7.6-2', '6.7.6-1')
			old := request(base, old_route)!
			assert old == '302\t' + current_expected.replace('6.7.6-2', '6.7.6-1'), old
			records << old_route + '\t' + old
		}
		for file in ['vinix.db', 'vinix.db.sig', 'vinix.files', 'vinix.files.sig'] {
			output := results + '/${pkg.arch}-${file}'
			response := os.exec(['curl', '-fsS', '--max-time', '10', '--output', output,
				'${base}/${pkg.arch}/${file}'])
			assert response.exit_code == 0, response.output
			assert os.read_bytes(output)! == os.read_bytes(root + '/${pkg.arch}/${file}')!
		}
	}
	for route in ['/riscv64/kglobalacceld-6.7.6-1-x86_64.pkg.tar.zst',
		'/x86_64/unknown-1-x86_64.pkg.tar.zst', '/x86_64/kglobalacceld-6.7.6-1-aarch64.pkg.tar.zst',
		'/x86_64/kglobalacceld-%2f-x86_64.pkg.tar.zst', '/x86_64/kglobalacceld--x86_64.pkg.tar.zst'] {
		response := request(base, route)!
		assert response == '404\t', route + '\t' + response
		records << route + '\t' + response
	}
	os.write_file(results + '/requests.tsv', records.join('\n') + '\n')!
	println('Actual HTTP: current and cached old package/signature redirects, eight unchanged signed index files and rejected invalid requests PASS')
}
