#!/usr/bin/env bash
set -euo pipefail

[[ "$(uname -m)" == "$VPAC_TARGET_ARCH" ]]
package_set="${1:-busybox}"
[[ "$package_set" == busybox || "$package_set" == runtime || "$package_set" == foundation ||
   "$package_set" == abi || "$package_set" == vpac || "$package_set" == desktop-tools || "$package_set" == release-network ||
   "$package_set" == desktop-system || "$package_set" == v-dev || "$package_set" == ffmpeg ||
   "$package_set" == media-base || "$package_set" == media-libraries || "$package_set" == libplacebo || "$package_set" == libass ||
   "$package_set" == media-player || "$package_set" == boot || "$package_set" == kernel-update ||
   "$package_set" == limine || "$package_set" == vinix-x11 || "$package_set" == vinix-airdrop || "$package_set" == witty ||
   "$package_set" == desktop-runtime || "$package_set" == desktop-init || "$package_set" == desktop-profile ||
   "$package_set" == native-tools || "$package_set" == optional-native || "$package_set" == m1-wifi ||
   "$package_set" == desktop-helpers || "$package_set" == browser-core || "$package_set" == browser-gtk ||
   "$package_set" == firefox || "$package_set" == browser-support || "$package_set" == archive-tools ||
   "$package_set" == gnu-tar || "$package_set" == mousepad || "$package_set" == icu ||
   "$package_set" == libjpeg-turbo || "$package_set" == libwebp || "$package_set" == javascriptcoreglib ||
   "$package_set" == vox || "$package_set" == libexif || "$package_set" == libxfce4util ||
   "$package_set" == gdk-pixbuf || "$package_set" == ristretto ||
   "$package_set" == garcon || "$package_set" == tumbler || "$package_set" == xfce4-taskmanager ||
   "$package_set" == libxres || "$package_set" == xcb-util || "$package_set" == libnotify ||
   "$package_set" == desktop-file-utils || "${REQUESTED_PACKAGE_SET:-}" == xfce ||
   "${REQUESTED_PACKAGE_SET:-}" == kde ]]
cd "$GITHUB_WORKSPACE"
if [[ -n "${KDE_RESUME_RUN:-}" ]]; then
  [[ "$package_set" == plasma-workspace && "${REQUESTED_PACKAGE_SET:-}" == kde &&
     "$KDE_RESUME_RUN" =~ ^[0-9]+$ ]]
fi
if [[ "$package_set" =~ ^llvm(17|18|19|20|21|22|23)$ ]]; then
  # Fixed paths let a saved object tree retain its exact sysroot and tool paths.
  work="$RUNNER_TEMP/llvm-build-$package_set"
  [[ ! -e "$work" ]]
elif [[ "$package_set" == plasma-workspace || "$package_set" == plasma-desktop ]]; then
  # Keep SDK paths stable so compiler-cache entries survive separate runs.
  work="$RUNNER_TEMP/kde-build-$package_set"
  [[ ! -e "$work" ]]
else
  work="$(mktemp -d "$RUNNER_TEMP/busybox-build.XXXXXX")"
fi
mkdir -p "$work/bin" "$work/manifests"
export PATH="$work/bin:$work/v:$PATH"

tar -C "$work" --zstd -xf "$RUNNER_TEMP/host-tools/vinix-host-tools-ubuntu-24.04-$VPAC_TARGET_ARCH.tar.zst"
v -cc gcc -gc none -o "$work/bin/archive-pages" tests/archive-pages.v
v -cc gcc -gc none -o "$work/bin/feed" tests/feed.v
if [[ "${REQUESTED_PACKAGE_SET:-}" == kde && "${NEEDS_QT_HOST:-false}" == true ]]; then
  v -cc gcc -gc none -o "$work/bin/export-paths" tests/kde/export-paths.v
fi

declare -A archives
build_package() {
  local name="$1" manifest="$work/manifests/$1"
  local -a packages
  vpac --native-build "$PWD/ports/$name/PKGBUILD.vile" "$manifest"
  mapfile -t packages < "$manifest"
  local -a outputs=("$name")
  if [[ "$name" == mpv ]]; then
    outputs+=(libmpv)
  fi
  if [[ "${#packages[@]}" != "${#outputs[@]}" ]]; then
    printf 'Expected %s archives for %s\n' "${#outputs[@]}" "$name" >&2
    return 1
  fi
  local archive output
  for archive in "${packages[@]}"; do
    [[ -f "$archive" ]]
    output=$(bsdtar -xOf "$archive" .PKGINFO | awk -F ' = ' '$1 == "pkgname" {print $2}')
    [[ " ${outputs[*]} " == *" $output "* && -n "$output" && ! -v 'archives[$output]' ]]
    archives["$output"]="$archive"
  done
}

install_sdk() {
  local stage="$1" name
  shift
  local -a packages=()
  local -a install_flags=(--fakeroot)
  if [[ "$stage" == firefox || "$stage" == archive-tools || "$stage" == mousepad-sdk || "$stage" == mousepad-app ||
        "$stage" == vox || "$stage" == ristretto-* || "$stage" == desktop-candidates ]]; then
    install_flags+=(--build-sdk)
  fi
  for name in "$@"; do
    packages+=("${archives[$name]}")
  done

  feed publish "$work/keys" "$work/feed-$stage" "$VPAC_TARGET_ARCH" "${packages[@]}"
  feed install "$work/keys" "$work/feed-$stage" "$VPAC_TARGET_ARCH" "$work/sdk-$stage" "${install_flags[@]}" "$@"
  export VPAC_MAKEPKG_ROOT="$work/sdk-$stage/root"
  export VPAC_MAKEPKG_DB="$work/sdk-$stage/db"
}

collect_package() {
  local name="$1" archive="${archives[$1]}"
  local output="$RUNNER_TEMP/$name-package"
  if [[ "$package_set" != busybox ]]; then
    output="$RUNNER_TEMP/$package_set-packages/$name"
  fi
  archive-pages "$VPAC_TARGET_ARCH" "$archive"
  if [[ "${REQUESTED_PACKAGE_SET:-}" == kde && "${NEEDS_QT_HOST:-false}" == true ]]; then
    export-paths "$archive"
  fi
  mkdir -p "$output"
  cp -- "$archive" "$output/"
  (cd "$output" && sha256sum -- "${archive##*/}" > SHA256SUMS)
}

