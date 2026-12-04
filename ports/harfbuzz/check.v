module main

import os

#flag -lharfbuzz-subset -lharfbuzz
#include <hb.h>
#include <hb-subset.h>

fn C.hb_blob_create_from_file_or_fail(path &char) voidptr
fn C.hb_blob_get_length(blob voidptr) u32
fn C.hb_blob_get_data(blob voidptr, length &u32) &u8
fn C.hb_blob_destroy(blob voidptr)
fn C.hb_face_create(blob voidptr, index u32) voidptr
fn C.hb_face_reference_blob(face voidptr) voidptr
fn C.hb_face_get_glyph_count(face voidptr) u32
fn C.hb_face_destroy(face voidptr)
fn C.hb_subset_input_create_or_fail() voidptr
fn C.hb_subset_input_unicode_set(input voidptr) voidptr
fn C.hb_subset_input_destroy(input voidptr)
fn C.hb_set_add(set voidptr, codepoint u32)
fn C.hb_subset_or_fail(face voidptr, input voidptr) voidptr
fn C.hb_font_create(face voidptr) voidptr
fn C.hb_font_destroy(font voidptr)
fn C.hb_font_get_nominal_glyph(font voidptr, codepoint u32, glyph &u32) int

fn retained_glyphs(face voidptr) {
	font := C.hb_font_create(face)
	assert font != unsafe { nil }
	defer { C.hb_font_destroy(font) }
	for codepoint in 'Vinix '.runes() {
		mut glyph := u32(0)
		assert C.hb_font_get_nominal_glyph(font, u32(codepoint), &glyph) != 0 && glyph > 0
	}
	mut absent := u32(0)
	assert C.hb_font_get_nominal_glyph(font, u32(`Z`), &absent) == 0
}

fn main() {
	sdk := os.getenv('VPAC_MAKEPKG_ROOT')
	assert sdk != '', 'target SDK is required for the packaged DejaVu font'
	fonts := os.walk_ext(sdk + '/usr/share/fonts', '.ttf').filter(os.base(it) == 'DejaVuSans.ttf')
	assert fonts.len == 1, 'expected one packaged DejaVuSans.ttf'
	source := C.hb_blob_create_from_file_or_fail(fonts[0].str)
	assert source != unsafe { nil }
	defer { C.hb_blob_destroy(source) }
	face := C.hb_face_create(source, 0)
	assert face != unsafe { nil } && C.hb_face_get_glyph_count(face) > 100
	defer { C.hb_face_destroy(face) }
	input := C.hb_subset_input_create_or_fail()
	assert input != unsafe { nil }
	defer { C.hb_subset_input_destroy(input) }
	for codepoint in 'Vinix '.runes() {
		C.hb_set_add(C.hb_subset_input_unicode_set(input), u32(codepoint))
	}
	subset := C.hb_subset_or_fail(face, input)
	assert subset != unsafe { nil }
	defer { C.hb_face_destroy(subset) }
	count := C.hb_face_get_glyph_count(subset)
	assert count >= 6 && count < C.hb_face_get_glyph_count(face)
	retained_glyphs(subset)
	blob := C.hb_face_reference_blob(subset)
	defer { C.hb_blob_destroy(blob) }
	mut length := u32(0)
	data := C.hb_blob_get_data(blob, &length)
	assert length > 0 && length < C.hb_blob_get_length(source)
	os.write_file_array('subset.ttf', unsafe { data.vbytes(int(length)) })!
	reloaded := C.hb_blob_create_from_file_or_fail(c'subset.ttf')
	assert reloaded != unsafe { nil }
	defer { C.hb_blob_destroy(reloaded) }
	reopened := C.hb_face_create(reloaded, 0)
	defer { C.hb_face_destroy(reopened) }
	assert C.hb_face_get_glyph_count(reopened) == count
	retained_glyphs(reopened)
	println('HarfBuzz subset retains requested glyphs, excludes others, shrinks the font and survives file roundtrip')
}
