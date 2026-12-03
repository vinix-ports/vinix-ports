# Vinix Ports

Vinix Ports builds and signs packages for Vinix on x86_64 and AArch64. Browse the
live package list and download preview ISOs from completed workflow runs.
[Package feed](https://vinix.divio.city/) ·
[ISO workflow runs](https://github.com/vinix-ports/vinix-release-iso/actions/workflows/vinix-iso.yml)

## Install packages on Vinix

The package-based desktop images include `vpac`, the `pkg` frontend, and the
Vinix release certificate. Run package changes from an administrator account.

```sh
sudo pkg update
pkg search vendetta
sudo pkg install vendetta
sudo pkg upgrade
```

The `vinix-release-desktop` metapackage selects the kernel, desktop, and base
tools. Install `vinix-release-x11` for X11, `build-base` for GCC and build tools,
or `v-dev` for the V compiler. Package downloads require network access.

## Xfce on Vinix

Install `xfce4` for the X11 desktop. It includes Xfwm, the panel, desktop and
session managers, Settings, Thunar, Terminal, Appfinder, notifications and
thumbnailing. Install `xfce4-goodies` for the desktop plus Mousepad, Ristretto,
Xarchiver and its Thunar integration, Parole, Screenshooter, Task Manager,
Dictionary, and the Whisker Menu, Clipman, Places, CPU Graph, System Load,
Netload, Generic Monitor, Timer, and Eyes panel plugins.

```sh
sudo pkg update
sudo pkg install xfce4-goodies
dbus-run-session -- startxfce4
```

Run the session command as your desktop user. The port uses the X11 backend
and has no logind or UPower integration. Thunar supports local files and its
archive extension. Volume discovery through GUDev and GVfs backends are
outside the current package set. Parole uses GStreamer and the Vinix FFmpeg
libraries for local playback.

The x86_64 and AArch64 Vinix guests ran the Xfce session on Xvfb, opened a
folder in Thunar, ran a shell from Terminal, captured a screenshot, delivered
the notification service over D-Bus, opened Task Manager, and generated a
JPEG thumbnail. The x86_64 guest also ran a GStreamer WAV pipeline and loaded
Whisker Menu from a saved panel configuration. Parole's MPRIS playback query
and the interactive panel add-on command timed out in the guest. Physical
Xorg display and input devices need separate coverage.

## KDE progress

Qt 6.12.1 Base, SVG, Shader Tools, Declarative and Qt 5 Compatibility,
plus KArchive, KCodecs, KDBusAddons, KItemViews, KWidgetsAddons, KConfig,
KCoreAddons, KI18n, KGuiAddons and KCompletion 6.32.0 are signed, published
and indexed for both architectures. Wayland protocols are updated to 1.49.
Plasma, KDE Gear and a KDE ISO are still being prepared.

Hyprland is an additional shipping target, queued for packaging and desktop
qualification.

Public-feed installs including Declarative, Compatibility, KConfig,
KCoreAddons, KI18n and KGuiAddons passed strict ownership and ELF dependency
checks: 87 signed package records on each architecture. Logs are under
`/srv/vinix-build/kde-ports/public-kf-core/`.

The x86_64 Qt Quick software fixture painted text, repainted at two sizes,
animated and responded to an XTest click on Vinix framebuffer Xorg as an
ordinary account, using the packaged DejaVu fonts. Fixture sources are at
`db1e1ee`; the complete guest artifacts and checksums are under
`/srv/vinix-build/kde-ports/qt-quick-guest/software-fonts/`. The OpenGL variant
exited before mapping a window; its cause is not established. These fixtures
do not qualify Plasma, physical input or AArch64 graphics. The Linux/Xvfb
reference runner is a separate diagnostic.

The x86_64 Qt Widgets fixture at source revision `baa382f` painted and repainted
the upstream analog clock on framebuffer Xorg as an ordinary account. Fresh
signed installs and ELF dependency checks passed for both architectures.
AArch64 graphics and physical input remain unqualified. The build box holds
the guest receipts at `/srv/vinix-build/kde-ports/qt-widgets-guest/boot5/SHA256SUMS`
and the installation logs in `/srv/vinix-build/kde-ports/public-qt-frameworks/`.

GCC runtime `14.2.0-5` restores the exported C++ ABI and exception-unwind
headers. Its library-thrown and local exception tests passed on both target
architectures in the build SDKs at source revision `3cb7602`; the packaged
x86_64 compiler passed the same checks. Receipts are under
`/srv/vinix-build/kde-ports/runtime-abi-repack/`. The published Qt and Frameworks
packages now include that header correction. Their public-feed installation
receipts are under `/srv/vinix-build/kde-ports/public-qt-corrections/`.

## LLVM suites and Firefox

The `llvm17` through `llvm23` recipes build Clang, clang-tools-extra and LLD,
with all stable target backends, under `/usr/lib/llvm-<major>`. Versioned
commands allow the suites to coexist with each other and the existing Mesa
LLVM runtime packages. Each suite checks target versions and compiles, links
and runs C and C++ exception probes against the build SDK. These checks do
not establish compiler operation inside Vinix.

[The initial fourteen LLVM jobs](https://github.com/vinix-ports/vinix-ports/actions/runs/47203414132)
and [Firefox's SDK-corrected build](https://github.com/vinix-ports/vinix-ports/actions/runs/47202228161)
are running on hosted builders. They are not yet published packages. The
LLVM source pins are maintained in `tools/generate-llvm-ports.v`.

## Build and publish a package

1. Edit `ports/<package>/PKGBUILD.vile`. Pin the sources and their checksums,
   declare build and runtime dependencies, and increment `pkgrel` when changing
   the recipe for an existing upstream version.
2. Run [`.github/workflows/busybox.yml`](.github/workflows/busybox.yml) on `main`
   with the matching `package_set` and `stage_release=true`. The workflow builds
   against signed Vinix packages and uploads the checked archives and detached
   signatures to a draft release using the `release-signing` environment.
3. Verify the archive checksums and signatures, then publish the draft. Each
   package has its own `vinix-ports/<package>` repository. One release tag holds
   all builds for that version. Each archive is named
   `<package>-<version>-<arch>.pkg.tar.zst` and has a matching `.sig`.
4. Select the published tag in [`index.tsv`](index.tsv), then run
   [`.github/workflows/sign-feed.yml`](.github/workflows/sign-feed.yml) on `main`.
   It verifies the package signatures and produces the `vinix-signed-feed`
   artifact. Deploy the signed indexes together and check a fresh install for
   each affected architecture.

For local builds, install the signed Ubuntu 24.04 host tools. Use `vpac` to
install dependencies into a separate SDK for each target. Set `VPAC_TARGET_ARCH`
to the target architecture and point `VPAC_MAKEPKG_ROOT` and `VPAC_MAKEPKG_DB`
at the SDK's root and database. With the build helpers on `PATH`, run
`vpac --native-build path/to/PKGBUILD.vile path/to/result.txt`. `result.txt`
contains the archive path. Reuse a verified archive when its inputs match.
For a relink, `VINIX_CMAKE_CHECKPOINT` can name the original workspace's `src`
directory. The CMake helper compares the patched source trees and checks the
original architecture and SDK before reusing objects; package checks still run.
[Host tools](https://github.com/vinix-ports/vpac/releases) ·
[CI build environments](.github/workflows/busybox-build.sh) ·
[Dependency order](tools/build-order.v)

For Xfce, select `package_set=xfce` and enter a space-separated list in
`xfce_packages`. Each package and architecture builds independently using
dependencies from the signed feed. When retrying a batch, set `xfce_reuse_run`
to the earlier run ID to reuse checked archives with matching recipe checksums.
Use `profile_candidates` for dependencies whose signed GitHub releases are
already selected in `index.tsv` and whose feed update is still running.

## Serve or verify the feed

[`vinix-ports-server`](vinix-ports-server/) serves a package list and signed
indexes. It redirects package and signature downloads to GitHub. From the ports
checkout, compile the server with the V compiler from the host tools bundle.
Before switching the server to a new feed directory, verify `SHA256SUMS` and
the `vinix.db` and `vinix.files` signatures for both architectures against the
[Vinix release certificate](ports/vinix-keyring/vinix-release.asc).

```sh
v -new-compiler -cc gcc -gc none -o "$work/vinix-ports-server" vinix-ports-server
"$work/vinix-ports-server" serve "$feed_dir"
```

The default listener is `127.0.0.1:8080`. Use an HTTPS reverse proxy for public
service. Keep package and database signature checks enabled in `vpac`.

To check a fresh install from the public feed, run this from the ports checkout
on a Linux builder with the host tools, GCC, binutils, libarchive development
headers, GnuPG, and fakeroot. Set `work` to an existing scratch directory and
repeat with `arch=aarch64` for the other target.

```sh
arch=x86_64
v -cc gcc -gc none -o "$work/feed" tests/feed.v
v -cc gcc -gc none -o "$work/installed-root" tests/installed-root.v
"$work/feed" trust "$work/trust-$arch" ports/vinix-keyring/vinix-release.asc \
    43AAC57E329A02F244CCF5183EA5049413CA8DCE
"$work/feed" install-https "$work/trust-$arch" https://vinix.divio.city \
    "$arch" "$work/client-$arch" --fakeroot vinix-release-desktop
"$work/installed-root" "$arch" "$work/client-$arch"
```

## Build desktop ISOs

Run the [`vinix-iso` workflow](https://github.com/vinix-ports/vinix-release-iso/actions/workflows/vinix-iso.yml)
with a tag such as `iso-2026-12-02-preview` and leave `publish` off for a preview.
It installs the signed desktop packages, then uploads an ISO, a package manifest,
and checksums for each target. The default images omit full GCC and offline
package archives. A public release also needs release notes describing changes
since the previous ISO.

[Historical build notes and audit receipts](https://github.com/vinix-ports/vinix-ports/tree/803f48305ff5b7a5e4c0e3dfca218d778eda2ae1)
