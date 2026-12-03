// Regenerate the initial LLVM 17–23 suite recipes from pinned release inputs.
module main

import crypto.sha256
import os

fn generate() ! {
	versions := ['17.0.6', '18.1.8', '19.1.7', '20.1.8', '21.1.8', '22.1.8', '23.1.7']
	digests := ['58a8818c60e6627064f312dbf46c02d9949956558340938b71cf731ad8bc0813',
		'0b58557a6d32ceee97c8d533a59b9212d87e0fc4d2833924eb6c611247db2f2a',
		'82401fea7b79d0078043f7598b835284d6650a75b93e64b6f761ea7b63097501',
		'6898f963c8e938981e6c4a302e83ec5beb4630147c7311183cf61069af16333d',
		'4633a23617fa31a3ea51242586ea7fb1da7140e426bd62fc164261fe036aa142',
		'922f1817a0df7b1489272d18134ee0087a8b068828f87ac63b9861b1a9965888',
		'dad1251bcc0b96000c6dc68097b571b7de9794cb77c30c0adbd35d297de6923c']
	revision := os.exec(['git', 'log', '-1', '--format=%H', '--', 'tools/vinix-llvm-suite.v'])
	if revision.exit_code != 0 { return error('cannot identify the committed suite helper') }
	commit := revision.output.trim_space()
	if commit.len != 40 { return error('commit the suite helper first') }
	helper := os.read_file('tools/vinix-llvm-suite.v')!
	committed := os.exec(['git', 'show', commit + ':tools/vinix-llvm-suite.v'])
	if committed.exit_code != 0 || committed.output != helper {
		return error('suite helper has uncommitted changes')
	}
	for i, version in versions {
		name := 'llvm' + version.all_before('.')
		text := 'defpkgbuild(${name},
  #:pkgname, "${name}",
  #:pkgver, "${version}",
  #:pkgrel, 1,
  #:pkgdesc, "LLVM ${version.all_before('.')} compiler suite with Clang, clang-tools-extra and LLD; all target backends",
  #:packager, "diviocity <diviocity@vlang.io>",
  #:arch, [#:x86-64, #:aarch64],
  #:url, "https://llvm.org/",
  #:license, "Apache-2.0 WITH LLVM-exception",
  #:depends, ["musl", "gcc>=14.2.0-5", "gcc-libs>=14.2.0-5", "libffi", "libxml2", "ncurses", "zlib", "zstd"],
  #:makedepends, ["gcc", "linux-headers"],
  #:source, ["https://github.com/llvm/llvm-project/releases/download/llvmorg-${version}/llvm-project-${version}.src.tar.xz",
             "build.v::https://raw.githubusercontent.com/vinix-ports/vinix-ports/${commit}/tools/vinix-llvm-suite.v"],
  #:sha256sums, ["${digests[i]}",
                 "${sha256.hexhash(helper)}"],
  #:prepare, fn() {
    run("v", "-cc", "gcc", "-gc", "none", "-o", "llvm-suite", "build.v")
    run("./llvm-suite", "prepare", "${version}", "llvm-project-${version}.src")
  },
  #:build, fn() {
    run("./llvm-suite", "build", "${version}", "llvm-project-${version}.src")
  },
  #:check, fn() {
    run("./llvm-suite", "check", "${version}", "unused")
  },
  #:package, fn() {
    run("./llvm-suite", "install", "${version}", pkgdir())
  })
'
		os.mkdir_all('ports/' + name)!
		os.write_file('ports/' + name + '/PKGBUILD.vile', text)!
		println(name + ' ' + version + '-1')
	}
}

fn main() {
	generate() or {
		eprintln(err)
		exit(1)
	}
}
