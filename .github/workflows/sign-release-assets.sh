#!/usr/bin/env bash
set -euo pipefail

signing_subkey="${VINIX_SIGNING_SUBKEY:?Missing signing subkey}"
signing_passphrase="${VINIX_SIGNING_PASSPHRASE:?Missing signing passphrase}"
unset VINIX_SIGNING_SUBKEY VINIX_SIGNING_PASSPHRASE
GNUPGHOME="$(mktemp -d "$RUNNER_TEMP/vinix-gpg.XXXXXX")"
export GNUPGHOME
trap 'gpgconf --kill gpg-agent; rm -rf -- "$GNUPGHOME"' EXIT

primary=43AAC57E329A02F244CCF5183EA5049413CA8DCE
signer=6974FF6FF55D7415FB3115BA98D2F6DA28E4BB9B
keyring="$GNUPGHOME/vinix-release.gpg"
certificate="$GITHUB_WORKSPACE/ports/vinix-keyring/vinix-release.asc"
gpg --batch --with-colons --show-keys "$certificate" |
  awk -F: -v expected="$primary" '
    $1 == "pub" { count++ }
    $1 == "fpr" && primary == "" { primary = $10 }
    END { exit !(count == 1 && primary == expected) }
  '
gpg --batch --output "$keyring" --dearmor "$certificate"
printf '%s\n' "$signing_subkey" | gpg --batch --no-tty --import
unset signing_subkey

for archive in "$@"; do
  if [[ ! -f "$archive.sig" ]]; then
    printf '%s\n' "$signing_passphrase" |
      gpg --batch --no-tty --pinentry-mode loopback --passphrase-fd 0 \
        --local-user "$signer!" --output "$archive.sig" --detach-sign "$archive"
  fi
  gpgv --status-fd 1 --keyring "$keyring" "$archive.sig" "$archive" |
    awk -v expected="$signer" '$2 == "VALIDSIG" && $3 == expected { ok = 1 } END { exit !ok }'
done
