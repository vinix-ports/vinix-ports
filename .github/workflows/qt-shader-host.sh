#!/usr/bin/env bash
set -euo pipefail

state="$RUNNER_TEMP/qt-shader-host"
host="$RUNNER_TEMP/qt-host/build"
version=6.12.1
archive="qtshadertools-everywhere-src-$version.tar.xz"
checksum=f8c5b9c91eca0927198918c537d1b4d515f96dc9a3b178a88a1ff1d2f85c7877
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
if [[ ! -s "$state/qtshadertools-everywhere-src-$version/CMakeLists.txt" ]]; then
  tar -xf "$state/$archive" -C "$state"
fi
cmake --build "$host" --target Gui --parallel 2
env -u CFLAGS -u CXXFLAGS -u LDFLAGS -u CC -u CXX -u QT_HOST_PATH \
  cmake -S "$state/qtshadertools-everywhere-src-$version" -B "$state/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release "-DQt6_DIR=$host/lib/cmake/Qt6" \
    "-DCMAKE_INSTALL_PREFIX=$host" -DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF \
    -DBUILD_WITH_PCH=OFF
cmake --build "$state/build" --target qsb --parallel 2
test -x "$host/bin/qsb"
"$host/bin/qsb" --help
