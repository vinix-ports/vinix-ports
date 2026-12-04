module main

import os

fn target(arguments []string) !string {
	result := os.exec(['vinix-run', '--library-path', 'build/lib', 'build/bin/exiv2', ...arguments])
	print(result.output)
	if result.exit_code != 0 { return error('target Exiv2 command failed') }
	return result.output
}

fn main() {
	assert target(['--version'])!.contains('0.28.9')
	file := os.abs_path('metadata-roundtrip.jpg')
	os.cp('exiv2-0.28.9/test/data/exiv2-canon-eos-20d.jpg', file)!
	defer { os.rm(file) or {} }
	target(['-M', 'set Exif.Image.Artist Ascii Vinix', '-M',
		'set Iptc.Application2.Caption String Vinix metadata', '-M',
		'set Xmp.xmp.CreatorTool XmpText Vinix package probe', file])!
	output := target(['-pa', file])!
	for key in ['Exif.Image.Artist', 'Iptc.Application2.Caption', 'Xmp.xmp.CreatorTool',
		'Vinix metadata', 'Vinix package probe'] {
		assert output.contains(key)
	}
	target(['-M', 'del Exif.Image.Artist', file])!
	remaining := target(['-pa', file])!
	assert !remaining.contains('Exif.Image.Artist')
	assert remaining.contains('Vinix metadata') && remaining.contains('Vinix package probe')
	invalid := os.abs_path('invalid-image')
	os.write_file(invalid, 'not an image\n')!
	defer { os.rm(invalid) or {} }
	result := os.exec(['vinix-run', '--library-path', 'build/lib', 'build/bin/exiv2', '-pa', invalid])
	print(result.output)
	assert result.exit_code == 1
	assert result.output.contains('Exiv2 exception in print action for file ' + invalid + ':')
	assert result.output.contains('corrupted image metadata')
	println('Target Exiv2 Exif/IPTC/XMP write-read-delete and invalid-image rejection passed')
}
