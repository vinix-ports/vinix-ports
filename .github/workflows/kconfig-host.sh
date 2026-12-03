#!/usr/bin/env bash
set -euo pipefail

state="$RUNNER_TEMP/kconfig-host"
qt="$RUNNER_TEMP/qt-host/build"
version=6.32.0
source_dir="$state/kconfig-$version"
build="$state/build"
mkdir -p "$state/tmp" "$state/lib/cmake/KF6Config"
export TMPDIR="$state/tmp"
if [[ ! -s "$state/kconfig-$version.tar.xz" ]]; then
  curl -fsSL --retry 3 "https://download.kde.org/stable/frameworks/6.32/kconfig-$version.tar.xz" \
    -o "$state/kconfig-$version.tar.xz.part"
  printf '%s  %s\n' 5ec91eeb6b02db8a8c2e31e3ffdd85165bfa815729a45ca11922369098fd3fcf \
    "$state/kconfig-$version.tar.xz.part" | sha256sum --strict -c -
  mv "$state/kconfig-$version.tar.xz.part" "$state/kconfig-$version.tar.xz"
fi
printf '%s  %s\n' 5ec91eeb6b02db8a8c2e31e3ffdd85165bfa815729a45ca11922369098fd3fcf \
  "$state/kconfig-$version.tar.xz" | sha256sum --strict -c -
if [[ ! -s "$state/extra-cmake-modules-$version.tar.xz" ]]; then
  curl -fsSL --retry 3 "https://download.kde.org/stable/frameworks/6.32/extra-cmake-modules-$version.tar.xz" \
    -o "$state/extra-cmake-modules-$version.tar.xz.part"
  printf '%s  %s\n' 305f4e2b82eb073be6ac3e50ace85578b3c0c409be262ccc51d445449e3d9312 \
    "$state/extra-cmake-modules-$version.tar.xz.part" | sha256sum --strict -c -
  mv "$state/extra-cmake-modules-$version.tar.xz.part" "$state/extra-cmake-modules-$version.tar.xz"
fi
printf '%s  %s\n' 305f4e2b82eb073be6ac3e50ace85578b3c0c409be262ccc51d445449e3d9312 \
  "$state/extra-cmake-modules-$version.tar.xz" | sha256sum --strict -c -
if [[ ! -s "$source_dir/CMakeLists.txt" ]]; then
  tar -xf "$state/kconfig-$version.tar.xz" -C "$state"
fi
if [[ ! -s "$state/extra-cmake-modules-$version/CMakeLists.txt" ]]; then
  tar -xf "$state/extra-cmake-modules-$version.tar.xz" -C "$state"
fi
env -u CFLAGS -u CXXFLAGS -u LDFLAGS -u CC -u CXX \
  cmake -S "$state/extra-cmake-modules-$version" -B "$state/ecm-build" -G Ninja \
    "-DCMAKE_INSTALL_PREFIX=$state/ecm" -DBUILD_DOC=OFF -DBUILD_TESTING=OFF
cmake --install "$state/ecm-build"
cmake --build "$qt" --target Xml --parallel 2
if ! grep -Fq 'export(EXPORT KF6ConfigCompilerTargets' "$source_dir/CMakeLists.txt"; then
  printf '\nexport(EXPORT KF6ConfigCompilerTargets FILE "%s/lib/cmake/KF6Config/KF6ConfigCompilerTargets.cmake" NAMESPACE KF6::)\n' \
    "$state" >> "$source_dir/CMakeLists.txt"
fi
# These switches apply only to the native code generator. The target recipe
# builds the complete GUI, D-Bus and QML libraries.
env -u CFLAGS -u CXXFLAGS -u LDFLAGS -u CC -u CXX -u QT_HOST_PATH \
  cmake -S "$source_dir" -B "$build" -G Ninja -DCMAKE_BUILD_TYPE=Release \
    "-DQt6_DIR=$qt/lib/cmake/Qt6" "-DECM_DIR=$state/ecm/share/ECM/cmake" \
    "-DQt6LinguistTools_DIR=$qt/lib/cmake/Qt6LinguistTools" \
    -DBUILD_TESTING=OFF -DBUILD_QCH=OFF -DKCONFIG_USE_GUI=OFF \
    -DKCONFIG_USE_QML=OFF -DUSE_DBUS=OFF
cmake --build "$build" --target kconfig_compiler --parallel 2
compiler="$build/bin/kconfig_compiler_kf6"
[[ "$("$compiler" --version)" == "kconfig_compiler $version" ]]
mkdir -p "$state/probe"
"$compiler" -d "$state/probe" \
  "$source_dir/autotests/kconfig_compiler/test1.kcfg" \
  "$source_dir/autotests/kconfig_compiler/test1.kcfgc"
test -s "$state/probe/test1.h"
test -s "$state/probe/test1.cpp"
test -s "$state/lib/cmake/KF6Config/KF6ConfigCompilerTargets.cmake"
printf 'Native KConfig compiler %s generated the upstream test fixture\n' "$version"
