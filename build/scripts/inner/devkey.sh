#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs inside the build container. Manages the development archive signing key
# kept in $GNUPGHOME (the developer state directory, never the repository).
#
# Usage: devkey.sh ensure          create the key if it does not exist
#        devkey.sh fingerprint     print the key fingerprint
#        devkey.sh export DIR      write DIR/<id>-archive-keyring.pgp (binary)
set -euo pipefail

# shellcheck source=../lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../lib.sh"
load_config

: "${GNUPGHOME:?GNUPGHOME must point to the developer state directory}"
# DEVKEY_UID names another key of the same kind (build/scripts/test-key.sh).
KEY_UID="${DEVKEY_UID:-${DISTRO_NAME} development archive key <${DISTRO_MAINTAINER_EMAIL}>}"

fingerprint() {
    gpg --batch --with-colons --list-secret-keys -- "=${KEY_UID}" 2>/dev/null \
        | awk -F: '$1 == "fpr" { print $10; exit }'
}

ensure() {
    install -d -m 0700 "${GNUPGHOME}"
    if [[ -z "$(fingerprint)" ]]; then
        log "generating development archive key: ${KEY_UID}"
        # Ed25519 signing key without passphrase or expiry: development only.
        gpg --batch --pinentry-mode loopback --passphrase '' \
            --quick-gen-key "${KEY_UID}" ed25519 sign never >&2
    fi
    fingerprint
}

case "${1:-}" in
    ensure)
        ensure
        ;;
    fingerprint)
        fpr="$(fingerprint)"
        [[ -n "${fpr}" ]] || die "no development archive key: run 'devkey.sh ensure'"
        printf '%s\n' "${fpr}"
        ;;
    export)
        dir="${2:?usage: devkey.sh export DIR}"
        fpr="$(ensure)"
        install -d "${dir}"
        gpg --batch --export --export-options export-minimal "${fpr}" \
            > "${dir}/${DISTRO_ID}-archive-keyring.pgp"
        ;;
    *)
        die "usage: devkey.sh ensure|fingerprint|export DIR"
        ;;
esac