restore_mpv_packages() {
  local name archive receipt
  local expected_recipe
  expected_recipe=$(sha256sum ports/mpv/PKGBUILD.vile | cut -d ' ' -f1)
  for name in mpv libmpv; do
    archive="$RUNNER_TEMP/media-player-inputs/$name/$name-0.39.0-1-$VPAC_TARGET_ARCH.pkg.tar.zst"
    receipt="$(cd "$(dirname "$archive")" && sha256sum -- "${archive##*/}")"
    [[ "$receipt" == "$(cat "$(dirname "$archive")/SHA256SUMS")" ]]
    bsdtar -xOf "$archive" .BUILDINFO | grep -Fx "pkgbuild_sha256sum = $expected_recipe"
    archives["$name"]="$archive"
  done
}

restore_browser_package() {
  local name="$1" input="$RUNNER_TEMP/browser-inputs/$1"
  local archive checksum recipe
  local -a candidates=("$input/"*.pkg.tar.zst)
  [[ "${#candidates[@]}" == 1 && -f "${candidates[0]}" ]]
  archive="${candidates[0]}"
  checksum=$(cd "$input" && sha256sum -- "${archive##*/}")
  [[ "$checksum" == "$(cat "$input/SHA256SUMS")" ]]
  recipe=$(sha256sum "ports/$name/PKGBUILD.vile" | cut -d ' ' -f1)
  bsdtar -xOf "$archive" .BUILDINFO | grep -Fx "pkgbuild_sha256sum = $recipe" >/dev/null
  archives["$name"]="$archive"
}

setup_sdk_cxx() {
  local version triple headers runtime link="$work/cxx-link"
  version=$(awk -F '\t' '$1 == "gcc" {print $3}' index.tsv)
  version="${version%-*}"
  triple="$VPAC_TARGET_ARCH-linux-musl"
  headers="$VPAC_MAKEPKG_ROOT/usr/include/c++/$version"
  runtime="$VPAC_MAKEPKG_ROOT/usr/lib/gcc/$triple/$version"
  [[ -f "$headers/$triple/bits/c++config.h" && -f "$runtime/libgcc_eh.a" ]]
  # Keep compiler intrinsics, including arm_neon.h, matched to the host driver.
  mkdir "$link"
  ln -s "$runtime/"*.a "$runtime/"*.o "$link/"
  export CXXFLAGS="-B$link/ -isystem $headers -isystem $headers/$triple -isystem $headers/backward"
}

cache_vendetta_source() {
  local url=https://gitly.divio.city/me/vendetta
  local revision=d81505db14fa82ca3fd312aab073a648c7b38fbc
  local attempt
  if [[ -d "$RUNNER_TEMP/vendetta-source/vendetta/.git" ]]; then
    cp -a -- "$RUNNER_TEMP/vendetta-source/vendetta" "$work/vendetta"
    git -C "$work/vendetta" fsck --strict --no-reflogs
  else
    git init --quiet "$work/vendetta"
    for attempt in 1 2 3; do
      if timeout --kill-after=5s 45s git -C "$work/vendetta" -c http.version=HTTP/1.1 \
        fetch --quiet --no-tags --depth=1 "$url" "$revision"; then
        break
      fi
    done
  fi
  git -C "$work/vendetta" checkout --quiet --detach "$revision"
}

load_released_packages() {
  local name selected repository version arch filename base_url suffix
  gpg --batch --dearmor --output "$work/release.gpg" ports/vinix-keyring/vinix-release.asc
  for name in "$@"; do
    IFS=$'\t' read -r selected repository version < <(awk -F '\t' -v name="$name" '$1 == name' index.tsv)
    [[ "$selected" == "$name" && "$repository" == "vinix-ports/$name" ]]
    arch="$VPAC_TARGET_ARCH"
    case "$name" in
      ca-certificates-bundle|docbook-xml|docbook-xsl-nons|font-dejavu|hicolor-icon-theme|iso-codes|wayland-protocols|vinix-accounts|vinix-filesystem) arch=any ;;
    esac
    filename="$name-$version-$arch.pkg.tar.zst"
    base_url="https://github.com/$repository/releases/download/$version"
    printf 'Fetching %s\n' "$filename"
    for suffix in '' .sig; do
      curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 \
        -o "$work/$filename$suffix" "$base_url/$filename$suffix"
    done
    gpgv --keyring "$work/release.gpg" "$work/$filename.sig" "$work/$filename"
    archives["$name"]="$work/$filename"
    # feed publish signs its own copies using the isolated SDK key.
    rm -- "$work/$filename.sig"
  done
}

include_sdk_archives() {
  local cache="$1" archive name
  for archive in "$cache/"*.pkg.tar.zst; do
    name=$(bsdtar -xOf "$archive" .PKGINFO | awk -F ' = ' '$1 == "pkgname" {print $2}')
    [[ -n "$name" ]]
    if [[ ! -v 'archives[$name]' ]]; then
      archives["$name"]="$archive"
      sdk+=("$name")
    fi
  done
}

setup_meson() {
  local meson=meson-1.8.5
  curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 \
    -o "$work/$meson.tar.gz" "https://github.com/mesonbuild/meson/releases/download/1.8.5/$meson.tar.gz"
  printf '%s  %s\n' aa8082004d5a60568987efecc2fab0506bf2a15a23181fe57eb0699fac3275a4 \
    "$work/$meson.tar.gz" | sha256sum --strict -c -
  tar -xzf "$work/$meson.tar.gz" -C "$work"
  ln -s "$work/$meson/meson.py" "$work/bin/meson"
}

setup_kde_cmake() {
  local archive="cmake-4.2.3-linux-$VPAC_TARGET_ARCH" checksum
  case "$VPAC_TARGET_ARCH" in
    x86_64) checksum=5bb505d5e0cca0480a330f7f27ccf52c2b8b5214c5bba97df08899f5ef650c23 ;;
    aarch64) checksum=e529c75f18f27ba27c52b329efe7b1f98dc32ccc0c6d193c7ab343f888962672 ;;
    *) return 1 ;;
  esac
  curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 \
    -o "$work/$archive.tar.gz" "https://github.com/Kitware/CMake/releases/download/v4.2.3/$archive.tar.gz"
  printf '%s  %s\n' "$checksum" "$work/$archive.tar.gz" | sha256sum --strict -c -
  tar -xzf "$work/$archive.tar.gz" -C "$work"
  ln -s "$work/$archive/bin/cmake" "$work/bin/cmake"
}

