// Replay a failed package checker with its original binaries and installed SDK.
module main

import crypto.sha256
import json2
import os
import portlib
import strings

const repository = 'vinix-ports/vinix-ports'
const evidence_files = ['PKGBUILD.vile', 'SHA256SUMS', 'archive.log', 'backtrace-status.txt',
	'backtrace.log', 'build.json', 'command.json', 'process.log', 'sdk-root.txt',
	'source-build-sdk.tar.zst', 'source.txt']

struct Repo {
	full_name string
}

struct SourceRun {
	id              i64
	path            string
	event           string
	status          string
	head_branch     string
	head_sha        string
	head_repository Repo
}

struct Job {
	name       string
	status     string
	conclusion string
}

struct Jobs {
	jobs []Job
}

struct ArtifactRun {
	id       i64
	head_sha string
}

struct Artifact {
	id           i64
	name         string
	digest       string
	expired      bool
	workflow_run ArtifactRun
}

struct Artifacts {
	artifacts []Artifact
}

struct BuildMetadata {
	ports_commit string
	architecture string
	build_run    string
}

fn api(endpoint string) !string {
	return portlib.command(['gh', 'api', 'repos/' + repository + '/' + endpoint])!
}

fn safe_path(path string) bool {
	return path != '' && !path.starts_with('/') && !path.contains_any('\\\t\r\n')
		&& path.split('/').all(it !in ['', '.', '..'])
}

fn absolute_input(path string) !string {
	portlib.require(path.starts_with('/home/runner/work/') && safe_path(path.trim_left('/')),
		'unexpected original build path')!
	return path.trim_left('/')
}

fn allowed(path string, source string, sdk string) bool {
	return safe_path(path) && (portlib.within(path, source) || portlib.within(path, sdk))
}

fn target_link(name string, link string, source string, sdk string, root string) !string {
	mut target := ''
	if link.starts_with('/') {
		plain := link.trim_left('/')
		if allowed(plain, source, sdk) {
			target = plain
		} else {
			// CMake can create installed executable aliases inside the build tree.
			// They name the target filesystem, never the replay runner's /usr.
			guest_alias := portlib.within(name, source)
				&& (plain.starts_with('usr/bin/') || plain.starts_with('usr/libexec/'))
			portlib.require((portlib.within(name, sdk) || guest_alias) && safe_path(plain),
				'absolute source link leaves the captured build: ' + name + ' -> ' + link)!
			// An absolute link in a target filesystem names its own SDK root.
			target = sdk + '/' + plain
		}
	} else {
		portlib.require(!link.contains_any('\\\t\r\n'), 'invalid captured symlink')!
		target = os.norm_path(os.join_path(os.dir(name), link))
	}
	portlib.require(allowed(target, source, sdk), 'captured symlink leaves source and SDK')!
	return os.join_path(root, target)
}

fn self_test() ! {
	for path in ['../outside', '/absolute', 'a/../outside', 'a//b', './a', 'a\nb', 'a\\b'] {
		portlib.require(!safe_path(path), 'unsafe archive path accepted: ' + path)!
	}
	source := 'home/runner/work/project/ports/foo/src'
	sdk := 'home/runner/work/_temp/build/root'
	portlib.require(allowed(source + '/build/bin/check', source, sdk)
		&& !allowed(source + '-other/file', source, sdk), 'archive root boundary mismatch')!
	portlib.require(target_link(sdk + '/usr/lib/liba.so', 'liba.so.1', source, sdk, '/staging')! ==
		'/staging/' + sdk + '/usr/lib/liba.so.1', 'relative SDK link changed meaning')!
	portlib.require(target_link(sdk + '/lib64', '/usr/lib', source, sdk, '/staging')! ==
		'/staging/' + sdk + '/usr/lib', 'absolute guest link was not rebased')!
	portlib.require(target_link(source + '/build/alias', '/usr/bin/application', source, sdk,
		'/staging')! == '/staging/' + sdk + '/usr/bin/application',
		'installed executable alias escaped the replay SDK')!
	if _ := target_link(source + '/bad', '/home/runner/untracked', source, sdk, '/staging') {
		return error('uncaptured host link accepted')
	}
	if _ := target_link(source + '/bad', '../../../../../../etc/passwd', source, sdk, '/staging') {
		return error('escaping symlink accepted')
	}
	println('Archive path boundaries and relative/absolute SDK link rebasing passed')
}

