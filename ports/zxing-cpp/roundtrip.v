module main

#flag -DZXING_EXPERIMENTAL_API
#flag -lZXing
#include "ZXingC.h"

fn C.ZXing_CreatorOptions_new(format int) voidptr
fn C.ZXing_CreatorOptions_delete(options voidptr)
fn C.ZXing_CreateBarcodeFromText(data &char, size int, options voidptr) voidptr
fn C.ZXing_Barcode_delete(barcode voidptr)
fn C.ZXing_Barcode_isValid(barcode voidptr) bool
fn C.ZXing_Barcode_text(barcode voidptr) &char
fn C.ZXing_Barcode_format(barcode voidptr) int
fn C.ZXing_WriterOptions_new() voidptr
fn C.ZXing_WriterOptions_delete(options voidptr)
fn C.ZXing_WriterOptions_setScale(options voidptr, scale int)
fn C.ZXing_WriteBarcodeToImage(barcode voidptr, options voidptr) voidptr
fn C.ZXing_Image_delete(image voidptr)
fn C.ZXing_Image_data(image voidptr) &u8
fn C.ZXing_Image_width(image voidptr) int
fn C.ZXing_Image_height(image voidptr) int
fn C.ZXing_Image_format(image voidptr) int
fn C.ZXing_ImageView_new(data &u8, width int, height int, format int, row_stride int, pixel_stride int) voidptr
fn C.ZXing_ImageView_delete(image voidptr)
fn C.ZXing_ReadBarcodes(image voidptr, options voidptr) voidptr
fn C.ZXing_Barcodes_delete(barcodes voidptr)
fn C.ZXing_Barcodes_size(barcodes voidptr) int
fn C.ZXing_Barcodes_at(barcodes voidptr, index int) voidptr
fn C.ZXing_free(data voidptr)

fn roundtrip(format int, text string) {
	creator := C.ZXing_CreatorOptions_new(format)
	assert creator != unsafe { nil }
	defer { C.ZXing_CreatorOptions_delete(creator) }
	barcode := C.ZXing_CreateBarcodeFromText(&char(text.str), text.len, creator)
	assert barcode != unsafe { nil } && C.ZXing_Barcode_isValid(barcode)
	defer { C.ZXing_Barcode_delete(barcode) }
	options := C.ZXing_WriterOptions_new()
	assert options != unsafe { nil }
	defer { C.ZXing_WriterOptions_delete(options) }
	C.ZXing_WriterOptions_setScale(options, 4)
	image := C.ZXing_WriteBarcodeToImage(barcode, options)
	assert image != unsafe { nil }
	defer { C.ZXing_Image_delete(image) }
	view := C.ZXing_ImageView_new(C.ZXing_Image_data(image), C.ZXing_Image_width(image),
		C.ZXing_Image_height(image), C.ZXing_Image_format(image), 0, 0)
	assert view != unsafe { nil }
	defer { C.ZXing_ImageView_delete(view) }
	decoded := C.ZXing_ReadBarcodes(view, unsafe { nil })
	assert decoded != unsafe { nil } && C.ZXing_Barcodes_size(decoded) == 1
	defer { C.ZXing_Barcodes_delete(decoded) }
	result := C.ZXing_Barcodes_at(decoded, 0)
	assert C.ZXing_Barcode_isValid(result) && C.ZXing_Barcode_format(result) == format
	message := C.ZXing_Barcode_text(result)
	assert message != unsafe { nil }
	defer { C.ZXing_free(message) }
	assert unsafe { message.vstring() } == text
	println('ZXing target barcode roundtrip passed: ' + text)
}

fn main() {
	roundtrip(C.ZXing_BarcodeFormat_QRCode, 'Vinix QR roundtrip')
	roundtrip(C.ZXing_BarcodeFormat_DataMatrix, 'Vinix Data Matrix roundtrip')
	roundtrip(C.ZXing_BarcodeFormat_Code128, 'Vinix Code128 roundtrip')
	white := []u8{len: 256 * 256, init: 255}
	view := C.ZXing_ImageView_new(white.data, 256, 256, C.ZXing_ImageFormat_Lum, 0, 0)
	assert view != unsafe { nil }
	defer { C.ZXing_ImageView_delete(view) }
	decoded := C.ZXing_ReadBarcodes(view, unsafe { nil })
	assert decoded != unsafe { nil } && C.ZXing_Barcodes_size(decoded) == 0
	defer { C.ZXing_Barcodes_delete(decoded) }
	println('ZXing target blank-image negative control passed')
}
