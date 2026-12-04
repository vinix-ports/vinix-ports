module main

import os

fn native(args []string) !string {
	mut command := ['env']
	for key in ['CC', 'CXX', 'CFLAGS', 'CXXFLAGS', 'CPPFLAGS', 'LDFLAGS', 'CPATH', 'C_INCLUDE_PATH',
		'CPLUS_INCLUDE_PATH', 'LIBRARY_PATH', 'LD_LIBRARY_PATH', 'MAKEFLAGS', 'MFLAGS'] {
		command << ['-u', key]
	}
	command << args
	r := os.exec(command)
	if r.exit_code != 0 { return error(args[0] + ': ' + r.output) }
	return r.output
}

fn main() {
	assert os.args.len == 2 && os.args[1] in ['build', 'check']
	if os.args[1] == 'build' {
		assert os.read_file('version')!.trim_space() == '2026f'
		// zic and zdump are build-host tools. Only their generated data is shipped.
		print(native(['make', '-j2', 'cc=/usr/bin/cc', 'CFLAGS=-O2 -DHAVE_STDINT_H=1', 'LDFLAGS=',
			'zic', 'zdump', 'tzdata.zi'])!)
		os.mkdir_all('zoneinfo')!
		print(native(['./zic', '-b', 'fat', '-d', os.abs_path('zoneinfo'), 'africa', 'antarctica',
			'asia', 'australasia', 'europe', 'northamerica', 'southamerica', 'etcetera', 'backward',
			'factory'])!)
		for name in ['iso3166.tab', 'zone1970.tab', 'zone.tab', 'leap-seconds.list', 'tzdata.zi'] {
			os.cp(name, 'zoneinfo/' + name)!
		}
		os.write_file('zoneinfo/+VERSION', '2026f\n')!
		return
	}
	for name in ['UTC', 'Etc/UTC', 'America/New_York', 'Europe/London', 'Asia/Kathmandu',
		'Australia/Sydney'] {
		data := os.read_bytes('zoneinfo/' + name)!
		assert data.len >= 44 && data[..4].bytestr() == 'TZif', 'missing TZif data: ' + name
	}
	for pair in [['America/New_York', '-18000', '-14400'], ['Australia/Sydney', '36000', '39600']] {
		output := native(['./zdump', '-v', '-c', '2027,2028', os.abs_path('zoneinfo/' + pair[0])])!
		assert output.contains('2027') && output.contains('gmtoff=' + pair[1])
		assert output.contains('gmtoff=' + pair[2]), 'missing seasonal transition: ' + pair[0]
		print(output)
	}
	assert os.read_file('zoneinfo/tzdata.zi')!.contains('# version 2026f')
	assert !os.exists('zoneinfo/localtime'), 'package must not override the selected local timezone'
	println('IANA 2026f: TZif zones, aliases, metadata and northern/southern 2027 seasonal transitions passed')
}
