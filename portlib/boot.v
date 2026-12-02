module portlib

import os

pub fn verify_packaged_boot(arch string, client string, root string, repo string, index map[string]string) ! {
	mut limine := ['BOOTAA64.EFI', 'limine-uefi-cd.bin']
	if arch == 'x86_64' {
		limine = ['BOOTX64.EFI', 'limine-uefi-cd.bin', 'limine-bios-cd.bin', 'limine-bios.sys',
			'limine.c', 'limine-bios-hdd.h']
	}
	members := {
		'vinix-kernel': ['usr/lib/vinix/boot/vinix']
		'limine':       limine.map('usr/lib/vinix/boot/limine/' + it)
	}
	owners := package_owners(client)!
	for package, paths in members {
		version := index[package] or { return error('${package} is missing from the signed feed') }
		archive := open_archive(os.join_path(repo, '${package}-${version}-${arch}.pkg.tar.zst'))!
		defer { archive.close() }
		mut checked := map[string]bool{}
		for {
			entry, found := archive.next()!
			if !found { break }
			path := entry.name.trim_string_left('./')
			if path !in paths { continue }
			require(path !in checked && entry.regular(), 'invalid boot package entry: ${path}')!
			require(owners[path] == package, '${path} is not owned by ${package}')!
			reject_symlink(root, path)!
			installed := os.join_path(root, path)
			require(os.is_file(installed) && sha(installed)! == archive.digest()!,
				'installed boot file differs from its signed package: ${path}')!
			checked[path] = true
		}
		require(checked.len == paths.len, 'incomplete boot package: ${package}')!
	}
}
