#!/usr/bin/env bash
set -euo pipefail

work="$(mktemp -d "$RUNNER_TEMP/repack-vpac-runtime.XXXXXX")"
trap 'rm -rf -- "$work"' EXIT
cd "$GITHUB_WORKSPACE"
archive_bundle="$RUNNER_TEMP/vpac-runtime-inputs.tar"
compiler="$RUNNER_TEMP/host-tools/vinix-host-tools-ubuntu-24.04-x86_64.tar.zst"
tar --zstd -C "$work" -xf "$compiler" v
"$work/v/v" -cc gcc -gc none -o "$work/repack" tools/repack-public-modes.v
"$work/v/v" -cc gcc -gc none -o "$work/archive-pages" tests/archive-pages.v

while IFS=$'\t' read -r name version arch sha recipe_sha release_version release_recipe_sha; do
  [[ "$name" =~ ^[a-z0-9][a-z0-9.-]*$ && "$version" =~ ^[0-9][A-Za-z0-9._+]*-[1-9][0-9]*$ ]]
  [[ "$arch" == x86_64 || "$arch" == aarch64 || "$arch" == any ]]
  [[ "$sha" =~ ^[0-9a-f]{64}$ && "$recipe_sha" =~ ^[0-9a-f]{64}$ ]]
  archive="$name-$version-$arch.pkg.tar.zst"
  original="$work/$archive"
  source="$name"
  [[ "$name" != mesa-gallium-sdk ]] || source=mesa
  recipe="ports/$source/PKGBUILD.vile"
  tar -xOf "$archive_bundle" "$arch/$archive" > "$original"
  flags=(--packager-only)
  if [[ -z "$release_version" ]]; then
    release_version="$version"
    sed '/^  #:packager, "diviocity <diviocity@vlang.io>",$/d' "$recipe" > "$work/old-recipe.vile"
  elif [[ "$REUSE_MANIFEST" == release-recipes/x11-variants-reuse.tsv ]]; then
    [[ "$release_version" =~ ^[0-9][A-Za-z0-9._+]*-[1-9][0-9]*$ && "$release_recipe_sha" =~ ^[0-9a-f]{64}$ ]]
    tar -xOf "$archive_bundle" "$arch/$name-old.vile" > "$work/old-recipe.vile"
    flags=(--x11-reuse)
  else
    [[ "$REUSE_MANIFEST" == release-recipes/desktop-compiler-reuse.tsv && "$name" =~ ^gcc(-libs)?$ ]]
    tar -xOf "$archive_bundle" "$arch/$name-old.vile" > "$work/old-recipe.vile"
    flags=(--desktop-compiler)
  fi
  printf 'package\tversion\tsource_recipe\tstatus\tarchive\tarchive_sha256\trecipe_sha256\trelease_version\trelease_recipe_sha256\n' > "$work/coverage.tsv"
  printf '%s\t%s\t%s\tverified\t%s\t%s\t%s\t%s\t%s\n' "$name" "$version" "$source" "$original" "$sha" "$recipe_sha" "$release_version" "${release_recipe_sha:-$recipe_sha}" >> "$work/coverage.tsv"
  runner_arch="$arch"
  [[ "$arch" != any ]] || runner_arch=x86_64
  output="$RUNNER_TEMP/reuse-packages-$runner_arch/$name"
  "$work/repack" "$arch" "$name" "$work/coverage.tsv" "$work/old-recipe.vile" "$recipe" "$output" "${flags[@]}"
  "$work/archive-pages" "$runner_arch" "$output/$name-$release_version-$arch.pkg.tar.zst"
  mv -- "$output/$name.sha256" "$output/SHA256SUMS"
  rm -- "$original"
done < <(tail -n +2 "$REUSE_MANIFEST")
