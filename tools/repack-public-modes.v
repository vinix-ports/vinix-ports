import os
import portlib
import strconv

const dir_mode = '    run("find", string-append(pkgdir(), "/usr"), "-type", "d", "-exec", "chmod", "755", "{}", "+")'
const gcc_mode = '    run("find", string-append(pkgdir(), "/usr"), "-type", "f", "-exec", "chmod", "a+rX", "{}", "+")'
const xinit_mode = '    run("find", string-append(pkgdir(), "/etc"), string-append(pkgdir(), "/usr"),\n        "-type", "d", "-exec", "chmod", "755", "{}", "+")'
const revisions = {
	'binutils':         5
	'gcc':              3
	'freeglut':         2
	'xf86-video-fbdev': 2
	'xinit':            2
	'xorg-server':      2
}
const metadata_files = ['.PKGINFO', '.BUILDINFO', '.MTREE']
const release_packager = 'diviocity <diviocity@vlang.io>'
const packager_field = '  #:packager, "' + release_packager + '",'
const shortcut_service = 'usr/share/dbus-1/services/org.kde.kglobalaccel.service'
const shortcut_service_old = '[D-BUS Service]\nName=org.kde.kglobalaccel\nExec=/usr/bin/kglobalacceld\n'
const shortcut_service_new = '[D-BUS Service]\nName=org.kde.kglobalaccel\nExec=/usr/lib/libexec/kglobalacceld\n'

fn shortcut_recipe(original string) string {
	anchor := '    run("install", "-d", string-append(pkgdir(), "/usr/share/licenses/kglobalacceld"))'
	guards := '    run("test", "-x", string-append(pkgdir(), "/usr/lib/libexec/kglobalacceld"))\n' +
		'    run("grep", "-Fx", "Exec=/usr/lib/libexec/kglobalacceld",\n' +
		'        string-append(pkgdir(), "/usr/share/dbus-1/services/org.kde.kglobalaccel.service"))\n'
	return original.replace('  #:pkgrel, 2,', '  #:pkgrel, 3,')
		.replace('bfac645450fd1d0723ef137c02326f6dabad76fc006b37a2032e0308af316542',
			'065fd837d07ddb545a6953fadeeb55c2699b765d3cccedf6b44c4953d123884a')
		.replace('69b1898887e3ba1fda0932f4f63361f676712685411711d9f55823e410816a71',
			'02798ebf2fa8d47ff288bdf281b1d92c1400c89e5dd8a03a3f83720a7b971f8d')
		.replace(anchor, guards + anchor)
}

struct Entry {
	kind    string
	mode    int
	content string
}

fn revised_recipe(path string, name string) !string {
	original := os.read_file(path)!
	closing := '  })\n'
	portlib.require(original.ends_with(closing), '${path}: missing closing package function')!
	mut count := 0
	mut lines := original[..original.len - closing.len].split('\n')
	for i, line in lines {
		if line.starts_with('  #:pkgrel, ') && line.ends_with(',') {
			lines[i] = '  #:pkgrel, ${revisions[name]},'
			count++
		}
	}
	portlib.require(count == 1, '${path}: expected one package release')!
	mode_command := match name {
		'gcc' { gcc_mode }
		'xinit' { xinit_mode }
		else { dir_mode }
	}
	return lines.join('\n') + mode_command + '\n' + closing
}