if [[ "$package_set" == boot || "$package_set" == kernel-update ]]; then
  # The host-tools bundle omits Boehm. The kernel's host generators run
  # separately from the freestanding build and need the same GC setting.
  cat > "$work/bin/v" <<'EOF'
#!/bin/sh
exec "$(dirname "$0")/../v/v" -gc none "$@"
EOF
  chmod +x "$work/bin/v"
  v -cc gcc -gc none -o "$work/bin/vinix-cc" tools/vinix-cc.v
  feed trust "$work/keys" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/sdk-boot"
  feed install-https "$work/keys" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot musl linux-headers limine
  export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  release_packages=(vinix-kernel)
  if [[ "$package_set" == boot ]]; then
    release_packages+=(limine)
  fi
  for name in "${release_packages[@]}"; do
    build_package "$name"
  done
elif [[ "$package_set" == limine ]]; then
  release_packages=(limine)
  build_package limine
elif [[ "$package_set" == native-tools || "$package_set" == m1-wifi || "$package_set" == desktop-helpers ||
        ( "$package_set" == optional-native && "$VPAC_TARGET_ARCH" == x86_64 ) ]]; then
  v -cc gcc -gc none -o "$work/bin/vinix-cc" tools/vinix-cc.v
  feed trust "$work/keys" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/sdk-$package_set"
  sdk=(musl linux-headers)
  case "$package_set" in
    native-tools)
      release_packages=(vinix-volume vinix-security-tools)
      sdk+=(busybox)
      ;;
    desktop-helpers)
      release_packages=(vinix-minecraft-tools vinix-desktop-launchers)
      sdk+=(busybox ca-certificates curl vinix-desktop)
      ;;
    optional-native) release_packages=(vinix-ath10k) ;;
    m1-wifi) release_packages=(vinix-m1-wifi) ;;
  esac
  feed install-https "$work/keys" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot "${sdk[@]}"
  export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  for name in "${release_packages[@]}"; do
    build_package "$name"
    collect_package "$name"
  done
  exit 0
elif [[ "$package_set" == optional-native ]]; then
  release_packages=(vinix-ios-runtime)
  build_package vinix-ios-runtime
elif [[ "$package_set" == desktop-runtime || "$package_set" == desktop-init ||
        "$package_set" == desktop-profile || "$package_set" == vinix-x11 || "$package_set" == vinix-airdrop || "$package_set" == witty ]]; then
  case "$package_set" in
    desktop-runtime) package=vinix-desktop ;;
    desktop-init) package=vinix-desktop-init ;;
    desktop-profile) package=vinix-release-desktop ;;
    vinix-x11) package=vinix-x11 ;;
    vinix-airdrop) package=vinix-airdrop ;;
    witty) package=witty ;;
  esac
  release_packages=("$package")
  feed trust "$work/keys" "$PWD/ports/vinix-keyring/vinix-release.asc" 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  VINIX_RECIPE="$PWD/ports/$package/PKGBUILD.vile" \
    vpac --recipe-run "$PWD/tools/recipe-metadata.vile" check >"$work/profile-metadata.tsv"
  mapfile -t roots < <(awk -F '\t' '$1 == "depends" || $1 == "makedepends" {
    sub(/[<>=].*/, "", $2); print $2
  }' "$work/profile-metadata.tsv")
  [[ "${#roots[@]}" -gt 0 ]]
  if [[ "$package_set" != desktop-profile ]]; then
    v -cc gcc -gc none -o "$work/bin/vinix-cc" tools/vinix-cc.v
    if [[ "$package_set" == vinix-x11 ]]; then
      v -cc gcc -gc none -o "$work/bin/vinix-run" tools/vinix-run.v
    fi
    if [[ "$package_set" == desktop-init ]]; then roots+=(linux-headers); fi
  fi
  client="$work/sdk-$package_set"
  if [[ "$package_set" == desktop-profile && -n "${PROFILE_CANDIDATES:-}" ]]; then
    [[ "$PROFILE_CANDIDATES" =~ ^[a-z0-9][a-z0-9+._-]*(\ [a-z0-9][a-z0-9+._-]*)*$ ]]
    read -r -a candidates <<< "$PROFILE_CANDIDATES"
    stable_roots=()
    for name in "${roots[@]}"; do
      if [[ " $PROFILE_CANDIDATES " != *" $name "* ]]; then stable_roots+=("$name"); fi
    done
    base="$work/profile-base"
    feed install-https "$work/keys" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$base" --fakeroot "${stable_roots[@]}"
    load_released_packages "${candidates[@]}"
    for archive in "$base/cache/"*.pkg.tar.zst; do
      name=$(bsdtar -xOf "$archive" .PKGINFO | awk -F ' = ' '$1 == "pkgname" {print $2}')
      [[ -n "$name" ]]
      if [[ ! -v 'archives[$name]' ]]; then archives["$name"]="$archive"; fi
    done
    feed keys "$work/candidate-keys"
    feed publish "$work/candidate-keys" "$work/profile-repository" "$VPAC_TARGET_ARCH" "${archives[@]}"
    feed install "$work/candidate-keys" "$work/profile-repository" "$VPAC_TARGET_ARCH" \
      "$client" --fakeroot "${roots[@]}"
  else
    feed install-https "$work/keys" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot "${roots[@]}"
  fi
  if [[ "$package_set" == desktop-profile ]]; then
    [[ ! -x "$client/root/usr/bin/gcc" ]]
  fi
  export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  build_package "$package"
elif [[ "$package_set" == foundation ]]; then
  release_packages=(vinix-filesystem vinix-accounts netbase vinix-release busybox-init)
  feed keys "$work/keys"
  load_released_packages musl ca-certificates-bundle openssl ssl-client busybox
  install_sdk foundation musl ca-certificates-bundle openssl ssl-client busybox
  for name in "${release_packages[@]}"; do
    build_package "$name"
  done
