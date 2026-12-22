#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The ISO end to end (ADR-0184), after make test-boot: for UEFI with Secure
# Boot on and for BIOS, it
#   1. boots the live system, checks our boot menu, the silent boot and
#      the automatic login into the live desktop with Welcome (Try) and with
#      the installer (Install);
#   2. installs on an empty disk without a network, through the installer's
#      pages, and checks its log for errors;
#   3. boots the installed system: our boot menu, the splash, the login
#      with the created user, Welcome at the first login; then make smoke;
#   4. runs make privacy on it (no outgoing connection, no service on the
#      network) and the memory budget (part of make smoke).
# Screenshots and logs go to out/iso-test/<firmware>/.
# Usage: tests/vm/test-install.sh [uefi|bios]...   (or make test-install)
# ISOTEST_FROM=firstboot skips the live and installation phases.
# ISOTEST_KEEP_RUNNING=1 does not stop the installed system at the end.
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ISOTEST="${REPO_ROOT}/tests/vm/isotest.py"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
STATE="${DEV_STATE_DIR}/iso-test"
ISOTEST_ISO="${OUT_DIR}/iso/${DISTRO_ISO_NAME}-amd64.iso"
ISOTEST_USER="tester"
export ISOTEST_ISO ISOTEST_USER DISTRO_ID

[[ -f "${ISOTEST_ISO}" ]] || die "no ISO at ${ISOTEST_ISO}: run make iso ARCH=amd64"
[[ -f "${ISOTEST_ISO}.sha256" ]] || die "no checksum file next to ${ISOTEST_ISO}"
(cd "$(dirname "${ISOTEST_ISO}")" && sha256sum --quiet -c "$(basename "${ISOTEST_ISO}").sha256") \
    || die "the ISO does not match its checksum file"
"${REPO_ROOT}/tests/vm/ovmf.sh"
export ISOTEST_OVMF_CODE="${OUT_DIR}/cache/ovmf/OVMF_CODE_4M.secboot.fd"
export ISOTEST_OVMF_VARS="${OUT_DIR}/cache/ovmf/OVMF_VARS_4M.ms.fd"

# The installed user's password and the SSH key of the tests, kept with the
# other developer state, never in the repository.
install -d -m 0700 "${STATE}"
[[ -f "${STATE}/id_ed25519" ]] || ssh-keygen -q -t ed25519 -N '' -C "${DISTRO_ID}-isotest" -f "${STATE}/id_ed25519"
[[ -f "${STATE}/user-password" ]] || (umask 077 && openssl rand -hex 8 > "${STATE}/user-password")
ISOTEST_PASSWORD="$(cat "${STATE}/user-password")"
ISOTEST_SSH_PUBKEY="$(cat "${STATE}/id_ed25519.pub")"
export ISOTEST_PASSWORD ISOTEST_SSH_PUBKEY

results=()
record() {
    results+=("$(printf '%-6s %-4s %s' "$1" "$2" "$3")")
}

run_firmware() {
    local firmware="$1" dir="${OUT_DIR}/iso-test/$1"
    install -d "${dir}"
    export DEVVM_INSTANCE="${firmware}"
    "${DEVVM}" stop >/dev/null 2>&1 || true

    # ISOTEST_FROM=firstboot starts again from the installed system's first
    # boot, on the disk a previous run installed.
    if [[ "${ISOTEST_FROM:-}" != firstboot ]]; then
    if ! python3 -I "${ISOTEST}" live "${firmware}" try; then
        record "${firmware}" FAIL "live with Welcome"
        return 1
    fi
    record "${firmware}" ok "live: menu, silent boot, desktop with Welcome"
    if ! python3 -I "${ISOTEST}" install "${firmware}"; then
        record "${firmware}" FAIL "install"
        return 1
    fi
    record "${firmware}" ok "install offline, live desktop with the installer, no errors"
    fi

    "${DEVVM}" start
    # Every installation has new SSH host keys.
    rm -f "${DEV_STATE_DIR}/iso-test/known_hosts-${firmware}"
    if python3 -I "${ISOTEST}" firstboot "${firmware}"; then
        record "${firmware}" ok "installed: boot menu, splash, login, Welcome"
    else
        record "${firmware}" FAIL "installed system first boot"
        "${DEVVM}" stop || true
        return 1
    fi
    # ISOTEST_UNTIL=firstboot stops after the first boot (no smoke, no
    # privacy), for a second firmware run beside a full one.
    if [[ "${ISOTEST_UNTIL:-}" == firstboot ]]; then
        "${DEVVM}" stop || true
        return 0
    fi
    if SMOKE_SHELL_APP="${DISTRO_ID}-shell" "${REPO_ROOT}/tests/smoke/smoke.sh" > "${OUT_DIR}/iso-test/${firmware}/smoke.log" 2>&1; then
        record "${firmware}" ok "make smoke on the installed system (memory within budget)"
    else
        record "${firmware}" FAIL "make smoke on the installed system, see ${OUT_DIR}/iso-test/${firmware}/smoke.log"
    fi
    if "${REPO_ROOT}/tests/privacy/privacy.sh" > "${OUT_DIR}/iso-test/${firmware}/privacy.log" 2>&1; then
        record "${firmware}" ok "make privacy: no outgoing connection, no listening service"
    else
        record "${firmware}" FAIL "make privacy, see ${OUT_DIR}/iso-test/${firmware}/privacy.log"
    fi
    # ISOTEST_KEEP_RUNNING=1 leaves the installed system running with the
    # session open, for a further test on it.
    [[ "${ISOTEST_KEEP_RUNNING:-}" == 1 ]] || "${DEVVM}" stop || true
}

firmwares=("$@")
(( ${#firmwares[@]} > 0 )) || firmwares=(uefi bios)
status=0
for firmware in "${firmwares[@]}"; do
    run_firmware "${firmware}" || status=1
done
printf '%s\n' "${results[@]}" | tee "${OUT_DIR}/iso-test/report.txt"
grep -q FAIL "${OUT_DIR}/iso-test/report.txt" && status=1
exit "${status}"