fn package_entries(path string, allow_empty bool) !(map[string]Entry, map[string]string, []string) {
	archive := portlib.open_archive(path)!
	defer { archive.close() }
	mut payload := map[string]Entry{}
	mut metadata := map[string]string{}
	mut order := []string{}
	for {
		entry, found := archive.next()!
		if !found { break }
		name := entry.name.trim_right('/')
		portlib.require(name != '' && !name.starts_with('/') && '..' !in name.split('/')
			&& '.' !in name.split('/') && os.norm_path(name) == name && entry.uid == 0 && entry.gid == 0,
			'${path}: unexpected archived path or owner: ${entry.name}')!
		if name in metadata_files {
			portlib.require(entry.regular() && name !in metadata && entry.size <= 1024 * 1024, '${path}: unexpected metadata member ${name}')!
			metadata[name] = archive.text(entry.size)!
			continue
		}
		portlib.require(!name.starts_with('.') && name !in payload, '${path}: unsupported or duplicate package member ${name}')!
		kind, content := if entry.regular() {
			'file', archive.digest()!
		} else if entry.symlink() {
			'link', entry.link
		} else if entry.hardlink != '' {
			'hardlink', entry.hardlink
		} else if entry.directory() {
			'directory', ''
		} else {
			return error('${path}: unsupported entry type at ${name}')
		}
		payload[name] = Entry{kind, int(entry.mode & 0o7777), content}
		order << name
	}
	portlib.require(metadata.len == metadata_files.len && (payload.len > 0 || allow_empty),
		'${path}: missing package metadata or payload')!
	return payload, metadata, order
}

fn public_mode(name string, path string, entry Entry) int {
	first := path.all_before('/')
	if name == 'gcc' {
		if first == 'usr' && entry.kind in ['file', 'hardlink'] {
			return entry.mode | 0o444 | if entry.mode & 0o111 != 0 { 0o111 } else { 0 }
		}
	} else if entry.kind == 'directory' && (first == 'usr' || (name == 'xinit' && first == 'etc')) {
		return 0o755
	}
	return entry.mode
}

fn replace_field(text string, name string, before string, after string) !string {
	prefix := name + ' = '
	mut lines := text.split('\n')
	portlib.require(text.ends_with('\n') && lines.filter(it.starts_with(prefix)) == [prefix + before],
		'expected exactly one ${name} field with value ${before}')!
	for i, line in lines {
		if line == prefix + before {
			lines[i] = prefix + after
			break
		}
	}
	return lines.join('\n')
}

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}