elif [[ "$package_set" == media-libraries || "$package_set" == libplacebo || "$package_set" == libass || "$package_set" == media-player ]]; then
  for tool in vinix-cc vinix-configure vinix-meson vinix-ninja vinix-run; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  ln -s vinix-cc "$work/bin/vinix-c++"
  sdk=(musl linux-headers)
  case "$package_set" in
    media-libraries)
      release_packages=(harfbuzz libxpresent libxscrnsaver)
      sdk+=(freetype gcc libx11 libxext libxfixes libxrandr xorgproto)
      ;;
    libplacebo)
      release_packages=(libplacebo)
      sdk+=(gcc mesa mesa-gallium-sdk)
      ;;
    libass)
      release_packages=(libass)
      sdk+=(fontconfig freetype fribidi harfbuzz)
      ;;
    media-player)
      release_packages=(mpv libmpv vendetta)
      sdk+=(ffmpeg libass libplacebo mesa mesa-gallium-sdk mesa-glx-legacy sdl2 libx11 libxext
           libxpresent libxrandr libxscrnsaver fontconfig xorgproto zlib)
      ;;
  esac
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$work/sdk-media" --fakeroot "${sdk[@]}"
  export VPAC_MAKEPKG_ROOT="$work/sdk-media/root"
  export VPAC_MAKEPKG_DB="$work/sdk-media/db"
  if [[ "$package_set" == media-libraries || "$package_set" == libplacebo ]]; then setup_sdk_cxx; fi
  for name in "${release_packages[@]}"; do
    if [[ "$name" == libmpv ]]; then
      collect_package mpv
      collect_package libmpv
      # Use the split output from this build as Vendetta's SDK input.
      feed keys "$work/player-key"
      mkdir "$work/player-input"
      player_input="$work/player-input/${archives[libmpv]##*/}"
      cp -- "${archives[libmpv]}" "$player_input"
      gpg --homedir "$work/player-key/signing" --batch --no-tty \
        --local-user "$(cat "$work/player-key/signer.fingerprint")" --detach-sign "$player_input"
      sed -e "s|^path-gpg = .*|path-gpg = \"$work/player-key/verify/\"|" \
          -e 's|^repositories = .*|repositories = list()|' "$work/sdk-media/config.vile" > "$work/sdk-player-local.vile"
      fakeroot -- vpac --config "$work/sdk-player-local.vile" i --noconfirm "$player_input"
    elif [[ "$name" == mpv && -d "$RUNNER_TEMP/media-player-inputs" ]]; then
      restore_mpv_packages
    elif [[ "$name" == vendetta ]]; then
      cache_vendetta_source
      # Vile still checks out the pinned commit from the local source cache.
      GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0="url.file://$work/vendetta.insteadOf" \
        GIT_CONFIG_VALUE_0=https://gitly.divio.city/me/vendetta build_package "$name"
    else
      build_package "$name"
    fi
  done
elif [[ "$package_set" == v-dev || "$package_set" == ffmpeg || "$package_set" == media-base ]]; then
  v -cc gcc -gc none -o "$work/bin/vinix-cc" tools/vinix-cc.v
  ln -s vinix-cc "$work/bin/vinix-c++"
  sdk=(musl linux-headers)
  case "$package_set" in
    v-dev)
      release_packages=(v-dev)
      sdk+=(gcc binutils gcc-libs gmp isl25 mpc mpfr gc jansson zlib zstd xz)
      ;;
    ffmpeg)
      release_packages=(ffmpeg)
      sdk+=(openssl zlib)
      ;;
    media-base)
      release_packages=(fribidi sdl2)
      for tool in vinix-cmake vinix-meson vinix-ninja vinix-run; do
        v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
      done
      ;;
  esac
  feed keys "$work/keys"
  load_released_packages "${sdk[@]}"
  install_sdk "$package_set" "${sdk[@]}"
  for name in "${release_packages[@]}"; do
    build_package "$name"
  done
elif [[ "$package_set" == firefox ]]; then
  export PATH="/usr/lib/llvm-20/bin:$PATH"
  export RUSTUP_TOOLCHAIN=1.94.1
  rustup toolchain install "$RUSTUP_TOOLCHAIN" --profile minimal --target "$VPAC_TARGET_ARCH-unknown-linux-musl"
  cargo install --locked cbindgen --version 0.29.4 --root "$work"
  export CBINDGEN="$work/bin/cbindgen"
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/browser-build-base"
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot --build-sdk \
    gcc linux-headers libxt xorgproto zlib libffi libpng libjpeg-turbo libxdamage libxi libxml2 libxrender \
    libxrandr libxtst libepoxy libxft fontconfig freetype fribidi harfbuzz expat pcre2 pixman \
    ca-certificates ffmpeg vinix-release-x11
  feed keys "$work/keys"
  sdk=(gtk3 alsa-lib at-spi2-core cairo dbus font-dejavu gdk-pixbuf glib libxcomposite libxcursor libxinerama pango)
  load_released_packages "${sdk[@]}"
  include_sdk_archives "$client/cache"
  install_sdk firefox "${sdk[@]}"
  release_packages=(firefox)
  build_package firefox
elif [[ "$package_set" == archive-tools || "$package_set" == gnu-tar ]]; then
  for tool in vinix-cc vinix-configure vinix-run; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  ln -s vinix-cc "$work/bin/vinix-c++"
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/archive-build-base"
  if [[ "$package_set" == gnu-tar ]]; then
    feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot musl linux-headers
    export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
    build_package gnu-tar
    collect_package gnu-tar
    exit 0
  fi
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot --build-sdk \
    gcc linux-headers vinix-release-x11 libffi libpng fribidi harfbuzz expat pcre2 pixman bzip2 xz zstd
  export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  setup_sdk_cxx
  for name in gnu-tar 7zip; do
    build_package "$name"
    collect_package "$name"
  done
  feed keys "$work/keys"
  sdk=(gtk3 at-spi2-core cairo dbus font-dejavu gdk-pixbuf glib libxcomposite libxcursor libxinerama pango)
  load_released_packages "${sdk[@]}"
  sdk+=(gnu-tar 7zip)
  include_sdk_archives "$client/cache"
  install_sdk archive-tools "${sdk[@]}"
  unset CXXFLAGS
  build_package xarchiver
  collect_package xarchiver
  exit 0
