#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Unpacks Debian's OVMF build into out/cache/ovmf (ADR-0184): its Secure
# Boot firmware with the Microsoft keys enrolled (OVMF_CODE_4M.secboot.fd,
# OVMF_VARS_4M.ms.fd), which boots Debian's signed shim as a PC with Secure
# Boot on does. The host's OVMF has no Microsoft keys.
# Usage: tests/vm/ovmf.sh
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${OUT_DIR}/cache/ovmf"
[[ -r "${DIR}/OVMF_CODE_4M.secboot.fd" && -r "${DIR}/OVMF_VARS_4M.ms.fd" ]] && exit 0
install -d "${OUT_DIR}/cache/ovmf-deb"
"${REPO_ROOT}/build/scripts/container.sh" run bash -c '
    set -euo pipefail
    cd /src/out/cache/ovmf-deb
    mkdir -p /tmp/apt-state/lists/partial /tmp/apt-cache/archives/partial
    apt-get -o Dir::State=/tmp/apt-state -o Dir::Cache=/tmp/apt-cache -o Debug::NoLocking=1 \
        -o Dir::State::status=/var/lib/dpkg/status update -qq
    apt-get -o Dir::State=/tmp/apt-state -o Dir::Cache=/tmp/apt-cache \
        -o Dir::State::status=/var/lib/dpkg/status download ovmf
    rm -rf root && dpkg-deb -x ovmf_*.deb root'
install -d "${DIR}"
cp -L "${OUT_DIR}/cache/ovmf-deb/root/usr/share/OVMF/OVMF_CODE_4M.secboot.fd" \
      "${OUT_DIR}/cache/ovmf-deb/root/usr/share/OVMF/OVMF_VARS_4M.ms.fd" "${DIR}/"
log "Secure Boot firmware in ${DIR}"
