#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The installer's NVIDIA Kepler path end to end in a virtual machine
# (ADR-0310), with no network: the machine's graphics card reads as a
# Quadro K4100M (10de:11b7) through the test override of gpu-detect, the
# installer installs NVIDIA's 470 driver from the ISO, builds and signs its
# module, turns nouveau off and makes the X11 session the login default;
# the installed system logs in to X11 and its boot check logs the driver
# state. With Secure Boot on, the driver key is then approved on the
# firmware's key screen and the module's signature is accepted. The module
# cannot drive a card in a virtual machine; everything up to loading it is
# checked. Then gpu-detect is asked about a Maxwell-to-Ada, an RTX 50, an
# older NVIDIA, an Intel and an AMD card.
# Steps hybrid-on and hybrid-off do the same with the Dell's switchable
# mode (ADR-0310): the machine starts on an Intel HD 4600 (8086:0416) and
# has the K4100M too; results go to out/iso-test-kepler-hybrid/.
# Usage: tests/vm/test-install-kepler.sh [on|off|hybrid-on|hybrid-off|detect]...
#        (default: on off hybrid-off detect)
# Results: out/iso-test-kepler/report.txt, screenshots and logs next to it.
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

KEPLER="${REPO_ROOT}/tests/vm/kepler.py"
STATE="${DEV_STATE_DIR}/iso-test"
OUT="${OUT_DIR}/iso-test-kepler"
ISOTEST_ISO="${OUT_DIR}/iso/${DISTRO_ISO_NAME}-amd64.iso"
ISOTEST_USER="tester"
export ISOTEST_ISO ISOTEST_USER DISTRO_ID

[[ -f "${ISOTEST_ISO}" ]] || die "no ISO at ${ISOTEST_ISO}: run make iso ARCH=amd64"
[[ -f "${ISOTEST_ISO}.sha256" ]] || die "no checksum file next to ${ISOTEST_ISO}"
(cd "$(dirname "${ISOTEST_ISO}")" && sha256sum --quiet -c "$(basename "${ISOTEST_ISO}").sha256") \
    || die "the ISO does not match its checksum file"
"${REPO_ROOT}/tests/vm/ovmf.sh"
ovmf="${OUT_DIR}/cache/ovmf"
# Without Secure Boot: the same firmware with no keys enrolled.
if [[ ! -r "${ovmf}/OVMF_VARS_4M.fd" ]]; then
    cp "${OUT_DIR}/cache/ovmf-deb/root/usr/share/OVMF/OVMF_VARS_4M.fd" "${ovmf}/"
fi
export ISOTEST_OVMF_CODE="${ovmf}/OVMF_CODE_4M.secboot.fd"

install -d -m 0700 "${STATE}"
[[ -f "${STATE}/user-password" ]] || (umask 077 && openssl rand -hex 8 > "${STATE}/user-password")
ISOTEST_PASSWORD="$(cat "${STATE}/user-password")"
ISOTEST_SSH_PUBKEY=""
export ISOTEST_PASSWORD ISOTEST_SSH_PUBKEY

install -d "${OUT}"
results=()
record() {
    results+=("$(printf '%-8s %-4s %s' "$1" "$2" "$3")")
}

vm() {
    flock "${OUT_DIR}/.vm.lock" python3 -I "${KEPLER}" "$@"
}

run_secure_boot() {
    local sb="$1" name
    export ISOTEST_TEST_GPU
    install -d "${OUT}"
    name="$([[ "${sb}" == on ]] && echo uefi || echo uefi-nosb)"
    if [[ "${sb}" == on ]]; then
        export ISOTEST_OVMF_VARS="${ovmf}/OVMF_VARS_4M.ms.fd"
    else
        export ISOTEST_OVMF_VARS="${ovmf}/OVMF_VARS_4M.fd"
    fi
    if ! vm install "${sb}" > "${OUT}/${name}-install.log" 2>&1; then
        record "sb-${sb}" FAIL "offline install with the Kepler card, see ${OUT}/${name}-install.log"
        return 1
    fi
    record "sb-${sb}" ok "offline install with the Kepler card"
    if vm installed "${sb}" > "${OUT}/${name}-installed.log" 2>&1; then
        record "sb-${sb}" ok "installed system: 470 built, signed, nouveau off, X11 session (${OUT}/${name}/uefi/checks.txt)"
    else
        record "sb-${sb}" FAIL "installed system checks, see ${OUT}/${name}/uefi/checks.txt"
        return 1
    fi
    if [[ "${sb}" == on ]]; then
        if vm enroll > "${OUT}/${name}-enroll.log" 2>&1; then
            record "sb-${sb}" ok "driver key approved on the key screen, module signature accepted"
        else
            record "sb-${sb}" FAIL "key approval, see ${OUT}/${name}-enroll.log"
            return 1
        fi
    fi
}

run_detect() {
    local id expected got
    export ISOTEST_OVMF_VARS="${ovmf}/OVMF_VARS_4M.ms.fd"
    # Card id, then the driver gpu-detect must choose.
    # Cards (the first starts the machine), then the driver and the mode
    # gpu-detect must find.
    local out
    while read -r id expected; do
        out="$(vm detect "${id}" 2>"${OUT}/detect-${id//[:,]/-}.log" | tr -d '\r')"
        got="$(sed -n "s/^GPU_CHOICE='\(.*\)'.*/\1/p" <<< "${out}") $(sed -n "s/^GPU_MODE='\(.*\)'.*/\1/p" <<< "${out}")"
        if [[ "${got}" == "${expected/,/ }" ]]; then
            record detect ok "${id} -> ${got}"
        else
            record detect FAIL "${id} -> '${got}', expected ${expected/,/ }"
        fi
    done <<'IDS'
10de:11b7 nvidia-470,discrete
8086:0416,10de:11b7 nvidia-470,hybrid
8086:0416 none,none
10de:2584 nvidia,discrete
8086:591b,10de:1c82 nvidia,hybrid
10de:2b85 nvidia-newer,discrete
10de:2d04 nvidia-newer,discrete
10de:1040 none,discrete
1002:73bf none,none
IDS
}

steps=("$@")
(( ${#steps[@]} > 0 )) || steps=(on off hybrid-off detect)
status=0
for step in "${steps[@]}"; do
    case "${step}" in
        on|off) ISOTEST_TEST_GPU=10de:11b7 OUT="${OUT_DIR}/iso-test-kepler" run_secure_boot "${step}" || status=1 ;;
        hybrid-on|hybrid-off)
            ISOTEST_TEST_GPU=8086:0416,10de:11b7 OUT="${OUT_DIR}/iso-test-kepler-hybrid" \
                run_secure_boot "${step#hybrid-}" || status=1 ;;
        detect) run_detect ;;
        *) die "unknown step ${step}: on, off, hybrid-on, hybrid-off or detect" ;;
    esac
done
printf '%s\n' "${results[@]}" | tee "${OUT}/report.txt"
grep -q FAIL "${OUT}/report.txt" && status=1
exit "${status}"
