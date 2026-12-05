module main

import os
import stbi

fn checked(args []string) string {
	r := os.exec(args)
	print(r.output)
	assert r.exit_code == 0, 'Krita functional check failed: ' + args[0]
	return r.output
}

fn export_image(stage string, input string, output string) {
	checked(['timeout', '240s', 'vinix-run', '--library-path', stage + '/usr/lib',
		stage + '/usr/bin/krita', '--nosplash', '--export', '--export-filename', os.abs_path(output),
		os.abs_path(input)])
	assert os.is_file(output) && os.file_size(output) > 0, 'Krita did not export ' + output
}

fn main() {
	root := os.getenv('VPAC_MAKEPKG_ROOT')
	assert os.is_abs_path(root) && os.is_dir(root + '/usr/share/fonts/dejavu')
	stage := os.abs_path('check-root')
	assert !os.exists(stage)
	checked(['env', 'DESTDIR=' + stage, 'cmake', '--install', 'build'])
	for dir in ['home', 'data', 'cache', 'config', 'runtime', 'font-cache'] {
		os.mkdir_all('check-state/' + dir)!
	}
	os.chmod('check-state/runtime', 0o700)!
	os.setenv('HOME', os.abs_path('check-state/home'), true)
	os.setenv('XDG_DATA_HOME', os.abs_path('check-state/data'), true)
	os.setenv('XDG_CACHE_HOME', os.abs_path('check-state/cache'), true)
	os.setenv('XDG_CONFIG_HOME', os.abs_path('check-state/config'), true)
	os.setenv('XDG_RUNTIME_DIR', os.abs_path('check-state/runtime'), true)
	os.setenv('XDG_DATA_DIRS', stage + '/usr/share:' + root + '/usr/share', true)
	os.setenv('QT_QPA_PLATFORM', 'offscreen', true)
	os.setenv('QT_PLUGIN_PATH', stage + '/usr/lib/qt6/plugins:' + root + '/usr/lib/qt6/plugins', true)
	os.setenv('QT_QPA_FONTDIR', root + '/usr/share/fonts/dejavu', true)
	os.setenv('KRITA_PLUGIN_PATH', stage + '/usr/lib/kritaplugins', true)
	os.setenv('QT_QUICK_BACKEND', 'software', true)
	os.setenv('LIBGL_ALWAYS_SOFTWARE', '1', true)
	font_dir := (root + '/usr/share/fonts/dejavu').replace('&', '&amp;').replace('<', '&lt;')
	cache := os.abs_path('check-state/font-cache').replace('&', '&amp;').replace('<', '&lt;')
	os.write_file('check-state/fonts.conf', '<?xml version="1.0"?><!DOCTYPE fontconfig SYSTEM "fonts.dtd">\n' +
		'<fontconfig><dir>' + font_dir + '</dir><cachedir>' + cache + '</cachedir></fontconfig>\n')!
	os.setenv('FONTCONFIG_FILE', os.abs_path('check-state/fonts.conf'), true)
	// Generate a known image, save it through Krita's native KRA writer, then
	// reopen it through the real KRA loader and PNG exporter. Check every pixel.
	mut pixels := []u8{len: 64 * 48 * 4}
	for y in 0 .. 48 {
		for x in 0 .. 64 {
			p := (y * 64 + x) * 4
			pixels[p] = if x < 32 { u8(224) } else { u8(32) }
			pixels[p + 1] = if y < 24 { u8(32) } else { u8(208) }
			pixels[p + 2] = 96
			pixels[p + 3] = 255
		}
	}
	stbi.stbi_write_png('check-state/input.png', 64, 48, 4, pixels.data, 64 * 4)!
	export_image(stage, 'check-state/input.png', 'check-state/document.kra')
	members := checked(['bsdtar', '-tf', 'check-state/document.kra']).split_into_lines()
	assert 'maindoc.xml' in members && 'mergedimage.png' in members && 'mimetype' in members
	assert checked(['bsdtar', '-xOf', 'check-state/document.kra', 'mimetype']).trim_space() == 'application/x-krita'
	export_image(stage, 'check-state/document.kra', 'check-state/export.png')
	image := stbi.load('check-state/export.png')!
	defer { image.free() }
	assert image.width == 64 && image.height == 48 && image.nr_channels == 4
	actual := unsafe { image.data.vbytes(64 * 48 * 4) }
	for i, expected in pixels {
		difference := int(actual[i]) - int(expected)
		assert difference >= -2 && difference <= 2, 'Krita roundtrip changed pixel component ' + i.str()
	}
	// Also open an independently authored upstream native-format fixture.
	export_image(stage, 'krita-6.0.5.1/plugins/impex/libkra/tests/data/single_layer_no_channel_flags_nontransp_def_pixel.kra',
		'check-state/upstream.png')
	upstream := stbi.load('check-state/upstream.png')!
	defer { upstream.free() }
	assert upstream.width == 100 && upstream.height == 100
	println('PASS target Krita PNG → native KRA → PNG roundtrip: all 3072 pixels, plus upstream KRA fixture')
}
