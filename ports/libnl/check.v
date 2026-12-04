module main

#flag -lnl-route-3 -lnl-3
#include <sys/socket.h>
#include <netlink/addr.h>
#include <netlink/route/link.h>

struct C.nl_addr {}

struct C.rtnl_link {}

fn C.nl_addr_parse(text &char, family int, address &&C.nl_addr) int
fn C.nl_addr2str(address &C.nl_addr, buffer &char, length usize) &char
fn C.nl_addr_get_prefixlen(address &C.nl_addr) u32
fn C.nl_addr_cmp(first &C.nl_addr, second &C.nl_addr) int
fn C.nl_addr_put(address &C.nl_addr)
fn C.rtnl_link_alloc() &C.rtnl_link
fn C.rtnl_link_put(link &C.rtnl_link)
fn C.rtnl_link_set_name(link &C.rtnl_link, name &char)
fn C.rtnl_link_get_name(link &C.rtnl_link) &char

fn address_roundtrip(text string, family int, prefix u32) {
	mut address := unsafe { &C.nl_addr(nil) }
	assert C.nl_addr_parse(text.str, family, &address) == 0
	assert address != unsafe { nil } && C.nl_addr_get_prefixlen(address) == prefix
	defer { C.nl_addr_put(address) }
	mut buffer := []u8{len: 128}
	printed := C.nl_addr2str(address, &char(buffer.data), usize(buffer.len))
	assert printed != unsafe { nil }
	mut reopened := unsafe { &C.nl_addr(nil) }
	assert C.nl_addr_parse(printed, family, &reopened) == 0 && reopened != unsafe { nil }
	defer { C.nl_addr_put(reopened) }
	assert C.nl_addr_cmp(address, reopened) == 0
}

fn main() {
	address_roundtrip('192.0.2.7/24', C.AF_INET, 24)
	address_roundtrip('2001:db8::7/64', C.AF_INET6, 64)
	mut invalid := unsafe { &C.nl_addr(nil) }
	assert C.nl_addr_parse(c'not-an-address', C.AF_INET, &invalid) < 0 && invalid == unsafe { nil }
	link := C.rtnl_link_alloc()
	assert link != unsafe { nil }
	defer { C.rtnl_link_put(link) }
	C.rtnl_link_set_name(link, c'vinix-api-test')
	assert unsafe { C.rtnl_link_get_name(link).vstring() } == 'vinix-api-test'
	println('libnl IPv4/IPv6 address roundtrips, invalid address rejection and routing object APIs passed')
}
