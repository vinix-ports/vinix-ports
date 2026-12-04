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
	assert length > 0 && length < buffer.len, 'invalid formatted chip-name length: ' + length.str()
	printed := buffer[..length].bytestr()
	assert length == name.len && printed == name, 'chip-name roundtrip: expected "' + name + '" got "' + printed + '" (' + length.str() + ')'
}

fn main() {
	for name in ['tmp102-i2c-2-48', 'lm78-i2c-10-5e', 'vinixspi-spi-3-7', 'vinixhid-hid-4-1'] {
		roundtrip(name)
	}
	// Parsing an ISA selector leaves a wildcard bus number. Formatting accepts
	// concrete detected chips only, so the public API must reject that selector.
	mut selector := C.sensors_chip_name{}
	assert C.sensors_parse_chip_name(c'coretemp-isa-0000', &selector) == 0
	defer { C.sensors_free_chip_name(&selector) }
	mut buffer := []u8{len: 128}
	assert C.sensors_snprintf_chip_name(&char(buffer.data), usize(buffer.len), &selector) < 0
	mut invalid := C.sensors_chip_name{}
	assert C.sensors_parse_chip_name(c'vinix-notabus-zzzz', &invalid) < 0
	println('libsensors chip-name parsing, formatting and invalid-name rejection passed; hardware readings are not qualified')
}
