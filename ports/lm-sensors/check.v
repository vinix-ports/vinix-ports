module main

#flag -lsensors
#include <sensors.h>

@[typedef]
struct C.sensors_bus_id {
	type i16
	nr   i16
}

@[typedef]
struct C.sensors_chip_name {
	prefix &char
	bus    C.sensors_bus_id
	addr   int
	path   &char
}

fn C.sensors_parse_chip_name(name &char, chip &C.sensors_chip_name) int
fn C.sensors_free_chip_name(chip &C.sensors_chip_name)
fn C.sensors_snprintf_chip_name(buffer &char, length usize, chip &C.sensors_chip_name) int

fn roundtrip(name string) {
	mut chip := C.sensors_chip_name{}
	assert C.sensors_parse_chip_name(name.str, &chip) == 0
	defer { C.sensors_free_chip_name(&chip) }
	mut buffer := []u8{len: 128}
	length := C.sensors_snprintf_chip_name(&char(buffer.data), usize(buffer.len), &chip)
	assert length == name.len && buffer[..length].bytestr() == name
}

fn main() {
	for name in ['coretemp-isa-0000', 'nct6775-isa-0290', 'tmp102-i2c-2-48', 'acpitz-acpi-0'] {
		roundtrip(name)
	}
	mut invalid := C.sensors_chip_name{}
	assert C.sensors_parse_chip_name(c'vinix-notabus-zzzz', &invalid) < 0
	println('libsensors chip-name parsing, formatting and invalid-name rejection passed; hardware readings are not qualified')
}
