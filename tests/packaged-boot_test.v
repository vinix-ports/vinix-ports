import os
import portlib

fn test_packaged_boot_checks_ownership_and_bytes() ! {
	work := portlib.tmp('vinix-boot-test')!
	defer { os.rmdir_all(work) or {} }
	root := os.join_path(work, 'root')
	boot := 'usr/lib/vinix/boot'
	kernel := boot + '/vinix'
	lib := boot + '/limine'
	os.mkdir_all(os.join_path(root, lib))!
	packages := {
		'vinix-kernel': [kernel]
		'limine':       [lib + '/BOOTAA64.EFI', lib + '/limine-uefi-cd.bin']
	}
	versions := {
		'vinix-kernel': '1-1'
		'limine':       '1-1'
	}
	for name, payload in packages {
		for path in payload {
			os.write_file(os.join_path(root, path), path)!
		}
		record := os.join_path(work, 'db/local', name + '-1-1')
		os.mkdir_all(record)!
		os.write_file(os.join_path(record, 'desc'), '%NAME%\n${name}\n\n')!
		os.write_file(os.join_path(record, 'files'), '%FILES%\n${payload.join('\n')}\n\n')!
		archive := os.join_path(work, '${name}-1-1-aarch64.pkg.tar.zst')
		portlib.run(['tar', '--zstd', '-cf', archive, '-C', root, ...payload])!
	}
	portlib.verify_packaged_boot('aarch64', work, root, work, versions)!
	os.write_file(os.join_path(root, kernel), 'changed kernel')!
	portlib.verify_packaged_boot('aarch64', work, root, work, versions) or {
		assert err.msg().contains('differs from its signed package')
		os.write_file(os.join_path(root, kernel), kernel)!
		os.write_file(os.join_path(work, 'db/local/vinix-kernel-1-1/files'), '%FILES%\n\n')!
		portlib.verify_packaged_boot('aarch64', work, root, work, versions) or {
			assert err.msg().contains('not owned by vinix-kernel')
			return
		}
		assert false, 'accepted a kernel without its package owner'
		return
	}
	assert false, 'accepted bytes differing from the signed kernel'
}