fn run() ! {
	options := portlib.args(os.args[1..], 'repack-public-modes.v ARCH PACKAGE COVERAGE OLD_RECIPE RECIPE OUTPUT [--packager-only|--desktop-compiler|--x11-reuse|--compiler-runtime-abi|--kglobalacceld-service]', 6, 6, [
		'packager-only',
		'desktop-compiler',
		'x11-reuse',
		'compiler-runtime-abi',
		'kglobalacceld-service',
	], [])!
	packager_only := options.has('packager-only')
	desktop_compiler := options.has('desktop-compiler')
	x11_reuse := options.has('x11-reuse')
	runtime_abi := options.has('compiler-runtime-abi')
	shortcut_fix := options.has('kglobalacceld-service')
	preserve_payload := packager_only || desktop_compiler || x11_reuse || runtime_abi || shortcut_fix
	arch := if packager_only && options.pos[0] == 'any' {
		'any'
	} else {
		portlib.architecture(options.pos[0])!
	}
	name := options.pos[1]
	source := if name == 'mesa-gallium-sdk' { 'mesa' } else { name }
	portlib.require(['packager-only', 'desktop-compiler', 'x11-reuse', 'compiler-runtime-abi',
		'kglobalacceld-service'].filter(options.has(it)).len <= 1,
		'choose one metadata update')!
	portlib.require(if desktop_compiler {
		name in ['gcc', 'gcc-libs']
	} else {
		preserve_payload || name in revisions
	},
		'unsupported package: ${name}')!
	coverage, old_recipe, recipe, out := os.real_path(options.pos[2]), os.real_path(options.pos[3]), os.real_path(options.pos[4]), os.real_path(options.pos[5])
	rows := portlib.tsv(coverage)!.filter(it['package'] == name)
	portlib.require(rows.len == 1, '${name}: expected one coverage record')!
	row := rows[0]
	original := os.real_path(row['archive'])
	portlib.require(row['status'] == 'verified' && row['source_recipe'] == source, '${name}: missing verified source archive')!
	portlib.require(portlib.sha(original)! == row['archive_sha256'] && portlib.sha(old_recipe)! == row['recipe_sha256'],
		'${name}: original archive or recipe checksum changed')!
	old_version := row['version']
	new_version := if shortcut_fix {
		portlib.require(name == 'kglobalacceld' && old_version == '6.7.6-2'
			&& row['recipe_sha256'] == 'c060c7a0675674dda1e7c9b718aed85ae4f630b29cc06794e1f6a8b894b312ec',
			'the service fix requires the released KGlobalAccelD 6.7.6-2 recipe')!
		digest := if arch == 'x86_64' {
			'c4c55870e69ce0a25cc7f33eb421f2a7b71ab15660fb32525c59371420fcee60'
		} else {
			'7eda29223e1f121f1358c64f2c01fe42b68f8d14b427f0a1086043c4250dc730'
		}
		portlib.require(row['archive_sha256'] == digest
			&& os.read_file(recipe)! == shortcut_recipe(os.read_file(old_recipe)!),
			'KGlobalAccelD reuse permits only the release, service path, checker and package guards')!
		'6.7.6-3'
	} else if runtime_abi {
		portlib.require(name == 'gcc' && old_version == '14.2.0-4',
			'the runtime ABI update requires the released GCC 14.2.0-4 archive')!
		original_recipe := os.read_file(old_recipe)!
		old_release := '  #:pkgrel, 4,'
		old_dependency := '  #:depends, list(libc, "gcc-libs=14.2.0-3",'
		lines := original_recipe.split_into_lines()
		portlib.require(lines.filter(it == old_release).len == 1
			&& lines.filter(it == old_dependency).len == 1 && packager_field in lines,
			'unexpected released GCC recipe')!
		expected_recipe := original_recipe.replace(old_release, '  #:pkgrel, 5,')
			.replace(old_dependency, '  #:depends, list(libc, "gcc-libs>=14.2.0-4",')
		portlib.require(os.read_file(recipe)! == expected_recipe,
			'GCC reuse permits only the package release and runtime dependency update')!
		'14.2.0-5'
	} else if desktop_compiler {
		previous := if name == 'gcc' {
			'14.2.0-3'
		} else if arch == 'aarch64' {
			'14.2.0-2'
		} else {
			'14.2.0-1'
		}
		portlib.require(old_version == previous, '${name}: expected audited desktop version ${previous}')!
		release := if name == 'gcc' { 4 } else { 3 }
		recipe_lines := os.read_file(recipe)!.split_into_lines()
		portlib.require(recipe_lines.filter(it.starts_with('  #:pkgrel, ')) == ['  #:pkgrel, ${release},']
			&& packager_field in recipe_lines, '${name}: unexpected desktop recipe metadata')!
		if name == 'gcc' {
			portlib.require('  #:depends, list(libc, "gcc-libs=14.2.0-3",' in recipe_lines,
				'inconsistent GCC runtime version')!
		}
		'14.2.0-${release}'
	} else if x11_reuse {
		portlib.require(name in ['bdftopcf', 'freeglut', 'libfontenc', 'libpng', 'libxau', 'libxcvt',
			'libxshmfence', 'nettle'],
			'${name}: no approved X11 recipe variant')!
		version := row['release_version']
		at := old_version.last_index('-') or { return error('missing package release') }
		previous := strconv.atoi(old_version[at + 1..])!
		release := strconv.atoi(version.all_after_last('-'))!
		portlib.require(version == '${old_version[..at]}-${release}' && release >= previous && release <= previous + 1
			&& row['release_recipe_sha256'] == portlib.sha(recipe)!, '${name}: unexpected X11 release recipe or version')!
		version
	} else if packager_only {
		lines := os.read_file(recipe)!.split('\n')
		portlib.require(lines.filter(it == packager_field).len == 1
			&& lines.filter(it != packager_field).join('\n') == os.read_file(old_recipe)!,
			'${name}: recipe changes exceed the packager field')!
		old_version
	} else {
		portlib.require(os.read_file(recipe)! == revised_recipe(old_recipe, name)!,
			'${name}: recipe changes exceed the package release and permission fix')!
		at := old_version.last_index('-') or { return error('missing package release') }
		previous := strconv.atoi(old_version[at + 1..])!
		release := revisions[name]
		portlib.require(release > previous, '${name}: package release must increase')!
		old_version[..at] + '-${release}'
	}
	portlib.require(os.base(original) == '${name}-${old_version}-${arch}.pkg.tar.zst',
		'${original}: archive name, architecture or package release mismatch')!
	allow_empty := packager_only && name in ['build-base', 'vinix-release-desktop']
	before, metadata, order := package_entries(original, allow_empty)!
	mut info := metadata['.PKGINFO']
	mut build := metadata['.BUILDINFO']
	for field, value in {
		'pkgname': name
		'pkgbase': source
		'arch':    arch
	} {
		replace_field(info, field, value, value)!
	}
	for field, value in {
		'pkgname':   name
		'pkgbase':   source
		'pkgarch':   arch
		'buildtool': 'vpac'
	} {
		replace_field(build, field, value, value)!
	}
	info = replace_field(info, 'pkgver', old_version, new_version)!
	build = replace_field(build, 'pkgver', old_version, new_version)!
	build = replace_field(build, 'pkgbuild_sha256sum', row['recipe_sha256'], portlib.sha(recipe)!)!
	if runtime_abi || shortcut_fix {
		replace_field(info, 'packager', release_packager, release_packager)!
		replace_field(build, 'packager', release_packager, release_packager)!
		if runtime_abi {
			dependencies := portlib.metadata(info)['depend'].filter(it.starts_with('gcc-libs'))
			portlib.require(dependencies == ['gcc-libs=14.2.0-3'],
				'the compiler archive has an unexpected runtime dependency')!
			info = info.replace('\ndepend = gcc-libs=14.2.0-3\n', '\ndepend = gcc-libs>=14.2.0-4\n')
		}
	} else if preserve_payload {
		packagers := portlib.metadata(info)['packager']
		portlib.require(packagers.len == 1 && packagers[0] in ['Vinix bootstrap', 'vpac'],
			'${name}: expected an original bootstrap packager')!
		info = replace_field(info, 'packager', packagers[0], release_packager)!
		build = replace_field(build, 'packager', packagers[0], release_packager)!
	}
	if desktop_compiler && name == 'gcc' {
		previous_runtime := if arch == 'aarch64' { 2 } else { 1 }
		dependencies := portlib.metadata(info)['depend'].filter(it.starts_with('gcc-libs='))
		portlib.require(dependencies == ['gcc-libs=14.2.0-${previous_runtime}'],
			'unexpected previous GCC runtime dependency')!
		info = info.replace('\ndepend = ${dependencies[0]}\n', '\ndepend = gcc-libs=14.2.0-3\n')
	}
	// Retain earlier provenance when the input was already repacked.
	build += if 'pkgsource_sha256sum' in portlib.metadata(build) {
		'pkgprevious_sha256sum = ${row['archive_sha256']}\npkgprevious_pkgbuild_sha256sum = ${row['recipe_sha256']}\n'
	} else {
		'pkgsource_sha256sum = ${row['archive_sha256']}\npkgsource_pkgbuild_sha256sum = ${row['recipe_sha256']}\n'
	}
	os.mkdir_all(out)!
	archive_name := '${name}-${new_version}-${arch}.pkg.tar.zst'
	target := os.join_path(out, archive_name)
	receipt := os.join_path(out, name + '.sha256')
	portlib.require(!portlib.exists(target) && !portlib.exists(receipt), '${name}: use a new output directory')!
	work := portlib.temp_at(out, '.' + name)!
	defer { os.rmdir_all(work) or {} }
	root := os.join_path(work, 'pkg')
	os.mkdir(root)!
	portlib.run(['bsdtar', '-xpf', original, '--no-same-owner', '-C', root])!
	mut expected := map[string]Entry{}
	mut changed := map[string]int{}
	mut top := map[string]bool{}
	for path, entry in before {
		mode := if preserve_payload { entry.mode } else { public_mode(name, path, entry) }
		expected[path] = Entry{entry.kind, mode, entry.content}
		top[path.all_before('/')] = true
		if mode != entry.mode {
			path_on_disk := os.join_path(root, path)
			portlib.reject_symlink(root, path)!
			os.chmod(path_on_disk, mode)!
			changed[path] = mode
		}
	}
	if shortcut_fix {
		service_path := os.join_path(root, shortcut_service)
		portlib.reject_symlink(root, shortcut_service)!
		portlib.require(before[shortcut_service].kind == 'file'
			&& os.read_file(service_path)! == shortcut_service_old
			&& before['usr/lib/libexec/kglobalacceld'].kind == 'file'
			&& before['usr/lib/libexec/kglobalacceld'].mode & 0o111 != 0,
			'unexpected original service or missing installed daemon')!
		os.write_file(service_path, shortcut_service_new)!
		entry := before[shortcut_service]
		expected[shortcut_service] = Entry{entry.kind, entry.mode, portlib.sha(service_path)!}
	}
	os.write_file(os.join_path(root, '.PKGINFO'), info)!
	os.write_file(os.join_path(root, '.BUILDINFO'), build)!
	member_list := os.join_path(work, 'members')
	// Writing in the original order preserves the archive's hard-link targets.
	names := if preserve_payload { order } else { portlib.keys(top) }
	os.write_file(member_list, ['.PKGINFO', '.BUILDINFO', ...names].join('\x00') + '\x00')!
	mut flags := ['--uid', '0', '--gid', '0', '--uname', 'root', '--gname', 'root', '-C', root,
		'--null']
	if preserve_payload {
		flags << '--no-recursion'
	}
	flags << ['-T', member_list]
	portlib.run(['bsdtar', '-czf', os.join_path(root, '.MTREE'), '--format=mtree',
		'--options=!all,use-set,type,uid,gid,mode,time,size,sha256,link', ...flags])!
	os.write_file(member_list, ['.PKGINFO', '.MTREE', '.BUILDINFO', ...names].join('\x00') + '\x00')!
	stage := os.join_path(work, archive_name)
	portlib.run(['bsdtar', '-cf', stage, '--zstd', '--format=pax', ...flags])!
	actual, written, _ := package_entries(stage, allow_empty)!
	if actual != expected {
		mut mismatch := map[string]bool{}
		for path in [...actual.keys(), ...expected.keys()] {
			if actual[path] != expected[path] { mismatch[path] = true }
		}
		paths := portlib.keys(mismatch)
		return error('${name}: unexpected payload changes at ${paths[..if paths.len > 10 {
			10
		} else {
			paths.len
		}].join(', ')}')
	}
	portlib.require(written['.PKGINFO'] == info && written['.BUILDINFO'] == build, '${name}: unexpected package metadata changes')!
	receipt_tmp := os.join_path(work, os.base(receipt))
	os.write_file(receipt_tmp, portlib.receipt([archive_name], work)!)!
	os.link(stage, target)!
	os.link(receipt_tmp, receipt) or {
		os.rm(target) or {}
		return err
	}
	println('${name} ${new_version} ${arch}: verified ${expected.len} paths, ${changed.len} mode changes')
	if shortcut_fix {
		println('Corrected only ${shortcut_service}; every other payload byte, mode and link is unchanged')
	}
	for path in portlib.keys(changed) {
		println('${before[path].mode:04o}\t${changed[path]:04o}\t${path}')
	}
}
