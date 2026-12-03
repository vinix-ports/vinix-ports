#!/usr/bin/env bash
set -euo pipefail

state="$RUNNER_TEMP/qt-host"
version=6.12.1
archive="qtbase-everywhere-src-$version.tar.xz"
checksum=cd837bb9fd631e20439a04eaa0c2f252f19ad92fdf5adf10229d0fbc2fab2d53
source_dir="$state/qtbase-everywhere-src-$version"
build="$state/build"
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
if [[ ! -s "$source_dir/CMakeLists.txt" ]]; then
  tar -xf "$state/$archive" -C "$state"
fi

env -u CFLAGS -u CXXFLAGS -u LDFLAGS -u CC -u CXX \
  cmake -S "$source_dir" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    -DFEATURE_developer_build=ON -DQT_BUILD_TESTS=OFF -DQT_BUILD_EXAMPLES=OFF \
    -DBUILD_WITH_PCH=OFF -DINPUT_opengl=no -DQT_FEATURE_opengl=OFF \
    -DQT_FEATURE_xcb=OFF -DFEATURE_qtwaylandscanner=ON \
    -DQT_FEATURE_vulkan=OFF -DQT_FEATURE_dbus=ON -DQT_FEATURE_icu=OFF \
    -DQT_FEATURE_printsupport=OFF -DQT_FEATURE_sql=OFF -DQT_FEATURE_glib=OFF \
    -DQT_FEATURE_gtk3=OFF -DQT_FEATURE_wayland_client=OFF -DQT_FEATURE_wayland_server=OFF
cmake --build "$build" --target host_tools --parallel 2
[[ "$("$build/libexec/moc" --version)" == "moc $version" ]]
[[ "$("$build/libexec/rcc" --version)" == "rcc $version" ]]
[[ "$("$build/libexec/uic" --version)" == "uic $version" ]]
for tool in bin/qdbuscpp2xml bin/qdbusxml2cpp libexec/qtwaylandscanner; do
  test -x "$build/$tool"
done
