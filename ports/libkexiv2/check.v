module main

import compress.zlib
import hash.crc32
import os

fn be32(value u32) []u8 {
	return [u8(value >> 24), u8(value >> 16), u8(value >> 8), u8(value)]
}

fn chunk(kind string, data []u8) []u8 {
	mut body := kind.bytes()
	body << data
	mut result := be32(u32(data.len))
	result << body
	result << be32(crc32.sum(body))
	return result
}

fn fixture(path string, title string) ! {
	packet := '<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">' +
		'<rdf:Description rdf:about="" xmlns:dc="http://purl.org/dc/elements/1.1/">' +
		'<dc:title><rdf:Alt><rdf:li xml:lang="x-default">' + title +
		'</rdf:li></rdf:Alt></dc:title></rdf:Description></rdf:RDF></x:xmpmeta>'
	mut png := [u8(137), 80, 78, 71, 13, 10, 26, 10]
	mut header := be32(2)
	header << be32(1)
	header << [u8(8), 2, 0, 0, 0]
	png << chunk('IHDR', header)
	mut metadata := 'XML:com.adobe.xmp'.bytes()
	metadata << [u8(0), 0, 0, 0, 0]
	metadata << packet.bytes()
	png << chunk('iTXt', metadata)
	png << chunk('IDAT', zlib.compress([u8(0), 0x20, 0x40, 0xf0, 0xc8, 0x30, 0x40])!)
	png << chunk('IEND', []u8{})
	os.write_file_array(path, png)!
}

fn main() {
	assert !os.exists('metadata-roundtrip'), 'requires a fresh metadata test directory'
	os.mkdir('metadata-roundtrip')!
	title := 'Vinix KExiv2 image metadata roundtrip'
	image := os.abs_path('metadata-roundtrip/fixture.png')
	fixture(image, title)!
	if os.args[1..] == ['--fixture-only'] {
		println(image)
		return
	}
	files := os.walk_ext('build', '').filter(os.is_file(it))
	programs := files.filter(os.base(it) == 'readimagewritexmpsidecar')
	assert programs.len == 1, 'requires the actual upstream image-to-XMP utility'
	mut libraries := []string{}
	for path in files.filter(os.base(it).contains('.so')) {
		dir := os.dir(os.abs_path(path))
		if dir !in libraries { libraries << dir }
	}
	before := os.read_bytes(image)!
	for input in [image, image + '.xmp'] {
		r := os.exec(['vinix-run', '--library-path', libraries.join(':'), os.abs_path(programs[0]),
			input])
		print(r.output)
		assert r.exit_code == 0, 'upstream KExiv2 utility failed'
		output := os.read_file(input + '.xmp')!
		assert output.contains(title) && output.contains('http://purl.org/dc/elements/1.1/'), 'actual KExiv2 load/save lost the seeded Dublin Core title'
	}
	assert os.read_bytes(image)! == before, 'sidecar-only operation modified the image'
	println('Actual upstream KExiv2 PNG-to-XMP and XMP-to-XMP metadata roundtrips passed; image bytes preserved')
}
