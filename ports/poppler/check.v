module main

import os
import stbi

fn executable(name string) string {
	matches := os.walk_ext('build', '').filter(os.base(it) == name && os.is_file(it))
	assert matches.len == 1, 'expected one target executable: ' + name
	return os.abs_path(matches[0])
}

fn checked(name string, args []string) string {
	r := os.exec(['timeout', '180s', 'vinix-run', '--library-path',
		'build:build/qt6/src:build/glib:build/cpp', executable(name), ...args])
	print(r.output)
	assert r.exit_code == 0, 'target PDF check failed: ' + name
	return r.output
}

fn fixture() ! {
	stream := 'q\n1 0 0 rg\n16 16 32 24 re f\nQ\nBT\n/F1 12 Tf\n16 70 Td\n(Vinix PDF fixture) Tj\nET\n'
	objects := ['<< /Type /Catalog /Pages 2 0 R >>', '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
		'<< /Type /Page /Parent 2 0 R /MediaBox [0 0 128 96] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>',
		'<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
		'<< /Length ${stream.len} >>\nstream\n' + stream + 'endstream']
	mut pdf := '%PDF-1.4\n'
	mut offsets := []int{}
	for i, object in objects {
		offsets << pdf.len
		pdf += '${i + 1} 0 obj\n' + object + '\nendobj\n'
	}
	xref := pdf.len
	pdf += 'xref\n0 6\n0000000000 65535 f \n'
	for offset in offsets {
		value := offset.str()
		pdf += '0'.repeat(10 - value.len) + value + ' 00000 n \n'
	}
	pdf += 'trailer\n<< /Size 6 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n'
	os.write_file('fixture.pdf', pdf)!
}

fn pixels(data []u8, channels int) {
	assert channels in [3, 4] && data.len == 128 * 96 * channels
	red := (68 * 128 + 32) * channels
	white := (80 * 128 + 100) * channels
	assert data[red] > 245 && data[red + 1] < 10 && data[red + 2] < 10
	assert data[white..white + 3].all(it > 245)
	if channels == 4 {
		assert data[red + 3] > 245 && data[white + 3] > 245
	}
}

fn check_png(path string) ! {
	image := stbi.load(path)!
	defer { image.free() }
	assert image.width == 128 && image.height == 96 && image.nr_channels == 4
	pixels(unsafe { image.data.vbytes(image.width * image.height * image.nr_channels) }, 4)
}

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root) && os.is_dir(root + '/usr/share/fonts/dejavu')
	os.mkdir_all('font-cache')!
	font_dir := (root + '/usr/share/fonts/dejavu').replace('&', '&amp;').replace('<', '&lt;')
	cache := os.abs_path('font-cache').replace('&', '&amp;').replace('<', '&lt;')
	os.write_file('fixture-fonts.conf', '<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd">\n' +
		'<fontconfig><dir>' + font_dir + '</dir><cachedir>' + cache + '</cachedir></fontconfig>\n')!
	os.setenv('FONTCONFIG_FILE', os.abs_path('fixture-fonts.conf'), true)
	os.setenv('FONTCONFIG_PATH', os.getwd(), true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	os.setenv('TZ', 'UTC', true)
	fixture()!
	info := checked('pdfinfo', ['fixture.pdf'])
	assert info.split_into_lines().any(it.fields() == ['Pages:', '1'])
	checked('pdftotext', ['-layout', 'fixture.pdf', 'extracted.txt'])
	assert os.read_file('extracted.txt')!.trim_space() == 'Vinix PDF fixture'
	checked('pdftoppm', ['-r', '72', '-singlefile', 'fixture.pdf', 'splash'])
	ppm := os.read_bytes('splash.ppm')!
	header := 'P6\n128 96\n255\n'.bytes()
	assert ppm.len == header.len + 128 * 96 * 3 && ppm[..header.len] == header
	pixels(ppm[header.len..], 3)
	for backend in ['splash', 'qpainter'] {
		image := 'test-render-to-file0.png'
		if os.exists(image) { os.rm(image)! }
		args := if backend == 'qpainter' { ['fixture.pdf', '-qpainter'] } else { ['fixture.pdf'] }
		checked('test-render-to-file-qt6', args)
		check_png(image)!
		os.mv(image, 'qt-' + backend + '.png')!
	}
	for name in ['check_qt6_goostring', 'check_qt6_utf_conversion'] {
		output := checked(name, [])
		assert output.contains('PASS   :') && !output.contains('SKIP   :')
	}
	println('Poppler extracted PDF text and rendered verified RGB pixels through CLI, Qt Splash and Qt QPainter')
}
