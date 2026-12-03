#!/usr/bin/env bash
set -euo pipefail

state="$RUNNER_TEMP/qt-linguist"
host="$RUNNER_TEMP/qt-host/build"
version=6.12.1
archive="qttools-everywhere-src-$version.tar.xz"
checksum=0d3d1a7eba32d1477f36211fb527c2c75f60cb10f3ddc41fdb804fd94147b640
mkdir -p "$state/tmp"
export TMPDIR="$state/tmp"
curl --fail --location --retry 3 \
  "https://download.qt.io/official_releases/qt/6.12/$version/submodules/$archive" \
  -o "$state/$archive"
printf '%s  %s\n' "$checksum" "$state/$archive" | sha256sum --strict -c -
tar -xf "$state/$archive" -C "$state"
env -u CFLAGS -u CXXFLAGS -u LDFLAGS -u CC -u CXX -u QT_HOST_PATH \
  cmake -S "$state/qttools-everywhere-src-$version" -B "$state/build" -G Ninja \
    -DCMAKE_BUILD_TYPE=Release "-DQt6_DIR=$host/lib/cmake/Qt6" \
    "-DCMAKE_INSTALL_PREFIX=$host" -DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF \
    -DBUILD_WITH_PCH=OFF -DQT_FEATURE_linguist=ON -DQT_FORCE_BUILD_TOOLS=ON
cmake --build "$state/build" --target \
  lcheck lconvert lrelease lrelease-pro lupdate lupdate-pro ltext2id --parallel 2
for tool in lcheck lconvert lrelease lrelease-pro lupdate lupdate-pro ltext2id; do
  test -x "$host/bin/$tool"
done
"$host/bin/lrelease" -version
"$host/bin/lupdate" -version
