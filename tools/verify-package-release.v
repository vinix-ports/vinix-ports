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

fn verify(name string, version string, raw string, ring string, work string) ! {
	portlib.require(portlib.basename_ok(name) && portlib.basename_ok(version)
		&& !os.exists(work), 'requires a package, version and a new external evidence directory')!
	recipe := os.join_path(portlib.root, 'ports', name, 'PKGBUILD.vile')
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
	original_recipe := portlib.command(['git', '-C', portlib.root, 'show',
		revision + ':ports/' + name + '/PKGBUILD.vile'])!
	portlib.require(sha256.hexhash(original_recipe) == recipe_hash,
		'release source revision does not match the current recipe')!
	os.mkdir_all(work)!
	os.write_file(work + '/release.json', metadata)!
	mut receipts := []string{}
	for arch in arches {
		filename := '${name}-${version}-${arch}.pkg.tar.zst'
		original := os.join_path(raw, arch, name, filename)
		digest := portlib.sha(original)!
		receipt := os.read_file(os.join_path(raw, arch, name, 'SHA256SUMS'))!.trim_space()
		portlib.require(receipt == digest + '  ' + filename, 'build archive checksum mismatch: ' + filename)!
		pkg := portlib.metadata(portlib.command(['bsdtar', '-xOf', original, '.PKGINFO'])!)
		info := portlib.metadata(portlib.command(['bsdtar', '-xOf', original, '.BUILDINFO'])!)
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
		status := portlib.command(['gpgv', '--status-fd', '1', '--keyring', ring, signature, original])!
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
	if os.args.len != 6 {
		eprintln('usage: verify-package-release NAME VERSION RAW_ROOT PUBLIC_KEYRING NEW_EVIDENCE_DIRECTORY')
		exit(2)
	}
	verify(os.args[1], os.args[2], os.real_path(os.args[3]), os.real_path(os.args[4]), os.abs_path(os.args[5])) or {
		eprintln(err)
		exit(1)
	}
}
