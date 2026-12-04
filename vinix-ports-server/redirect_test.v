module main

import os

fn package_fixture(name string, arch string) Package {
	filename := '${name}-6.7.6-2-${arch}.pkg.tar.zst'
	url := 'https://github.com/vinix-ports/${name}/releases/download/6.7.6-2/${filename}'
	return Package{name, '6.7.6-2', arch, 'fixture', filename, url, url + '.sig'}
}

fn test_cached_database_urls_survive_new_feed() {
	root := os.join_path(os.temp_dir(), 'vinix-feed-rollover-${os.getpid()}')
	os.mkdir_all(root)!
	defer { os.rmdir_all(root) or {} }
	for arch in architectures {
		os.mkdir(os.join_path(root, arch))!
		for filename in index_files {
			os.write_file(os.join_path(root, arch, filename), 'fixture')!
		}
	}
	packages := [package_fixture('kglobalacceld', 'x86_64'),
		package_fixture('kglobalacceld', 'aarch64'), package_fixture('font-test', 'any'),
		package_fixture('font-test-extra', 'any')]
	app := new_feed(root, packages)!
	for arch in architectures {
		for suffix in ['', '.sig'] {
			old := 'kglobalacceld-6.7.6-1-${arch}.pkg.tar.zst${suffix}'
			assert app.package_url(arch, old)? == 'https://github.com/vinix-ports/kglobalacceld/releases/download/6.7.6-1/${old}'
			assert app.package_url(arch, 'font-test-extra-1.0+git-1-any.pkg.tar.zst${suffix}')? ==
				'https://github.com/vinix-ports/font-test-extra/releases/download/1.0%2Bgit-1/font-test-extra-1.0%2Bgit-1-any.pkg.tar.zst${suffix}'
		}
	}
	for pkg in packages {
		arch := if pkg.arch == 'any' { 'x86_64' } else { pkg.arch }
		assert app.package_url(arch, pkg.filename)? == pkg.url
		assert app.package_url(arch, pkg.filename + '.sig')? == pkg.signature
	}
	for filename in ['unknown-1-x86_64.pkg.tar.zst', 'kglobalacceld-6.7.6-1-aarch64.pkg.tar.zst',
		'kglobalacceld-../x-x86_64.pkg.tar.zst', 'kglobalacceld-%2f-x86_64.pkg.tar.zst',
		'kglobalacceld-1?x-x86_64.pkg.tar.zst', 'kglobalacceld-1#x-x86_64.pkg.tar.zst',
		'kglobalacceld--x86_64.pkg.tar.zst', 'kglobalacceld-1-x86_64.pkg.tar.zst.sig.sig'] {
		if _ := app.package_url('x86_64', filename) {
			assert false, filename
		}
	}
	if _ := app.package_url('riscv64', packages[0].filename) {
		assert false
	}
}

fn test_reject_untrusted_release_repository() {
	pkg := package_fixture('kglobalacceld', 'x86_64')
	for url in [pkg.url.replace('github.com', 'example.com'),
		pkg.url.replace('vinix-ports/', 'other/'), pkg.url.replace('6.7.6-2/', '../'),
		pkg.url + '?extra', pkg.url.replace('kglobalacceld/releases', 'bad%2frepo/releases')] {
		bad := Package{ ...pkg, url: url, signature: url + '.sig' }
		package_repository(bad) or { continue }
		assert false, url
	}
}