fn replay(args []string) !int {
	portlib.require(args.len in [4, 5], 'usage: replay-target RUN PACKAGE ARCH NEW_EXTERNAL_OUTPUT [captured|x11]')!
	id, name, arch := args[0], args[1], portlib.architecture(args[2])!
	platform := if args.len == 5 { args[4] } else { 'captured' }
	portlib.require(platform in ['captured', 'x11'] && (platform != 'x11' || name == 'plasma-workspace'),
		'X11 comparison is only supported for the Workspace checker')!
	portlib.require(id != '' && id.bytes().all(it.is_digit())
		&& name in ['djvulibre', 'plasma-workspace'] && os.uname().machine == arch,
		'expected a known package and matching native Linux runner')!
	output := portlib.output_path(args[3])
	portlib.require(os.is_abs_path(output) && !os.exists(output)
		&& !portlib.within(output, os.real_path(os.getwd())), 'use a new external output directory')!
	os.mkdir_all(output)!
	raw_run := api('actions/runs/' + id)!
	run := json2.decode[SourceRun](raw_run)!
	portlib.require(run.id.str() == id && run.path == '.github/workflows/busybox.yml'
		&& run.event == 'workflow_dispatch' && run.status in ['completed', 'in_progress']
		&& run.head_branch == 'main' && run.head_repository.full_name == repository
		&& run.head_sha.len == 40 && run.head_sha.bytes().all(it.is_hex_digit()),
		'expected an original main-branch package build')!
	mut jobs := []Job{}
	mut artifacts := []Artifact{}
	for page in 1 .. 101 {
		found := json2.decode[Jobs](api('actions/runs/${id}/jobs?filter=latest&per_page=100&page=${page}')!)!.jobs
		jobs << found
		if found.len < 100 { break }
		portlib.require(page != 100, 'too many source jobs')!
	}
	portlib.require(jobs.filter(it.name == 'Build ${name} (${arch})'
		&& it.status == 'completed' && it.conclusion == 'failure').len == 1,
		'expected one completed failed package job')!
	for page in 1 .. 101 {
		found := json2.decode[Artifacts](api('actions/runs/${id}/artifacts?per_page=100&page=${page}')!)!.artifacts
		artifacts << found
		if found.len < 100 { break }
		portlib.require(page != 100, 'too many source artifacts')!
	}
	matches := artifacts.filter(it.name == 'target-failure-${name}-${arch}')
	portlib.require(matches.len == 1, 'expected one target failure artifact')!
	artifact := matches[0]
	portlib.require(artifact.id > 0 && !artifact.expired && artifact.workflow_run.id == run.id
		&& artifact.workflow_run.head_sha == run.head_sha && artifact.digest.starts_with('sha256:')
		&& portlib.digest_ok(artifact.digest.all_after('sha256:')), 'invalid failure artifact provenance')!
	os.write_file(output + '/source-run.json', raw_run)!
	os.write_file(output + '/source-artifact.json', json2.encode(artifact) + '\n')!
	zip := output + '/original.zip'
	portlib.redirected(['gh', 'api', 'repos/' + repository + '/actions/artifacts/${artifact.id}/zip'], zip)!
	portlib.require(portlib.sha(zip)! == artifact.digest.all_after('sha256:'), 'failure artifact ZIP digest differs')!
	members := portlib.command(['bsdtar', '-tf', zip])!.split_into_lines()
	mut cases := []string{}
	for member in members.filter(it.starts_with('target-failures/failure-')) {
		parts := member.trim_right('/').split('/')
		portlib.require(parts.len in [2, 3] && parts[1].all_after('failure-').len > 0
			&& parts[1].all_after('failure-').bytes().all(it.is_digit()), 'invalid failure case path')!
		if parts[1] !in cases { cases << parts[1] }
	}
	portlib.require(cases.len == 1, 'expected exactly one captured checker failure')!
	input := output + '/input'
	os.mkdir(input)!
	for file in evidence_files {
		member := 'target-failures/' + cases[0] + '/' + file
		portlib.require(members.filter(it == member).len == 1, 'missing or duplicated failure evidence: ' + file)!
		// Stream ZIP members into new regular files; do not extract ZIP links.
		portlib.redirected(['bsdtar', '-xOf', zip, member], input + '/' + file)!
	}
	mut hashed := map[string]bool{}
	for line in os.read_lines(input + '/SHA256SUMS')! {
		fields := line.fields()
		portlib.require(fields.len == 2 && portlib.digest_ok(fields[0]) && fields[1] in evidence_files
			&& fields[1] != 'SHA256SUMS' && fields[1] !in hashed, 'invalid failure checksum record')!
		portlib.require(portlib.sha(input + '/' + fields[1])! == fields[0], 'failure input checksum mismatch: ' + fields[1])!
		hashed[fields[1]] = true
	}
	portlib.require(hashed.len == evidence_files.len - 1, 'incomplete failure checksum manifest')!
	metadata := json2.decode[BuildMetadata](os.read_file(input + '/build.json')!)!
	portlib.require(metadata.ports_commit == run.head_sha && metadata.architecture == arch
		&& metadata.build_run == id, 'captured build metadata differs from source run')!
	recipe := portlib.command(['gh', 'api', 'repos/' + repository + '/contents/ports/' + name +
		'/PKGBUILD.vile?ref=' + run.head_sha, '-H', 'Accept: application/vnd.github.raw+json'])!
	portlib.require(sha256.sum(recipe.bytes()) == sha256.sum(os.read_bytes(input + '/PKGBUILD.vile')!),
		'captured recipe differs from the original source commit')!
	source := absolute_input(os.read_file(input + '/source.txt')!.trim_space())!
	sdk := absolute_input(os.read_file(input + '/sdk-root.txt')!.trim_space())!
	portlib.require(source.contains('/ports/' + name + '/.vpac-') && source.ends_with('/src')
		&& sdk.starts_with('home/runner/work/_temp/') && sdk.ends_with('/root')
		&& !portlib.within(source, sdk) && !portlib.within(sdk, source), 'unexpected captured source or SDK roots')!
	archive := input + '/source-build-sdk.tar.zst'
	reader := portlib.open_archive(archive)!
	mut paths := map[string]bool{}
	mut links := map[string]string{}
	mut unresolved := strings.new_builder(4096)
	unresolved.writeln('link\ttarget\treason')
	mut unresolved_count := 0
	extracted := output + '/root'
	for {
		member, exists := reader.next()!
		if !exists { break }
		path := member.name.trim_right('/')
		portlib.require(allowed(path, source, sdk) && path !in paths, 'unsafe or duplicated snapshot member: ' + path)!
		portlib.require(member.regular() || member.directory() || member.symlink() || member.hardlink != '',
			'snapshot contains an unsupported file type')!
		if member.hardlink != '' {
			portlib.require(allowed(member.hardlink, source, sdk), 'snapshot hardlink leaves captured roots')!
		}
		if member.symlink() {
			if target := target_link(path, member.link, source, sdk, extracted) {
				links[path] = target
			} else {
				unresolved.write_string(portlib.tsv_row([path, member.link, err.msg()]))
				unresolved_count++
			}
		}
		paths[path] = true
	}
	reader.close()
	unresolved_text := unresolved.str()
	os.write_file(output + '/unresolved-links.tsv', unresolved_text)!
	if unresolved_count != 0 {
		return error('Snapshot has ${unresolved_count} unresolved external links:\n' + unresolved_text)
	}
	checker := if name == 'djvulibre' { 'check-djvu' } else { 'check-workspace' }
	portlib.require(source + '/' + checker in paths && sdk + '/lib/ld-musl-' + arch + '.so.1' in paths,
		'snapshot lacks the original checker or target loader')!
	os.mkdir(extracted)!
	portlib.run(['bsdtar', '--no-same-owner', '-xf', archive, '-C', extracted])!
	mut changes := strings.new_builder(4096)
	changes.writeln('link\toriginal\treplayed')
	for path, target in links {
		file := os.join_path(extracted, path)
		portlib.require(os.is_link(file), 'captured symlink changed type')!
		original := os.readlink(file)!
		os.rm(file)!
		os.symlink(target, file)!
		changes.write_string(portlib.tsv_row([path, original, target]))
	}
	os.write_file(output + '/rebased-links.tsv', changes.str())!
	new_source := os.join_path(extracted, source)
	new_sdk := os.join_path(extracted, sdk)
	portlib.require(!os.is_link(new_source + '/' + checker) && os.is_executable(new_source + '/' + checker),
		'expected the original regular host checker executable')!
	mut command := ['./' + checker]
	if platform == 'x11' {
		check_source := os.read_file(new_source + '/check.v')!
		portlib.require(recipe.contains(sha256.hexhash(check_source)),
			'captured checker source does not match the pinned original recipe')!
		needle := "os.setenv('QT_QPA_PLATFORM', 'offscreen', true)"
		portlib.require(check_source.count(needle) == 1, 'expected one captured offscreen selection')!
		comparison := output + '/replay-check.v'
		os.write_file(comparison, check_source.replace(needle,
			"os.setenv('QT_QPA_PLATFORM', 'xcb', true)"))!
		compiler := os.join_path(os.getenv('RUNNER_TEMP'), 'v/v')
		portlib.require(os.is_executable(compiler), 'missing restored signed V host compiler')!
		// Only rebuild the small host checker. All target programs and libraries
		// remain the original captured package build, with its original checks.
		portlib.run([compiler, '-cc', 'gcc', '-gc', 'none', '-o', new_source + '/check-workspace-x11',
			comparison])!
		command = ['xvfb-run', '-a', '-s', '-screen 0 1280x720x24 -nolisten tcp', 'dbus-run-session',
			'--', './check-workspace-x11']
	}
	os.write_file(output + '/replay-mode.txt', platform + '\n')!
	// Build API credentials are unnecessary for executing the captured programs.
	os.unsetenv('GH_TOKEN')
	os.unsetenv('GITHUB_TOKEN')
	os.setenv('VPAC_TARGET_ARCH', arch, true)
	os.setenv('VPAC_MAKEPKG_ROOT', new_sdk, true)
	os.setenv('VPAC_STARTDIR', input, true)
	os.setenv('VINIX_RUN_DIAGNOSTICS', output + '/evidence', true)
	os.setenv('VINIX_RUN_DIAGNOSTIC_PROGRAMS', 'plasmashell krunner cjb2', true)
	os.setenv('LC_ALL', 'C.UTF-8', true)
	for key in ['LD_LIBRARY_PATH', 'QT_PLUGIN_PATH', 'QML_IMPORT_PATH', 'DISPLAY',
		'DBUS_SESSION_BUS_ADDRESS'] {
		os.unsetenv(key)
	}
	os.chdir(new_source)!
	println('Replaying original ' + name + ' target binaries; checker platform: ' + platform +
		'; no package compilation')
	result := os.exec(command)
	os.write_file(output + '/replay.log', result.output)!
	os.write_file(output + '/replay-status.txt', result.exit_code.str() + '\n')!
	print(result.output)
	return result.exit_code
}

fn main() {
	if os.args[1..] == ['--self-test'] {
		self_test() or {
			eprintln(err)
			exit(1)
		}
		return
	}
	status := replay(os.args[1..]) or {
		eprintln(err)
		exit(1)
	}
	exit(status)
}
