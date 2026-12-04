// Compare signed GitHub release assets with original checked build archives.
module main

import json2
import os
import portlib
import crypto.sha256

struct Asset {
	name   string
	digest string
	state  string
}

struct Release {
	draft    bool
	tag_name string
	body     string
	assets   []Asset
}

fn archive_command(host string, args []string) !string {
	if host == '' { return portlib.command(args) }
	// SSH passes its command through the remote shell, even with separate argv.
	command := args.map("'" + it.replace("'", "'\\''") + "'").join(' ')
	return portlib.command(['ssh', '-n', '--', host, command])
}

fn verify(name string, version string, raw string, ring string, work string, host string, root string) ! {
	if host != '' {
		portlib.require(!host.starts_with('-') && host.bytes().all(it.is_alnum()
			|| it in [`@`, `.`, `_`, `-`]) && os.is_abs_path(raw)
			&& !raw.contains('..') && raw.bytes().all(it.is_alnum()
			|| it in [`/`, `.`, `_`, `-`]), 'unsafe remote archive location')!
	}
	portlib.require(portlib.basename_ok(name) && portlib.basename_ok(version)
		&& !os.exists(work), 'requires a package, version and a new external evidence directory')!
	recipe := os.join_path(root, 'ports', name, 'PKGBUILD.vile')
	recipe_hash := portlib.sha(recipe)!
	repo := 'vinix-ports/' + name
	metadata := portlib.command(['gh', 'release', 'view', version, '--repo', repo, '--json',
		'isDraft,tagName,assets,body', '--jq',
		'{draft:.isDraft,tag_name:.tagName,assets:.assets,body:.body}'])!
	release := json2.decode[Release](metadata)!
	shared := release.assets.any(it.name == '${name}-${version}-any.pkg.tar.zst')
	arches := if shared { ['any'] } else { ['x86_64', 'aarch64'] }
	portlib.require(release.tag_name == version && release.assets.len == arches.len * 2,
		'unexpected release tag or asset count')!
	origins := release.body.split_into_lines().filter(it.starts_with('Ports commit: '))
	portlib.require(origins.len == 1, 'release must identify its ports source revision')!
	revision := origins[0].all_after('Ports commit: ').trim_space()
	portlib.require(revision.len == 40 && revision.bytes().all((it >= `0` && it <= `9`)
		|| (it >= `a` && it <= `f`)), 'invalid ports source revision')!
	original_recipe := portlib.command(['git', '-C', root, 'show',
		revision + ':ports/' + name + '/PKGBUILD.vile'])!
	portlib.require(sha256.hexhash(original_recipe) == recipe_hash,
		'release source revision does not match the current recipe')!
	os.mkdir_all(work)!
	os.write_file(work + '/release.json', metadata)!
	os.write_file(work + '/raw-source.txt', if host == '' {
		raw + '\n'
	} else {
		host + ':' + raw + '\n'
	})!
	mut receipts := []string{}
	for arch in arches {
		filename := '${name}-${version}-${arch}.pkg.tar.zst'
		original := os.join_path(raw, arch, name, filename)
		digest := archive_command(host, ['sha256sum', original])!.all_before(' ')
		receipt := archive_command(host, ['cat', os.join_path(raw, arch, name, 'SHA256SUMS')])!.trim_space()
		portlib.require(receipt == digest + '  ' + filename, 'build archive checksum mismatch: ' + filename)!
		// Stop after the selected header. Large compiler archives remain on the
		// builder and need not be fully decompressed twice for these two records.
		pkg := portlib.metadata(archive_command(host, ['tar', '--occurrence', '--zstd', '-xOf',
			original, '.PKGINFO'])!)
		info := portlib.metadata(archive_command(host, ['tar', '--occurrence', '--zstd', '-xOf',
			original, '.BUILDINFO'])!)
		portlib.require(pkg['pkgname'] == [name] && pkg['pkgver'] == [version]
			&& pkg['arch'] == [arch] && pkg['packager'] == ['diviocity <diviocity@vlang.io>']
			&& info['pkgbuild_sha256sum'] == [recipe_hash], 'package metadata or recipe mismatch: ' + filename)!
		assets := release.assets.filter(it.name == filename)
		signatures := release.assets.filter(it.name == filename + '.sig')
		portlib.require(assets.len == 1 && signatures.len == 1 && assets[0].state == 'uploaded'
			&& signatures[0].state == 'uploaded' && assets[0].digest == 'sha256:' + digest,
			'release archive differs from the original build: ' + filename)!
		portlib.command(['gh', 'release', 'download', version, '--repo', repo, '--pattern',
			filename + '.sig', '--dir', work])!
		signature := os.join_path(work, filename + '.sig')
		portlib.require(signatures[0].digest == 'sha256:' + portlib.sha(signature)!,
			'release signature digest mismatch: ' + filename)!
		mut status := ''
		if host == '' {
			status = portlib.command(['gpgv', '--status-fd', '1', '--keyring', ring, signature,
				original])!
		} else {
			temporary := archive_command(host, ['mktemp', '-d', raw + '/.signature-verify.XXXXXXXX'])!.trim_space()
			portlib.require(temporary.starts_with(raw + '/.signature-verify.')
				&& temporary.bytes().all(it.is_alnum() || it in [`/`, `.`, `_`, `-`]), 'unsafe remote verification directory')!
			remote_ring := temporary + '/release.gpg'
			remote_signature := temporary + '/archive.sig'
			defer {
				archive_command(host, ['rm', '--', remote_ring, remote_signature]) or {}
				archive_command(host, ['rmdir', '--', temporary]) or {}
			}
			portlib.command(['scp', '--', ring, host + ':' + remote_ring])!
			portlib.command(['scp', '--', signature, host + ':' + remote_signature])!
			status = archive_command(host, ['gpgv', '--status-fd', '1', '--keyring', remote_ring,
				remote_signature, original])!
		}
		portlib.require(status.contains('[GNUPG:] VALIDSIG 6974FF6FF55D7415FB3115BA98D2F6DA28E4BB9B '),
			'archive has an unexpected release signer: ' + filename)!
		os.write_file(work + '/' + arch + '-signature.log', status)!
		receipts << '${arch}\t${filename}\t${digest}\t${recipe_hash}'
		println(filename + ': original build bytes, recipe, uploaded digest and release signature verified')
	}
	os.write_file(work + '/verified.tsv', 'arch\tarchive\tsha256\trecipe_sha256\n' + receipts.join('\n') + '\n')!
	println(if release.draft {
		'Verified draft: ' + repo
	} else {
		'Verified published release: ' + repo
	})
}

fn main() {
	a := portlib.args(os.args[1..], 'verify-package-release NAME VERSION RAW_ROOT PUBLIC_KEYRING NEW_EVIDENCE_DIRECTORY [--raw-ssh HOST] [--repo-root CHECKOUT]',
		5, 5, [], ['raw-ssh', 'repo-root']) or {
		eprintln(err)
		exit(2)
	}
	if a.options['raw-ssh'].len > 1 || a.options['repo-root'].len > 1
		|| (a.has('raw-ssh') && a.value('raw-ssh') == '')
		|| (a.has('repo-root') && a.value('repo-root') == '') {
		eprintln('raw-ssh and repo-root require one nonempty value each')
		exit(2)
	}
	host := if a.options['raw-ssh'].len == 1 { a.options['raw-ssh'][0] } else { '' }
	root := if a.options['repo-root'].len == 1 { os.real_path(a.options['repo-root'][0]) } else { portlib.root }
	raw := if host == '' { os.real_path(a.pos[2]) } else { a.pos[2] }
	verify(a.pos[0], a.pos[1], raw, os.real_path(a.pos[3]), os.abs_path(a.pos[4]), host, root) or {
		eprintln(err)
		exit(1)
	}
}
