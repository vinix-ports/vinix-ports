#!/usr/bin/env bash
set -euo pipefail

work="$(mktemp -d "$RUNNER_TEMP/host-tools.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
cd "$GITHUB_WORKSPACE"
tar -C "$work" --zstd -xf "$RUNNER_TEMP/busybox-host-sources.tar.zst"
patch --batch --fuzz=0 -p1 -d "$work/vpac" -i "$PWD/ports/vpac/vinix-packager.patch"
patch --batch --fuzz=0 -p1 -d "$work/modules/nspkg" -i "$PWD/ports/vpac/vinix-landlock.patch"
compiler="$RUNNER_TEMP/host-v/v"
if [[ ! -x "$compiler" ]]; then
  mkdir -p "$RUNNER_TEMP/host-v"
  previous="$RUNNER_TEMP/previous-host-tools/vinix-host-tools-ubuntu-24.04-$(uname -m).tar.zst"
  if [[ -f "$previous" ]]; then
    tar --zstd -xOf "$previous" v/v > "$compiler"
    chmod 755 "$compiler"
  else
    make -C "$work/v" local=1 CC=gcc 'VFLAGS=-cc gcc'
    cp -- "$work/v/v" "$compiler"
  fi
fi
revision="$(git -C "$work/v" rev-parse --short=7 HEAD)"
[[ "$("$compiler" version)" == *" $revision" ]]
cp -- "$compiler" "$work/v/v"
mkdir "$work/bin"
"$work/v/v" -prod -no-prod-options -cflags '-O0' -cc gcc -no-parallel -gc boehm \
  -d dynamic_boehm -d nspkg_libcurl \
  -path "$work/vpac|$work/modules|$work/modules/vile|@vlib|@vmodules" \
  -o "$work/bin/vpac" "$work/vpac/src"

output="$RUNNER_TEMP/host-tools"
mkdir -p "$output"
mkdir "$work/source"
mv "$work/vpac" "$work/modules" "$work/source/"
cp -- ports/vpac/{vinix-packager,vinix-landlock}.patch "$work/source/"
tar -C "$work" --zstd -cf "$output/vinix-host-tools-ubuntu-24.04-$(uname -m).tar.zst" \
  bin/vpac v/v v/vlib v/thirdparty v/cmd v/v.mod v/LICENSE source
