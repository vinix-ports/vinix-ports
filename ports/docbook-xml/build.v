// Keep each upstream DTD release separate and provide one relocatable catalog.
module main

import os

const versions = ['4.1.2', '4.2', '4.3', '4.4', '4.5']

fn checked(args []string) ! {
	result := os.exec(args)
	if result.exit_code != 0 { return error('${args[0]}: ${result.output}') }
}

fn prepare(root string) ! {
	mut catalog := '<?xml version="1.0"?>\n<catalog xmlns="urn:oasis:names:tc:entity:xmlns:xml:catalog">\n'
	for version in versions {
		dir := root + '/xml-dtd-' + version
		os.mkdir(dir)!
		checked(['bsdtar', '-xf', root + '/docbook-xml-' + version + '.zip', '-C', dir])!
		catalog += '  <public publicId="-//OASIS//DTD DocBook XML V${version}//EN" uri="xml-dtd-${version}/docbookx.dtd"/>\n'
		for protocol in ['http', 'https'] {
			for domain in ['www.oasis-open.org', 'docbook.org', 'archive.docbook.org'] {
				prefix := '${protocol}://${domain}/' + if domain == 'www.oasis-open.org' {
					'docbook/'
				} else {
					''
				}
				catalog += '  <rewriteSystem systemIdStartString="${prefix}xml/${version}/" rewritePrefix="xml-dtd-${version}/"/>\n'
				catalog += '  <rewriteURI uriStartString="${prefix}xml/${version}/" rewritePrefix="xml-dtd-${version}/"/>\n'
			}
		}
	}
	os.write_file(root + '/docbook-catalog.xml', catalog + '</catalog>\n')!
}

fn check(root string) ! {
	sdk := os.getenv('VPAC_MAKEPKG_ROOT')
	for version in versions {
		sample := root + '/check-' + version + '.xml'
		os.write_file(sample, '<?xml version="1.0"?>\n<!DOCTYPE article PUBLIC "-//OASIS//DTD DocBook XML V${version}//EN" "http://www.oasis-open.org/docbook/xml/${version}/docbookx.dtd">\n<article><title>Vinix documentation</title><para>Offline catalog validation.</para></article>\n')!
		checked(['env', 'XML_CATALOG_FILES=' + root + '/docbook-catalog.xml', 'vinix-run',
			sdk + '/usr/bin/xmllint', '--nonet', '--valid', '--noout', sample])!
	}
}

fn package(root string, output string) ! {
	docbook := output + '/usr/share/xml/docbook'
	os.mkdir_all(docbook)!
	for version in versions {
		os.cp_all(root + '/xml-dtd-' + version, docbook + '/xml-dtd-' + version, false)!
	}
	os.cp(root + '/docbook-catalog.xml', docbook + '/catalog.xml')!
	os.mkdir_all(output + '/usr/share/licenses/docbook-xml')!
	os.cp(root + '/xml-dtd-4.5/docbookx.dtd', output + '/usr/share/licenses/docbook-xml/docbookx.dtd')!
}

fn run() ! {
	if os.args.len !in [3, 4] {
		return error('usage: docbook-xml-tool prepare|check ROOT | package ROOT DESTDIR')
	}
	root := os.abs_path(os.args[2])
	match os.args[1] {
		'prepare' { prepare(root)! }
		'check' { check(root)! }
		'package' {
			if os.args.len != 4 { return error('package requires DESTDIR') }
			package(root, os.abs_path(os.args[3]))!
		}
		else { return error('unknown action') }
	}
}

fn main() {
	run() or {
		eprintln(err)
		exit(1)
	}
}
