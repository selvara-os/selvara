#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The test signing key of local test update sites (ADR-0723). It is not the
# release key and not the development key: it lives outside the repository
# in the developer state directory, in ~/.local/share/<id>-dev/test-gnupg,
# and its public part in ~/.local/share/<id>-dev/test-key/<id>-archive-keyring.pgp.
# publish-updates.sh signs every site outside out/updates with it; a VM test
# that serves such a site makes the guest trust this public key
# (tests/vm/update/test-key.sh). The release key is hidden from containers
# except for the publish scripts (container.sh, CONTAINER_RELEASE_KEY).
#
# Usage: test-key.sh ensure        create the key if needed, print its fingerprint
#        test-key.sh public        print the path of the public key
set -euo pipefail

# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
load_config

PUB="${DEV_STATE_DIR}/test-key/${DISTRO_ID}-archive-keyring.pgp"
case "${1:-}" in
    ensure)
        install -d -m 0700 "${DEV_STATE_DIR}/test-gnupg"
        "${REPO_ROOT}/build/scripts/container.sh" run \
            env GNUPGHOME=/dev-state/test-gnupg DEVKEY_UID="${DISTRO_NAME} test archive key, local test sites only <${DISTRO_MAINTAINER_EMAIL}>" \
            build/scripts/inner/devkey.sh export /dev-state/test-key >/dev/null
        [[ -s "${PUB}" ]] || die "the test key was not exported to ${PUB}"
        "${REPO_ROOT}/build/scripts/container.sh" run \
            env GNUPGHOME=/dev-state/test-gnupg DEVKEY_UID="${DISTRO_NAME} test archive key, local test sites only <${DISTRO_MAINTAINER_EMAIL}>" \
            build/scripts/inner/devkey.sh fingerprint
        ;;
    public)
        [[ -s "${PUB}" ]] || die "no test key yet: run test-key.sh ensure"
        printf '%s\n' "${PUB}"
        ;;
    *)
        die "usage: test-key.sh ensure|public"
        ;;
esac
