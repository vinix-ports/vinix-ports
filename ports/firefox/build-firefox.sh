#!/bin/sh
set -eu

source_dir=$1
mozconfig=$2
shift 2
root=${VPAC_MAKEPKG_ROOT:?Set VPAC_MAKEPKG_ROOT to the Vinix SDK}
arch=${VPAC_TARGET_ARCH:?Set VPAC_TARGET_ARCH}
export VINIX_FIREFOX_HOST="$(uname -m)-unknown-linux-gnu"
export VINIX_FIREFOX_TARGET="$arch-unknown-linux-musl"

# Clang uses the target package's C++ headers, libgcc and startup objects.
gcc_dir=$(find "$root/usr/lib/gcc/$arch-linux-musl" -name crtbeginT.o -printf '%h\n' | sort -V | tail -n 1)
test -n "$gcc_dir"
export CC="clang --target=$VINIX_FIREFOX_TARGET --gcc-install-dir=$gcc_dir"
export CXX="clang++ --target=$VINIX_FIREFOX_TARGET --gcc-install-dir=$gcc_dir"
export HOST_CC=clang HOST_CXX=clang++
export LDFLAGS="-Wl,-rpath-link,$root/usr/lib -Wl,-z,max-page-size=16384"
export PKG_CONFIG_LIBDIR="$root/usr/lib/pkgconfig:$root/usr/share/pkgconfig"
export PKG_CONFIG_SYSROOT_DIR="$root"
unset PKG_CONFIG_PATH
export MOZCONFIG="$mozconfig" MOZBUILD_STATE_PATH="$source_dir/.mozbuild"
export MACH_BUILD_PYTHON_NATIVE_PACKAGE_SOURCE=none
export CARGO_BUILD_JOBS=2 CARGO_NET_OFFLINE=true
# Rust's musl target defaults to a static C runtime and therefore asks for
# static GTK dependencies. Vinix packages GTK and its dependencies as shared
# libraries, just like the C++ browser; use the same dynamic runtime in Rust.
export RUSTFLAGS="${RUSTFLAGS:+$RUSTFLAGS }-C target-feature=-crt-static"
cd "$source_dir"
exec ./mach "$@"
