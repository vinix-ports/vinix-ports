// Reuse successful package jobs without rebuilding or moving signing keys.
module main

import crypto.sha256
import json2
import os
import portlib

const repository = 'vinix-ports/vinix-ports'

struct SourceRepository {
	full_name string
}

struct BuildRun {
	id              i64
	path            string
	event           string
	status          string
	head_branch     string
	head_sha        string
	head_repository SourceRepository
}

struct BuildJob {
	name       string
	conclusion string
}

struct JobPage {
	jobs []BuildJob
}

struct ArtifactSource {
	id       i64
	head_sha string
}

struct BuildArtifact {
	id           i64
	name         string
	expired      bool
	digest       string
	workflow_run ArtifactSource
}

struct ArtifactPage {
	artifacts []BuildArtifact
}

fn api(endpoint string) !string {
	return portlib.command(['gh', 'api', 'repos/' + repository + '/' + endpoint])!
}

fn build_run(id string) !BuildRun {
	portlib.require(id.len > 0 && id.bytes().all(it >= `0` && it <= `9`), 'invalid build run ID')!
	run := json2.decode[BuildRun](api('actions/runs/' + id)!)!
	portlib.require(run.id.str() == id && run.path == '.github/workflows/busybox.yml'
		&& run.event == 'workflow_dispatch' && run.status == 'completed'
		&& run.head_branch == 'main' && run.head_repository.full_name == repository
		&& run.head_sha.len == 40 && run.head_sha.bytes().all((it >= `0` && it <= `9`) || (it >= `a` && it <= `f`)),
		'expected a completed main-branch package build in ' + repository)!
	return run
}

fn successful_jobs(run BuildRun) ![]string {
	mut names := []string{}
	for page in 1 .. 101 {
		jobs := json2.decode[JobPage](api('actions/runs/${run.id}/jobs?filter=latest&per_page=100&page=${page}')!)!.jobs
		for job in jobs {
			if job.conclusion == 'success' { names << job.name }
		}
		if jobs.len < 100 { return names }
	}
	return error('too many build jobs')
}

fn artifacts(run BuildRun) ![]BuildArtifact {
	mut found := []BuildArtifact{}
	for page in 1 .. 101 {
		items := json2.decode[ArtifactPage](api('actions/runs/${run.id}/artifacts?per_page=100&page=${page}')!)!.artifacts
		found << items
		if items.len < 100 { return found }
	}
	return error('too many build artifacts')
}

fn import_archive(artifact BuildArtifact, run BuildRun, name string, arch string, output string) ![]string {
	portlib.require(artifact.id > 0 && !artifact.expired && artifact.workflow_run.id == run.id
		&& artifact.workflow_run.head_sha == run.head_sha && artifact.digest.starts_with('sha256:')
		&& portlib.digest_ok(artifact.digest.all_after('sha256:')), 'invalid artifact origin or digest')!
	zip := output + '/${arch}-${name}.zip'
	portlib.redirected(['gh', 'api', 'repos/' + repository + '/actions/artifacts/${artifact.id}/zip'], zip)!
	zip_sha := portlib.sha(zip)!
	portlib.require(zip_sha == artifact.digest.all_after('sha256:'), 'artifact ZIP checksum mismatch')!
	mut members := portlib.command(['bsdtar', '-tf', zip])!.split_into_lines()
	if name + '/' in members { members.delete(members.index(name + '/')) }
	archives := members.filter(it.starts_with(name + '/' + name + '-') && it.ends_with('-' + arch + '.pkg.tar.zst'))
	portlib.require(members.len == 2 && members.filter(it == name + '/SHA256SUMS').len == 1
		&& archives.len == 1 && portlib.basename_ok(archives[0].all_after(name + '/')),
		'unexpected package artifact members')!
	filename := archives[0].all_after(name + '/')
	checksums := portlib.command(['bsdtar', '-xOf', zip, name + '/SHA256SUMS'])!.trim_space().split_into_lines()
	portlib.require(checksums.len == 1, 'expected one package checksum')!
	fields := checksums[0].fields()
	portlib.require(fields.len == 2 && portlib.digest_ok(fields[0])
		&& fields[1] in [filename, '*' + filename], 'invalid package checksum record')!
	os.mkdir_all(output + '/' + arch)!
	target := output + '/' + arch + '/' + filename
	portlib.redirected(['bsdtar', '-xOf', zip, archives[0]], target)!
	package_sha := portlib.sha(target)!
	portlib.require(package_sha == fields[0], 'package checksum mismatch')!
	os.rm(zip)!
	return [arch + '/' + filename, artifact.id.str(), zip_sha, package_sha]
}

fn stage() ! {
	if os.args.len != 5 {
		return error('usage: stage-run-artifacts X86_64_RUN AARCH64_RUN "PACKAGES" NEW_OUTPUT')
	}
	names := os.args[3].fields()
	portlib.require(names.len > 0 && !os.args[3].contains('\n'), 'missing package names')!
	mut unique := map[string]bool{}
	for name in names {
		portlib.require(name.len > 0 && name[0].is_alnum() && name.bytes().all((it >= `a` && it <= `z`) || (it >= `0` && it <= `9`) || it == `-`)
			&& name !in unique && os.is_file('ports/' + name + '/PKGBUILD.vile'), 'invalid or duplicate package: ' + name)!
		unique[name] = true
	}
	output := os.args[4]
	portlib.require(!os.exists(output) && !os.is_link(output), 'requires a new output directory')!
	os.mkdir_all(output)!
	mut receipt := 'arch\tpackage\trun\tsource_commit\tartifact\tartifact_sha256\tpackage_sha256\trecipe_sha256\n'
	mut files := []string{}
	for i, arch in ['x86_64', 'aarch64'] {
		run := build_run(os.args[i + 1])!
		jobs := successful_jobs(run)!
		available := artifacts(run)!
		for name in names {
			// The kernel-update job produces exactly the vinix-kernel archive.
			build_set := if name == 'vinix-kernel' { 'kernel-update' } else { name }
			portlib.require('Build ${build_set} (${arch})' in jobs, 'package job did not succeed: ${name} (${arch})')!
			recipe := 'ports/' + name + '/PKGBUILD.vile'
			recipe_sha := portlib.sha(recipe)!
			original := portlib.command(['gh', 'api',
				'repos/' + repository + '/contents/' + recipe + '?ref=' + run.head_sha, '-H',
				'Accept: application/vnd.github.raw+json'])!
			portlib.require(sha256.hexhash(original) == recipe_sha, 'recipe changed since original build: ' + name)!
			matches := available.filter(it.name == build_set + '-packages-' + arch)
			portlib.require(matches.len == 1, 'expected exactly one package artifact: ' + name + '/' + arch)!
			result := import_archive(matches[0], run, name, arch, output)!
			files << result[0]
			receipt += portlib.tsv_row([arch, name, run.id.str(), run.head_sha, result[1], result[2],
				result[3], recipe_sha])
		}
	}
	portlib.write_new(output + '/origins.tsv', receipt)!
	portlib.run(['tar', '-cf', output + '/vinix-prebuilt-inputs.tar', '-C', output, ...files])!
	println('Verified original build artifacts; package metadata and ELF verification follow before signing.')
}

fn main() {
	stage() or {
		eprintln(err)
		exit(1)
	}
}