elif [[ "$package_set" == mousepad ]]; then
  for tool in vinix-cc vinix-meson vinix-ninja vinix-run; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  ln -s vinix-cc "$work/bin/vinix-c++"
  setup_meson
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/mousepad-build-base"
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot --build-sdk \
    linux-headers vinix-release-x11 libffi libpng fribidi harfbuzz expat pcre2 pixman
  feed keys "$work/keys"
  sdk=(gtk3 at-spi2-core cairo dbus font-dejavu gdk-pixbuf glib libxcomposite libxcursor libxinerama pango)
  load_released_packages "${sdk[@]}"
  include_sdk_archives "$client/cache"
  install_sdk mousepad-sdk "${sdk[@]}"
  for name in hicolor-icon-theme gtksourceview4; do
    if [[ -d "$RUNNER_TEMP/browser-inputs/$name" ]]; then
      restore_browser_package "$name"
    else
      build_package "$name"
    fi
    collect_package "$name"
    sdk+=("$name")
  done
  install_sdk mousepad-app "${sdk[@]}"
  build_package mousepad
  collect_package mousepad
  exit 0
elif [[ "$package_set" == gdk-pixbuf || "$package_set" == ristretto ]]; then
  for tool in vinix-cc vinix-configure vinix-meson vinix-ninja vinix-run; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  ln -s vinix-cc "$work/bin/vinix-c++"
  setup_meson
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/xfce-build-base"
  base=(linux-headers libffi libpng pcre2 zlib)
  sdk=(glib libjpeg-turbo)
  if [[ "$package_set" == ristretto ]]; then
    base+=(vinix-release-x11 xorgproto fribidi harfbuzz expat pixman libice libsm file)
    sdk+=(gtk3 at-spi2-core cairo dbus font-dejavu gdk-pixbuf hicolor-icon-theme libexif libxcursor libxcomposite libxfce4util libxinerama pango)
  fi
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot --build-sdk "${base[@]}"
  feed keys "$work/keys"
  load_released_packages "${sdk[@]}"
  include_sdk_archives "$client/cache"
  if [[ "$package_set" == gdk-pixbuf ]]; then
    install_sdk gdk-pixbuf "${sdk[@]}"
    release_packages=(gdk-pixbuf)
    build_package gdk-pixbuf
  else
    for name in xfconf libxfce4ui exo ristretto; do
      if [[ -d "$RUNNER_TEMP/browser-inputs/$name" ]]; then
        restore_browser_package "$name"
      else
        install_sdk "ristretto-$name" "${sdk[@]}"
        build_package "$name"
      fi
      collect_package "$name"
      sdk+=("$name")
    done
    exit 0
  fi
