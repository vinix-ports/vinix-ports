#!/usr/bin/env bash
set -euo pipefail

[[ "$1" =~ ^ubuntu-24\.04-host-tools-(x86_64|aarch64)-([0-9a-f]{64})$ ]]
arch="${BASH_REMATCH[1]}"
digest="${BASH_REMATCH[2]}"
archive="vinix-host-tools-ubuntu-24.04-$arch.tar.zst"
base_url="https://github.com/vinix-ports/vpac/releases/download/host-tools-$digest"
work="$(mktemp -d "$RUNNER_TEMP/published-host-tools.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT

status="$(curl --silent --show-error --location --proto '=https' --proto-redir '=https' \
  --retry 3 --max-time 30 --write-out '%{http_code}' --output "$work/$archive.sig" \
  "$base_url/$archive.sig")"
if [[ "$status" == 404 ]]; then
  printf 'found=false\n' >> "$GITHUB_OUTPUT"
  exit
fi
[[ "$status" == 200 ]]
curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
  --retry 3 --max-time 180 --output "$work/$archive" "$base_url/$archive"
gpg --batch --dearmor --output "$work/release.gpg" "$GITHUB_WORKSPACE/ports/vinix-keyring/vinix-release.asc"
gpgv --status-fd 1 --keyring "$work/release.gpg" "$work/$archive.sig" "$work/$archive" |
  awk '$2 == "VALIDSIG" && $3 == "6974FF6FF55D7415FB3115BA98D2F6DA28E4BB9B" { ok = 1 } END { exit !ok }'
mkdir -p "$RUNNER_TEMP/host-tools"
mv -- "$work/$archive" "$RUNNER_TEMP/host-tools/"
printf 'found=true\n' >> "$GITHUB_OUTPUT"
