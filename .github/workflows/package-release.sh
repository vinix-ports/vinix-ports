#!/usr/bin/env bash
set -euo pipefail

release="$RUNNER_TEMP/package-release"
arches=(x86_64 aarch64)
if [[ "$PACKAGE_SET" == foundation || "$PACKAGE_NAME" == ca-certificates-bundle ]]; then
  arches=(any)
fi

package_field() {
  local field="$1"
  awk -F ' = ' -v field="$field" '
    $1 == field { value = $2; count++ }
    END { if (count != 1 || value == "") exit 1; print value }
  '
}

verify_packages() {
  local arch runner_arch archive artifact info candidate receipt recipe_digest version=
  local -a archives
  mkdir "$release"
  recipe_digest="$(sha256sum "$GITHUB_WORKSPACE/ports/$PACKAGE_NAME/PKGBUILD.vile" | cut -d ' ' -f1)"

  shopt -s nullglob
  for arch in "${arches[@]}"; do
    runner_arch="$arch"
    [[ "$arch" != any ]] || runner_arch=x86_64
    artifact="$RUNNER_TEMP/package-download/$PACKAGE_SET-packages-$runner_arch/$PACKAGE_NAME"
    if [[ "$PACKAGE_NAME" == busybox ]]; then
      artifact="$RUNNER_TEMP/package-download/busybox-package-$runner_arch"
    fi
    archives=("$artifact"/*.pkg.tar.zst)
    [[ "${#archives[@]}" == 1 ]]
    archive="${archives[0]}"
    info="$(tar --zstd -xOf "$archive" .PKGINFO)"
    [[ "$(package_field pkgname <<< "$info")" == "$PACKAGE_NAME" ]]
    [[ "$(package_field arch <<< "$info")" == "$arch" ]]
    candidate="$(package_field pkgver <<< "$info")"
    [[ "$candidate" =~ ^[0-9][A-Za-z0-9._+]*-[1-9][0-9]*$ ]]
    [[ -z "$version" || "$version" == "$candidate" ]]
    version="$candidate"
    [[ "${archive##*/}" == "$PACKAGE_NAME-$version-$arch.pkg.tar.zst" ]]
    info="$(tar --zstd -xOf "$archive" .BUILDINFO)"
    [[ "$(package_field pkgbuild_sha256sum <<< "$info")" == "$recipe_digest" ]]

    receipt="$(cd "$artifact" && sha256sum -- "${archive##*/}")"
    [[ "$receipt" == "$(cat "$artifact/SHA256SUMS")" ]]
    cp -- "$archive" "$release/"
  done
  printf 'version=%s\n' "$version" >> "$GITHUB_OUTPUT"
}

release_state() {
  local state
  state="$(gh api "repos/$PACKAGE_REPO/releases?per_page=100" --paginate --slurp)"
  jq -e --arg version "$PACKAGE_VERSION" '
    [.[][] | select(.tag_name == $version)] |
    if length <= 1 then .[0] // {} else error("duplicate release tag") end
  ' <<< "$state"
}

asset_digest() {
  local name="$1"
  jq -r --arg name "$name" '.assets[]? | select(.name == $name) | .digest // "missing"' current.json
}

verify_draft_state() {
  jq -e --arg version "$PACKAGE_VERSION" --arg commit "$GITHUB_SHA" '
    .draft and .tag_name == $version and (.body | contains("Ports commit: " + $commit + "\n")) and
    all(.assets[]; .state == "uploaded")
  ' current.json >/dev/null
}

inspect_draft() {
  local archive digest existing
  release_state > current.json
  if [[ "$(jq -r '.id // empty' current.json)" ]]; then
    verify_draft_state
    for archive in "${archives[@]}"; do
      existing="$(asset_digest "$archive")"
      digest="$(sha256sum -- "$archive" | cut -d ' ' -f1)"
      [[ -z "$existing" || "$existing" == "sha256:$digest" ]]
      if [[ "$(asset_digest "$archive.sig")" ]]; then
        gh release download "$PACKAGE_VERSION" -R "$PACKAGE_REPO" --pattern "$archive.sig"
      fi
    done
  fi
  jq -r '.id // empty' current.json > draft-id
}

sign_archives() {
  local signing_subkey="${VINIX_SIGNING_SUBKEY:?Missing signing subkey}"
  local signing_passphrase="${VINIX_SIGNING_PASSPHRASE:?Missing signing passphrase}"
  unset VINIX_SIGNING_SUBKEY VINIX_SIGNING_PASSPHRASE
  GNUPGHOME="$(mktemp -d "$RUNNER_TEMP/vinix-gpg.XXXXXX")"
  export GNUPGHOME
  trap 'gpgconf --kill gpg-agent; rm -rf -- "$GNUPGHOME"' EXIT

  local primary=43AAC57E329A02F244CCF5183EA5049413CA8DCE
  local signer=6974FF6FF55D7415FB3115BA98D2F6DA28E4BB9B
  local keyring="$GNUPGHOME/vinix-release.gpg"
  local certificate="$GITHUB_WORKSPACE/ports/vinix-keyring/vinix-release.asc"
  gpg --batch --with-colons --show-keys "$certificate" |
    awk -F: -v expected="$primary" '
      $1 == "pub" { count++ }
      $1 == "fpr" && primary == "" { primary = $10 }
      END { exit !(count == 1 && primary == expected) }
    '
  gpg --batch --output "$keyring" --dearmor "$certificate"
  printf '%s\n' "$signing_subkey" | gpg --batch --no-tty --import
  unset signing_subkey

  local archive
  for archive in "${archives[@]}"; do
    if [[ ! -f "$archive.sig" ]]; then
      printf '%s\n' "$signing_passphrase" |
        gpg --batch --no-tty --pinentry-mode loopback --passphrase-fd 0 \
          --local-user "$signer!" --output "$archive.sig" --detach-sign "$archive"
    fi
    gpgv --status-fd 1 --keyring "$keyring" "$archive.sig" "$archive" |
      awk -v expected="$signer" '$2 == "VALIDSIG" && $3 == expected { ok = 1 } END { exit !ok }'
  done
}

upload_draft() {
  local id target name digest existing
  local -a assets=("${archives[@]}")
  for name in "${archives[@]}"; do
    assets+=("$name.sig")
  done
  local -a missing=()
  id="$(cat draft-id)"
  release_state > current.json
  [[ "$(jq -r '.id // empty' current.json)" == "$id" ]]
  if [[ -z "$id" ]]; then
    target="$(gh api "repos/$PACKAGE_REPO/commits/main" --jq .sha)"
    printf 'Ports commit: %s\n\nBuild: %s/%s/actions/runs/%s\n' \
      "$GITHUB_SHA" "$GITHUB_SERVER_URL" "$GITHUB_REPOSITORY" "$GITHUB_RUN_ID" > release-notes
    gh api --method POST "repos/$PACKAGE_REPO/releases" \
      -f tag_name="$PACKAGE_VERSION" -F draft=true -f target_commitish="$target" \
      -f name="$PACKAGE_NAME $PACKAGE_VERSION" -F body=@release-notes > current.json
    id="$(jq -er .id current.json)"
  fi

  verify_draft_state
  jq -e --args '
    .assets as $assets | $ARGS.positional as $names |
    all($assets[]; .name as $name | $names | index($name) != null)
  ' "${assets[@]}" < current.json >/dev/null
  for name in "${assets[@]}"; do
    existing="$(asset_digest "$name")"
    digest="$(sha256sum -- "$name" | cut -d ' ' -f1)"
    if [[ -z "$existing" ]]; then
      missing+=("$name")
    else
      [[ "$existing" == "sha256:$digest" ]]
    fi
  done
  if (( ${#missing[@]} )); then
    gh release upload "$PACKAGE_VERSION" -R "$PACKAGE_REPO" "${missing[@]}"
  fi

  gh api "repos/$PACKAGE_REPO/releases/$id" > current.json
  verify_draft_state
  jq -e --argjson id "$id" --argjson count "${#assets[@]}" \
    '.id == $id and (.assets | length == $count)' current.json >/dev/null
  for name in "${assets[@]}"; do
    digest="$(sha256sum -- "$name" | cut -d ' ' -f1)"
    [[ "$(asset_digest "$name")" == "sha256:$digest" ]]
  done
  printf 'Staged %s %s with verified signatures.\n\n%s\n' \
    "$PACKAGE_NAME" "$PACKAGE_VERSION" "$(jq -er .html_url current.json)" >> "$GITHUB_STEP_SUMMARY"
}

if [[ "$1" == verify ]]; then
  verify_packages
  exit
fi

cd "$release"
archives=()
for arch in "${arches[@]}"; do
  archives+=("$PACKAGE_NAME-$PACKAGE_VERSION-$arch.pkg.tar.zst")
done
case "$1" in
  inspect) inspect_draft ;;
  sign) sign_archives ;;
  upload) upload_draft ;;
  *) exit 2 ;;
esac
