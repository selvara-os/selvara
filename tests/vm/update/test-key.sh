#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Makes a test guest trust the test signing key of local test sites
# (build/scripts/test-key.sh, ADR-0723), next to the release key: the public
# key goes to /etc/apt/keyrings/<id>-test.pgp and every <id>*.sources entry of
# the guest names both keys in Signed-By. Only for a throwaway guest disk.
#
# Usage (sourced by a VM test): trust_test_key VM_COMMAND
#   VM_COMMAND runs a shell command in the guest with stdin passed through
#   (for example the test's own "vm" function).
# shellcheck shell=bash

trust_test_key() {
    local run="$1" key
    key="$("${REPO_ROOT}/build/scripts/test-key.sh" public)" || return 1
    "${run}" "sudo install -d -m 0755 /etc/apt/keyrings && sudo tee /etc/apt/keyrings/${DISTRO_ID}-test.pgp >/dev/null && sudo chmod 0644 /etc/apt/keyrings/${DISTRO_ID}-test.pgp
        for f in /etc/apt/sources.list.d/${DISTRO_ID}*.sources; do
            [ -e \"\$f\" ] || continue
            grep -q '${DISTRO_ID}-test.pgp' \"\$f\" || sudo sed -i 's#^Signed-By: \\(/[^ ]*\\)\$#Signed-By: \\1 /etc/apt/keyrings/${DISTRO_ID}-test.pgp#' \"\$f\"
        done
        grep -h '^Signed-By' /etc/apt/sources.list.d/${DISTRO_ID}*.sources" < "${key}"
}
