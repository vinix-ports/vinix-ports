// Reproduce LLVM 17's GCC 14 ACLE macro collision using its real token definitions.
module main

import crypto.sha256
import os

fn check(compiler string, tokens string, work string) ! {
	if os.exists(work) || !os.is_file(tokens) {
		return error('requires TokenKinds.def and a new external work directory')
	}
	include := work + '/clang/Basic'
	os.mkdir_all(include)!
	os.cp(tokens, include + '/TokenKinds.def')!
	for name in ['TransformTypeTraits.def', 'OpenCLImageTypes.def'] {
		os.cp(os.join_path(os.dir(tokens), name), include + '/' + name)!
	}
	// This is the generated attribute entry involved in LLVM issue #78691.
	os.write_file(include + '/AttrTokenKinds.inc', 'KEYWORD_ATTRIBUTE(__arm_streaming)\n#undef KEYWORD_ATTRIBUTE\n')!
	source := work + '/probe.cpp'
	os.write_file(source, '#define TOK(X) X,\nenum Kind {\n#include "clang/Basic/TokenKinds.def"\n};\nstatic_assert(kw___arm_streaming > 0);\n')!
	args := ['-std=c++17', '-fsyntax-only', '-I' + work, '-D__arm_streaming=[[arm::streaming]]',
		source]
	baseline := os.exec([compiler, ...args])
	os.write_file(work + '/baseline.log', baseline.output)!
	if baseline.exit_code == 0 || !baseline.output.contains('pasting') {
		return error('the original compiler/token combination did not reproduce the macro collision')
	}
	mut fixed_args := args.clone()
	fixed_args.insert(fixed_args.len - 1, '-U__arm_streaming')
	fixed := os.exec([compiler, ...fixed_args])
	os.write_file(work + '/fixed.log', fixed.output)!
	if fixed.exit_code != 0 { return error('the macro compatibility flag failed: ' + fixed.output) }
	version := os.exec([compiler, '--version'])
	if version.exit_code != 0 { return error('cannot record compiler version') }
	os.write_file(work + '/compiler.txt', version.output)!
	mut receipts := []string{}
	for path in ['clang/Basic/TokenKinds.def', 'clang/Basic/TransformTypeTraits.def',
		'clang/Basic/OpenCLImageTypes.def', 'clang/Basic/AttrTokenKinds.inc', 'probe.cpp',
		'baseline.log', 'fixed.log', 'compiler.txt'] {
		receipts << sha256.hexhash(os.read_file(work + '/' + path)!) + '  ' + path
	}
	os.write_file(work + '/SHA256SUMS', receipts.join('\n') + '\n')!
	println('LLVM 17 token enum: original macro collision reproduced; GCC compatibility flag passed')
}

fn main() {
	if os.args.len != 4 {
		eprintln('usage: arm-keyword COMPILER TOKENKINDS_DEF NEW_EXTERNAL_WORK')
		exit(2)
	}
	check(os.args[1], os.real_path(os.args[2]), os.abs_path(os.args[3])) or {
		eprintln(err)
		exit(1)
	}
}
