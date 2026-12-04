module main

import os

fn checked(args []string) string {
	r := os.exec(args)
	print(r.output)
	assert r.exit_code == 0, 'Phonon consumer check failed: ' + args.str()
	return r.output
}

fn main() {
	// Exercise the installed CMake exports and actual Qt 6 library. This
	// checks source semantics; media playback requires a separate backend.
	stage := os.abs_path('check-stage')
	checked(['env', 'DESTDIR=' + stage, 'cmake', '--install', 'build'])
	os.mkdir_all('check-source')!
	os.write_file('check-source/CMakeLists.txt', 'cmake_minimum_required(VERSION 3.30)
project(PhononConsumer LANGUAGES CXX)
find_package(Phonon4Qt6 4.12.0 EXACT REQUIRED)
add_executable(check-phonon probe.cpp)
target_link_libraries(check-phonon PRIVATE Phonon::phonon4qt6)
')!
	os.write_file('check-source/probe.cpp', '#include <phonon/MediaSource>
#include <phonon/phononnamespace.h>
#include <QCoreApplication>
#include <QFile>
#include <QFileInfo>
#include <QUrl>
#include <cstdio>
#include <cstring>
int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    if (std::strcmp(Phonon::phononVersion(), "4.12.0") != 0) return 1;
    Phonon::MediaSource empty;
    if (empty.type() != Phonon::MediaSource::Empty) return 2;
    QFile file("local-media.bin");
    if (!file.open(QIODevice::WriteOnly) || file.write("fixture", 7) != 7) return 3;
    file.close();
    const QUrl local = QUrl::fromLocalFile(QFileInfo(file).absoluteFilePath());
    Phonon::MediaSource source(local);
    if (source.type() != Phonon::MediaSource::Url || source.url() != local) return 4;
    Phonon::MediaSource copy(source);
    if (!(copy == source) || copy.url() != local) return 5;
    const QUrl remote("https://example.invalid/media.ogg");
    source = Phonon::MediaSource(remote);
    if (source.url() != remote || copy.url() != local) return 6;
    std::puts("PHONON QT6 VERSION AND MEDIA SOURCE COPY PASS");
    return 0;
}
')!
	checked(['vinix-cmake', 'check-source', 'check-build', '-DPhonon4Qt6_DIR=' + stage +
		'/usr/lib/cmake/phonon4qt6', '-DCMAKE_EXE_LINKER_FLAGS=-Wl,--eh-frame-hdr'])
	checked(['cmake', '--build', 'check-build', '--parallel', '2'])
	out := checked(['timeout', '30s', 'vinix-run', '--library-path', stage + '/usr/lib',
		'check-build/check-phonon'])
	assert out.contains('PHONON QT6 VERSION AND MEDIA SOURCE COPY PASS')
}