elif [[ "$package_set" == garcon || "$package_set" == tumbler || "$package_set" == xfce4-taskmanager ||
        "$package_set" == libxres || "$package_set" == xcb-util || "$package_set" == libnotify ||
        "$package_set" == desktop-file-utils || "${REQUESTED_PACKAGE_SET:-}" == xfce ||
        "${REQUESTED_PACKAGE_SET:-}" == kde ]]; then
  if [[ -d "$RUNNER_TEMP/browser-inputs/$package_set" ]]; then
    expected_recipe=$(sha256sum "ports/$package_set/PKGBUILD.vile" | cut -d ' ' -f1)
    candidates=("$RUNNER_TEMP/browser-inputs/$package_set/"*.pkg.tar.zst)
    [[ "${#candidates[@]}" == 1 && -f "${candidates[0]}" ]]
    buildinfo=$(bsdtar -xOf "${candidates[0]}" .BUILDINFO)
    if grep -Fxq "pkgbuild_sha256sum = $expected_recipe" <<< "$buildinfo"; then
      restore_browser_package "$package_set"
      collect_package "$package_set"
      exit 0
    fi
  fi
  for tool in vinix-cc vinix-configure vinix-meson vinix-ninja vinix-run; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  if [[ "${REQUESTED_PACKAGE_SET:-}" == kde ]] &&
      { grep -Eq '"(cmake|vinix-cmake)"' "ports/$package_set/PKGBUILD.vile" ||
        [[ "$package_set" =~ ^llvm(17|18|19|20|21|22|23)$ ]]; }; then
    v -cc gcc -gc none -o "$work/bin/vinix-cmake" tools/vinix-cmake.v
    setup_kde_cmake
  fi
  if [[ "$package_set" == gcc-libs ]]; then
    v -cc gcc -gc none -o "$work/bin/vinix-elf-pages" tools/vinix-elf-pages.v
  fi
  ln -s vinix-cc "$work/bin/vinix-c++"
  setup_meson
  VINIX_RECIPE="$PWD/ports/$package_set/PKGBUILD.vile" \
    vpac --recipe-run "$PWD/tools/recipe-metadata.vile" check > "$work/desktop-metadata"
  awk -F '\t' '$1 == "depends" || $1 == "makedepends" || $1 == "checkdepends" {
    sub(/[<=>].*$/, "", $2)
    if ($2 !~ /^[a-z0-9][a-z0-9+._-]*$/) exit 1
    print $2
  }' "$work/desktop-metadata" | LC_ALL=C sort -u > "$work/desktop-dependencies"
  mapfile -t sdk < "$work/desktop-dependencies"
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  if [[ -n "${PROFILE_CANDIDATES:-}" ]]; then
    [[ "$PROFILE_CANDIDATES" =~ ^[a-z0-9][a-z0-9+._-]*(\ [a-z0-9][a-z0-9+._-]*)*$ ]]
    read -r -a candidates <<< "$PROFILE_CANDIDATES"
    load_released_packages "${candidates[@]}"
    stable_roots=(musl xorgproto)
    for name in "${candidates[@]}"; do
      bsdtar -xOf "${archives[$name]}" .PKGINFO | awk -F ' = ' '$1 == "depend" {
        sub(/[<=>].*$/, "", $2)
        if ($2 !~ /^[a-z0-9][a-z0-9+._-]*$/) exit 1
        print $2
      }'
    done > "$work/desktop-candidate-dependencies"
    mapfile -t needed < "$work/desktop-candidate-dependencies"
    for name in "${sdk[@]}" "${needed[@]}"; do
      if [[ ! -v 'archives[$name]' ]]; then stable_roots+=("$name"); fi
    done
    base="$work/desktop-base"
    feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$base" --fakeroot --build-sdk "${stable_roots[@]}"
    roots=("${sdk[@]}")
    sdk=("${candidates[@]}")
    include_sdk_archives "$base/cache"
    feed keys "$work/keys"
    install_sdk desktop-candidates "${sdk[@]}"
    sdk=("${roots[@]}")
  else
    client="$work/sdk-$package_set"
    feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot --build-sdk musl xorgproto "${sdk[@]}"
    export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  fi
  # Installed libtool metadata can embed absolute paths into the producing SDK.
  # Relink against the shared libraries and pkg-config data in this SDK.
  find "$VPAC_MAKEPKG_ROOT/usr/lib" -name '*.la' -type f -delete
  if [[ " ${sdk[*]} " == *" gcc "* ]]; then
    export VINIX_REAL_CXX=g++-14
    setup_sdk_cxx
    if [[ "${REQUESTED_PACKAGE_SET:-}" == kde ]]; then
      # Use the SDK archives before CMake's implicit host library directories.
      # Keep the executable and libstdc++ on the same shared C++ unwinder.
      CXXFLAGS+=" -L$work/cxx-link -L$VPAC_MAKEPKG_ROOT/usr/lib"
      CXXFLAGS+=" -Wl,--push-state,--no-as-needed,-lgcc_s,--pop-state"
    fi
  fi
  if [[ "${NEEDS_DOC_HOST:-false}" == true ]]; then
    v -cc gcc -gc none -o "$work/bin/kde-doc-host" tools/kde-doc-host.v
    kde-doc-host "$RUNNER_TEMP/kdoctools-host" "$QT_HOST_PATH" "$VPAC_MAKEPKG_ROOT" "$KF6_HOST_TOOLING"
    printf 'doc_host_ready=true\n' >> "$GITHUB_OUTPUT"
    export KDOCTOOLS_HOST_PATH="$RUNNER_TEMP/kdoctools-host/tools"
  fi
  if [[ "$package_set" == qt6-qttools ]]; then
    v -cc gcc -gc none -o "$work/bin/qt-help-host" tools/qt-help-host.v
    qt-help-host "$RUNNER_TEMP/qt-tools-host" "$QT_HOST_PATH"
    printf 'qt_tools_host_ready=true\n' >> "$GITHUB_OUTPUT"
  fi
  if [[ "${NEEDS_KCM_HOST:-false}" == true ]]; then
    v -cc gcc -gc none -o "$work/bin/kcmutils-host" tools/kcmutils-host.v
    kcmutils-host "$RUNNER_TEMP/kcmutils-host" "$QT_HOST_PATH" "$VPAC_MAKEPKG_ROOT" "$KF6_HOST_TOOLING"
    printf 'kcmutils_host_ready=true\n' >> "$GITHUB_OUTPUT"
  fi
  if [[ "${NEEDS_KAUTH_HOST:-false}" == true ]]; then
    v -cc gcc -gc none -o "$work/bin/kauth-host" tools/kauth-host.v
    kauth-host "$RUNNER_TEMP/kauth-host" "$QT_HOST_PATH" "$KF6_HOST_TOOLING"
    printf 'kauth_host_ready=true\n' >> "$GITHUB_OUTPUT"
  fi
  if [[ "${NEEDS_KPACKAGE_HOST:-false}" == true ]]; then
    v -cc gcc -gc none -o "$work/bin/kpackage-host" tools/kpackage-host.v
    kpackage-host "$RUNNER_TEMP/kpackage-host" "$VPAC_MAKEPKG_ROOT" "$KF6_HOST_TOOLING"
  fi
  if [[ "$package_set" == sonnet ]]; then
    v -cc gcc -gc none -o "$work/bin/sonnet-host" tools/sonnet-host.v
    sonnet-host "$RUNNER_TEMP/sonnet-host" "$QT_HOST_PATH"
    export SONNET_PARSETRIGRAMS="$RUNNER_TEMP/sonnet-host/build/bin/parsetrigrams6"
    printf 'sonnet_host_ready=true\n' >> "$GITHUB_OUTPUT"
  fi
  release_packages=("$package_set")
  if [[ "$package_set" =~ ^llvm(17|18|19|20|21|22|23)$ ]]; then
    # Keep object trees outside vpac's disposable source workspace. Each
    # version/architecture gets its own hosted runner and a single link job.
    export VINIX_LLVM_SUITE_STATE="$RUNNER_TEMP/llvm-suite-state"
    export VINIX_REAL_CC=gcc-14
    llvm_version=$(awk -F '\t' '$1 == "pkgver" {print $2}' "$work/desktop-metadata")
    [[ "$llvm_version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]
    llvm_state="$VINIX_LLVM_SUITE_STATE/$llvm_version/$VPAC_TARGET_ARCH"
    v -cc gcc -gc none -o "$work/bin/llvm-inputs" tools/llvm-inputs.v
    if [[ -n "${LLVM_RECOVERY_ARCHIVE:-}" ]]; then
      "$work/bin/llvm-inputs" --restore "$LLVM_RECOVERY_ARCHIVE" "$VINIX_LLVM_SUITE_STATE"
    fi
    "$work/bin/llvm-inputs" "$(dirname "$VPAC_MAKEPKG_ROOT")/cache" "$llvm_state"
    # An explicit musl loader makes /proc/self/exe name that loader. Run cc1
    # in-process and supply the build's resources when testing the target driver.
    export CCC_OVERRIDE_OPTIONS="^-fintegrated-cc1 +-resource-dir=$llvm_state/target/lib/clang/${package_set#llvm}"
    if [[ "$package_set" == llvm17 && "$VPAC_TARGET_ARCH" == aarch64 ]]; then
      # GCC 14 predefines this ACLE spelling as an attribute macro. LLVM 17
      # expands it while constructing its token enum (LLVM issue #78691).
      # Keep the source and x86_64 recipe inputs unchanged for archive reuse.
      CXXFLAGS+=" -U__arm_streaming"
    fi
  fi
  if [[ "$package_set" == gcc-libs ]]; then
    # The Ubuntu builder and the musl target share an architecture, but their
    # executable formats require different loaders and configure must cross-build.
    export VINIX_GCC_BUILD_TRIPLET="$VPAC_TARGET_ARCH-linux-gnu"
    export VINIX_REAL_CC=gcc-14
  fi
  if [[ "$package_set" == kconfig ]]; then
    v -cc gcc -gc none -o "$work/bin/kconfig-host-check" tests/kde/kconfig-host.v
    "$work/bin/kconfig-host-check" "$VPAC_TARGET_ARCH" "$VPAC_MAKEPKG_ROOT" \
      "$KF6_HOST_TOOLING" "$RUNNER_TEMP/kconfig-host/kconfig-6.32.0" \
      "$work/kconfig-cross-check"
  fi
  if [[ -n "${KDE_RESUME_RUN:-}" ]]; then
    v -cc gcc -gc none -path '@vlib|.' -o "$work/bin/replay-target" tools/replay-target.v
    checkpoint="$RUNNER_TEMP/workspace-checkpoint"
    "$work/bin/replay-target" "$KDE_RESUME_RUN" plasma-workspace "$VPAC_TARGET_ARCH" \
      "$checkpoint" checkpoint
    v -cc gcc -gc none -o "$work/bin/checkpoint-source-tests" tests/kde/checkpoint-sources.v
    "$work/bin/checkpoint-source-tests" "$work/bin/vinix-cmake" "$VPAC_MAKEPKG_ROOT" \
      "$checkpoint/source-tests"
    export VINIX_CMAKE_CHECKPOINT
    VINIX_CMAKE_CHECKPOINT="$(cat "$checkpoint/checkpoint-source.txt")"
    [[ -d "$VINIX_CMAKE_CHECKPOINT/build" ]]
    unset GH_TOKEN
  fi
  build_package "$package_set"
elif [[ "$package_set" == vox ]]; then
  export VINIX_VOX_LLVM_BIN=/usr/lib/llvm-20/bin
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/vox-build-base"
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot --build-sdk \
    gcc linux-headers vinix-desktop mesa fontconfig freetype harfbuzz brotli openssl curl zlib ca-certificates libffi pcre2
  feed keys "$work/keys"
  sdk=(glib icu javascriptcoreglib libjpeg-turbo libwebp)
  load_released_packages "${sdk[@]}"
  include_sdk_archives "$client/cache"
  install_sdk vox "${sdk[@]}"
  release_packages=(vox)
  build_package vox
elif [[ "$package_set" == icu || "$package_set" == libjpeg-turbo || "$package_set" == libwebp ||
        "$package_set" == javascriptcoreglib || "$package_set" == libexif || "$package_set" == libxfce4util ]]; then
  if [[ "$package_set" == icu && -d "$RUNNER_TEMP/browser-inputs/icu" ]]; then
    restore_browser_package icu
    collect_package icu
    exit 0
  fi
  for tool in vinix-cc vinix-configure vinix-cmake vinix-ninja vinix-run; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  ln -s vinix-cc "$work/bin/vinix-c++"
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/released-sdk-$package_set"
  sdk=(musl linux-headers)
  if [[ "$package_set" == icu || "$package_set" == javascriptcoreglib ]]; then sdk+=(gcc); fi
  if [[ "$package_set" == javascriptcoreglib || "$package_set" == libxfce4util ]]; then sdk+=(libffi pcre2 zlib); fi
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot "${sdk[@]}"
  export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  if [[ "$package_set" == javascriptcoreglib || "$package_set" == libxfce4util ]]; then
    feed keys "$work/keys"
    sdk=(glib)
    if [[ "$package_set" == javascriptcoreglib ]]; then sdk+=(icu); fi
    load_released_packages "${sdk[@]}"
    include_sdk_archives "$client/cache"
    install_sdk "$package_set" "${sdk[@]}"
  fi
  if [[ "$package_set" == icu || "$package_set" == javascriptcoreglib ]]; then
    export VINIX_REAL_CC=gcc-14 VINIX_REAL_CXX=g++-14
    setup_sdk_cxx
    export CXXFLAGS="$CXXFLAGS -L$VPAC_MAKEPKG_ROOT/usr/lib"
    if [[ "$VPAC_TARGET_ARCH" == x86_64 ]]; then
      # The x86_64 SDK headers advertise GNU symbol versions that the
      # released musl libstdc++ does not export. Match its unversioned ABI.
      cat > "$work/unversioned-libstdcxx.h" <<'EOF'
#include <bits/c++config.h>
#undef _GLIBCXX_HAVE_SYMVER_SYMBOL_RENAMING_RUNTIME_SUPPORT
#undef _GLIBCXX_SYMVER
#undef _GLIBCXX_SYMVER_GNU
EOF
      export CXXFLAGS="$CXXFLAGS -include $work/unversioned-libstdcxx.h"
    fi
  fi
  build_package "$package_set"
  collect_package "$package_set"
  exit 0
elif [[ "$package_set" == browser-support ]]; then
  if [[ "$VPAC_TARGET_ARCH" == aarch64 && -d "$RUNNER_TEMP/browser-inputs/alsa-lib" ]]; then
    restore_browser_package alsa-lib
    collect_package alsa-lib
    exit 0
  fi
  for tool in vinix-cc vinix-configure; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/sdk-browser-support"
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot musl linux-headers
  export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  release_packages=(alsa-lib)
  if [[ "$VPAC_TARGET_ARCH" == x86_64 ]]; then release_packages+=(font-dejavu); fi
  for name in "${release_packages[@]}"; do
    build_package "$name"
    collect_package "$name"
  done
  exit 0
elif [[ "$package_set" == browser-core || "$package_set" == browser-gtk ]]; then
  for tool in vinix-cc vinix-configure vinix-meson vinix-ninja vinix-run; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  ln -s vinix-cc "$work/bin/vinix-c++"
  setup_meson

  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/sdk-$package_set"
  sdk=(linux-headers libffi pcre2 zlib expat libx11 libxext libxfixes libxrender xorgproto)
  if [[ "$package_set" == browser-gtk ]]; then
    sdk+=(gcc fontconfig freetype fribidi harfbuzz libepoxy libpng libxdamage libxft libxi libxml2 libxrandr libxtst pixman)
  fi
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot \
    "${sdk[@]}"
  export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  if [[ "$package_set" == browser-core ]]; then
    for name in libxcomposite libxcursor libxinerama dbus glib; do
      build_package "$name"
      collect_package "$name"
    done
  else
    # Keep one verified copy of each SDK archive and add only the new packages
    # when moving to the next dependency stage.
    feed keys "$work/keys"
    sdk=(libxcomposite libxcursor libxinerama dbus glib libjpeg-turbo)
    load_released_packages "${sdk[@]}"
    for archive in "$client/cache/"*.pkg.tar.zst; do
      name=$(bsdtar -xOf "$archive" .PKGINFO | awk -F ' = ' '$1 == "pkgname" {print $2}')
      [[ -n "$name" ]]
      archives["$name"]="$archive"
      sdk+=("$name")
    done
    install_sdk browser-graphics "${sdk[@]}"
    for name in at-spi2-core cairo gdk-pixbuf; do
      if [[ -d "$RUNNER_TEMP/browser-inputs/$name" ]]; then
        restore_browser_package "$name"
      else
        build_package "$name"
      fi
      collect_package "$name"
      sdk+=("$name")
    done
    install_sdk browser-text "${sdk[@]}"
    if [[ -d "$RUNNER_TEMP/browser-inputs/pango" ]]; then
      restore_browser_package pango
    else
      setup_sdk_cxx
      build_package pango
      unset CXXFLAGS
    fi
    collect_package pango
    install_sdk browser-toolkit "${sdk[@]}" pango
    build_package gtk3
    collect_package gtk3
  fi
  exit 0
elif [[ "$package_set" == release-network ]]; then
  for tool in vinix-cc vinix-configure vinix-meson vinix-ninja vinix-run; do
    v -cc gcc -gc none -o "$work/bin/$tool" "tools/$tool.v"
  done
  ln -s vinix-cc "$work/bin/vinix-c++"
  feed trust "$work/public-key" ports/vinix-keyring/vinix-release.asc 43AAC57E329A02F244CCF5183EA5049413CA8DCE
  client="$work/network-runtime"
  feed install-https "$work/public-key" https://vinix.divio.city "$VPAC_TARGET_ARCH" "$client" --fakeroot \
    openssh-client vinix-desktop linux-headers
  export VPAC_MAKEPKG_ROOT="$client/root" VPAC_MAKEPKG_DB="$client/db"
  build_package linux-pam
  collect_package linux-pam
  build_package busybox
  collect_package busybox
  build_package iputils-ping
  collect_package iputils-ping
  # Install the signed SSH runtime dependencies once and reuse the verified
  # archives alongside the new PAM package in the build SDK.
  feed keys "$work/keys"
  ssh_sdk=(linux-pam)
  for archive in "$client/cache/"*.pkg.tar.zst; do
    name=$(bsdtar -xOf "$archive" .PKGINFO | awk -F ' = ' '$1 == "pkgname" {print $2}')
    [[ -n "$name" && "$name" != linux-pam ]]
    archives["$name"]="$archive"
    ssh_sdk+=("$name")
  done
  install_sdk network-pam "${ssh_sdk[@]}"
  build_package openssh-server
  release_packages=(openssh-server)
elif [[ "$package_set" == abi || "$package_set" == vpac || "$package_set" == desktop-tools || "$package_set" == desktop-system ]]; then
  v -cc gcc -gc none -o "$work/bin/vinix-cc" tools/vinix-cc.v
  ln -s vinix-cc "$work/bin/vinix-c++"
  v -cc gcc -gc none -o "$work/bin/vinix-run" tools/vinix-run.v
  v -cc gcc -gc none -o "$work/bin/vinix-configure" tools/vinix-configure.v
  feed keys "$work/keys"
  if [[ "$package_set" == abi ]]; then
    release_packages=(linux-headers attr zlib ncurses libseccomp)
    load_released_packages musl
    build_package linux-headers
    install_sdk abi musl linux-headers
    for name in attr zlib ncurses libseccomp; do
      build_package "$name"
    done
  elif [[ "$package_set" == vpac ]]; then
    release_packages=(vpac)
    mapfile -t reused < <(awk -F '\t' -v arch="$VPAC_TARGET_ARCH" '$3 == arch {print $1}' \
      release-recipes/vpac-runtime-reuse.tsv release-recipes/vpac-runtime-linked.tsv)
    sdk=(musl linux-headers attr zlib ncurses libseccomp ca-certificates-bundle openssl vinix-accounts "${reused[@]}")
    load_released_packages "${sdk[@]}"
    install_sdk vpac "${sdk[@]}"
    build_package vpac
  elif [[ "$package_set" == desktop-tools ]]; then
    release_packages=(gmp isl25 mpfr mpc)
    load_released_packages musl linux-headers
    install_sdk desktop-base musl linux-headers
    build_package gmp
    install_sdk desktop-gmp musl linux-headers gmp
    build_package isl25
    build_package mpfr
    install_sdk desktop-mpfr musl linux-headers gmp mpfr
    build_package mpc
  else
    release_packages=(git openssh-client xbps vinix-desktop-init)
    if [[ "$VPAC_TARGET_ARCH" == x86_64 ]]; then
      release_packages+=(vinix-keyring)
    fi
    mapfile -t reused < <(awk -F '\t' -v arch="$VPAC_TARGET_ARCH" '$3 == arch {print $1}' \
      release-recipes/vpac-runtime-reuse.tsv release-recipes/vpac-runtime-linked.tsv)
    sdk=(musl linux-headers attr zlib ncurses libseccomp ca-certificates-bundle openssl vinix-accounts
         busybox ssl-client vinix-filesystem pcre2 libedit zsh "${reused[@]}")
    load_released_packages "${sdk[@]}"
    install_sdk desktop-system "${sdk[@]}"
    for name in "${release_packages[@]}"; do
      build_package "$name"
    done
  fi
else
  v -cc gcc -gc none -o "$work/bin/vinix-cc" tools/vinix-cc.v
  v -cc gcc -gc none -o "$work/bin/vinix-run" tools/vinix-run.v

  # The temporary SDK repositories have their own throwaway test key.
  feed keys "$work/keys"
  base=(musl linux-headers ca-certificates-bundle)
  for name in "${base[@]}"; do
    build_package "$name"
  done
  install_sdk base "${base[@]}"
  build_package openssl
  install_sdk tls "${base[@]}" openssl
  build_package ssl-client

  if [[ "$package_set" == busybox ]]; then
    install_sdk busybox "${base[@]}" openssl ssl-client
    build_package busybox
    release_packages=(busybox)
  else
    release_packages=(musl ca-certificates-bundle openssl ssl-client)
  fi
fi

for name in "${release_packages[@]}"; do
  # Publish a single archive for the architecture-independent CA bundle.
  if [[ "$name" == ca-certificates-bundle && "$VPAC_TARGET_ARCH" == aarch64 ]]; then
    continue
  fi
  if [[ "$package_set" == media-player && "$name" =~ ^(mpv|libmpv)$ ]]; then
    continue
  fi
  collect_package "$name"
done
