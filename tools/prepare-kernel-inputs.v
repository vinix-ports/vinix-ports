// Reuse qualified kernel ELFs and the unchanged, signed boot updater.
module main

import crypto.sha256
import os

const kernel_revision = '58466625ee39e3fd67884e6ac31950af52b80368'
const previous_revision = '4a38f229b3e7d05e6b2b39238fbf14af0dea7531'
const previous_version = '20261202.3+4a38f229-1'
const signer = '6974FF6FF55D7415FB3115BA98D2F6DA28E4BB9B'
const primary = '43AAC57E329A02F244CCF5183EA5049413CA8DCE'

fn checked(args []string) !string {
	r := os.exec(args)
	if r.exit_code != 0 { return error(args[0] + ': ' + r.output) }
	return r.output
}

fn checksum(path string) !string {
	mut file := os.open(path)!
	defer { file.close() }
	mut hash := sha256.new()
	mut block := []u8{len: 128 * 1024}
	for {
		n := file.read(mut block) or {
			if err is os.Eof { break }
			return err
		}
		hash.write(block[..n])!
	}
	return hash.sum([]u8{}).hex()
}

fn prepare(artifacts string, checkout string, keyring string, output string) ! {
	assert !os.exists(output) && !os.is_link(output) && os.is_file(keyring)
	old_tree := checked(['git', '-C', checkout, 'rev-parse', previous_revision + ':tools/boot-update'])!.trim_space()
	new_tree := checked(['git', '-C', checkout, 'rev-parse', kernel_revision + ':tools/boot-update'])!.trim_space()
	assert old_tree.len == 40 && old_tree == new_tree
	os.mkdir_all(output + '/qualified-kernel')!
	mut receipts := 'architecture\tkernel_source_commit\tkernel_sha256\tupdater_source_commit\tupdater_source_tree\tupdater_sha256\tupdater_package_sha256\n'
	mut manifest := ''
	for arch in ['x86_64', 'aarch64'] {
		kernel_sha := if arch == 'x86_64' {
			'cd7501a519ea0f0266950f624e2838d43c181dfccd02593429536ec466d757ea'
		} else {
			'b7b16c54baea30c3c73bb714023a1a68c489396124847c0d743880f399c8215a'
		}
		package_sha := if arch == 'x86_64' {
			'701ff6203f003112e478f73dc8e003652a163dc19785ce7514176c6acdcb52e6'
		} else {
			'66412611c99a47dd85578e6ed7cf2a4cd84a6220b8ba743d7b137309b78e01a9'
		}
		assert checksum(artifacts + '/' + arch + '/vinix')! == kernel_sha
		folder := output + '/old-packages/' + arch + '/vinix-kernel'
		os.mkdir_all(folder)!
		filename := 'vinix-kernel-' + previous_version + '-' + arch + '.pkg.tar.zst'
		url := 'https://github.com/vinix-ports/vinix-kernel/releases/download/' +
			previous_version.replace('+', '%2B') + '/' + filename.replace('+', '%2B')
		for suffix in ['', '.sig'] {
			checked(['curl', '-fsSL', '--proto', '=https', '--proto-redir', '=https', '--retry',
				'3', '--max-time', '180', '-o', folder + '/' + filename + suffix, url + suffix])!
		}
		assert checksum(folder + '/' + filename)! == package_sha
		os.write_file(folder + '/SHA256SUMS', package_sha + '  ' + filename + '\n')!
		status := checked(['gpgv', '--status-fd', '1', '--keyring', keyring,
			folder + '/' + filename + '.sig', folder + '/' + filename])!
		assert status.split_into_lines().any(it.starts_with('[GNUPG:] VALIDSIG ' + signer + ' ')
			&& it.ends_with(' ' + primary))
		os.write_file(folder + '/gpg-verification.txt', status)!
		os.mkdir_all(folder + '/extract')!
		checked(['bsdtar', '-xf', folder + '/' + filename, '-C', folder + '/extract',
			'usr/libexec/vinix-boot-update'])!
		destination := output + '/qualified-kernel/' + arch
		os.mkdir_all(destination)!
		os.cp(artifacts + '/' + arch + '/vinix', destination + '/vinix')!
		os.cp(folder + '/extract/usr/libexec/vinix-boot-update', destination + '/vinix-boot-update')!
		os.chmod(destination + '/vinix', 0o644)!
		os.chmod(destination + '/vinix-boot-update', 0o755)!
		updater_sha := checksum(destination + '/vinix-boot-update')!
		receipts += [arch, kernel_revision, kernel_sha, previous_revision, old_tree, updater_sha,
			package_sha].join('\t') + '\n'
		for name in ['vinix', 'vinix-boot-update'] {
			manifest += checksum(destination + '/' + name)! + '  ' + arch + '/' + name + '\n'
		}
	}
	os.write_file(output + '/qualified-kernel/PROVENANCE.tsv', receipts)!
	os.write_file(output + '/qualified-kernel/SHA256SUMS', manifest)!
	os.write_file(output + '/qualified-kernel/QUALIFICATION.txt',
		'Kernel source: ' + kernel_revision + '\nBoth architectures compiled and linked.\n' +
			'x86_64: 13 executable-credential cases, 3 descriptor-range cases and full native Polkit/PAM password flow passed.\n' +
			'AArch64: no native guest qualification yet.\n' +
			'Boot updater reused from signed ' + previous_version + '; its complete source tree is unchanged.\n' +
			'Kernel fixtures: https://github.com/vinix-ports/vinix/tree/' + kernel_revision + '/tests/exec-credentials\n' +
			'Password fixture source: vinix-ports/vinix-ports@2d69e16d455a5c1e31b4bdf79c2644667c40c68c\n' +
			'Password evidence complete manifest: e3b79123b3f96c25dad6d0fec168d0fbcb3aac12a904eae8ee45f9ec3ad5b010\n')!
	checked(['tar', '--sort=name', '--mtime=@1796389200', '--owner=0', '--group=0', '--numeric-owner',
		'--zstd', '-cf', output + '/vinix-kernel-build-58466625.tar.zst', '-C', output,
		'qualified-kernel'])!
	println(checksum(output + '/vinix-kernel-build-58466625.tar.zst')! + '  vinix-kernel-build-58466625.tar.zst')
}

fn main() {
	if os.args.len != 5 {
		eprintln('usage: prepare-kernel-inputs KERNEL_ARTIFACTS KERNEL_CHECKOUT PUBLIC_KEYRING NEW_OUTPUT')
		exit(2)
	}
	prepare(os.real_path(os.args[1]), os.real_path(os.args[2]), os.real_path(os.args[3]), os.abs_path(os.args[4])) or {
		eprintln(err)
		exit(1)
	}
}
