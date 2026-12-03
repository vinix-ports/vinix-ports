# Vinix Ports

Package recipes and signed binary packages for Vinix on x86_64 and AArch64.

[Packages](https://vinix.divio.city/) ·
[ISO releases](https://github.com/vinix-ports/vinix-release-iso/releases)

## Install

```sh
sudo pkg update
pkg search mpv
sudo pkg install mpv
sudo pkg upgrade
```

## Build and publish

Recipes live in `ports/<name>/PKGBUILD.vile`. Each package has its own
`vinix-ports/<name>` repository; release tags contain the builds for each
architecture and their detached signatures.

1. Add or update the recipe, pin source checksums, and declare dependencies.
   Bump `pkgrel` for recipe changes; reset it to `1` for a new upstream version.
2. Run the [package build workflow](.github/workflows/busybox.yml) on `main`
   with the selected packages and `stage_release=true`.
3. Verify the resulting archives and signatures, then publish the draft releases.
4. Add the published tags to [`index.tsv`](index.tsv), run the
   [feed signing workflow](.github/workflows/sign-feed.yml), and deploy its
   `vinix-signed-feed` artifact.

Reuse checked archives when retrying builds. The workflow supports
`xfce_reuse_run`, `kde_reuse_run`, and other package-specific reuse inputs.

## Feed server

[`vinix-ports-server`](vinix-ports-server/) serves the package list and signed
indexes, with package downloads redirected to GitHub Releases. Its default
listener is `127.0.0.1:8080`; put an HTTPS reverse proxy in front of it.

## ISOs

The [ISO workflow](https://github.com/vinix-ports/vinix-release-iso/actions/workflows/vinix-iso.yml)
builds images from the signed binary packages. ISO publishing lives in
[`vinix-release-iso`](https://github.com/vinix-ports/vinix-release-iso).
