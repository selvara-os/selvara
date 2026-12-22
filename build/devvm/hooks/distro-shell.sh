#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Dev VM hook, run on the host after `make vm-install PKG=distro-shell`.
# Makes SDDM autologin use our session (ADR-0109). If the VM is already in
# our session only the shell unit restarts; otherwise the VM reboots, since
# SDDM autologin happens only once per boot.
set -euo pipefail

# shellcheck source=../../scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../scripts/lib.sh"
load_config

devvm="${REPO_ROOT}/build/devvm/devvm.sh"
result="$("${devvm}" ssh "DISTRO_ID='${DISTRO_ID}' bash -s" <<'GUEST'
set -euo pipefail
sudo sed -i -E "s/^Session=.*/Session=${DISTRO_ID}.desktop/" /etc/sddm.conf.d/10-devvm-autologin.conf
current="$(systemctl --user show-environment | sed -n 's/^DESKTOP_SESSION=//p')"
if [[ "${current}" == "${DISTRO_ID}" ]]; then
    systemctl --user daemon-reload
    systemctl --user restart "${DISTRO_ID}-shell.service"
    echo "restarted ${DISTRO_ID}-shell.service"
else
    echo "reboot"
fi
GUEST
)"
if [[ "${result}" == reboot ]]; then
    log "rebooting the dev VM into the ${DISTRO_ID} session"
    "${devvm}" stop
    "${devvm}" start
else
    log "${result}"
fi
