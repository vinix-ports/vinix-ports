#!/usr/bin/env bash
set -euo pipefail

state="$RUNNER_TEMP/qt-qml-host"
host="$RUNNER_TEMP/qt-host/build"
version=6.12.1
archive="qtdeclarative-everywhere-src-$version.tar.xz"
checksum=91853e52d7ba958bfd85ea46b5efcf4a3b28b02e7bcd0e7c97a7b797ed6d1ecc
source_dir="$state/qtdeclarative-everywhere-src-$version"
patch_file="$PWD/ports/qt6-qtdeclarative/revert-dad91592e609364231decaba771418d2d48d4910.patch"
mkdir -p "$state/tmp"
export TMPDIR="$state/tmp"
if [[ ! -s "$state/$archive" ]]; then
  curl --fail --location --retry 3 \
    "https://download.qt.io/official_releases/qt/6.12/$version/submodules/$archive" \
    -o "$state/$archive.part"
  printf '%s  %s\n' "$checksum" "$state/$archive.part" | sha256sum --strict -c -
  mv -- "$state/$archive.part" "$state/$archive"
fi
printf '%s  %s\n' "$checksum" "$state/$archive" | sha256sum --strict -c -
printf '%s  %s\n' 321b99cbbfd78aef385c7acea03e304644c717c5cc0d4369d6543e098d4f619b "$patch_file" |
  sha256sum --strict -c -
if [[ ! -s "$source_dir/CMakeLists.txt" ]]; then
  tar -xf "$state/$archive" -C "$state"
fi
if [[ ! -e "$source_dir/.vinix-cmake-patched" ]]; then
  patch --batch --forward -d "$source_dir" -p1 --input "$patch_file"
  touch "$source_dir/.vinix-cmake-patched"
fi
test -x "$host/bin/qsb"
cmake --build "$host" --target Network Widgets Concurrent Test --parallel 2
env -u CFLAGS -u CXXFLAGS -u LDFLAGS -u CC -u CXX -u QT_HOST_PATH \
  cmake -S "$source_dir" -B "$state/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release "-DQt6_DIR=$host/lib/cmake/Qt6" \
    "-DCMAKE_INSTALL_PREFIX=$host" -DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF \
    -DBUILD_WITH_PCH=OFF
cmake --build "$state/build" --target host_tools --parallel 2
for tool in libexec/qmlcachegen libexec/qmlimportscanner libexec/qmltyperegistrar; do
  test -x "$host/$tool"
done
"$host/libexec/qmlcachegen" --help
"$host/libexec/qmltyperegistrar" --version
