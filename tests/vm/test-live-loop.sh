#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Boots the live ISO many times in a row through isotest.py's live phase
# (boot menu, silent boot, automatic login into the live session), to catch
# a failure that shows only in some boots (ADR-0433). Each boot holds the
# lock that every test VM on the host shares, so it waits for the other
# VMs and never runs beside them. A failed boot keeps its logs and
# screenshots in out/live-loop/<date>-<firmware>-<n>/; every boot keeps the order
# in which the live user, the text consoles and the login screen came up
# (out/live-loop/trace/) and adds one line to out/live-loop/summary.txt.
# Usage: tests/vm/test-live-loop.sh COUNT [bios|uefi]...   (default: bios)
# ISOTEST_ISO chooses another ISO, ISOTEST_VM_LOCK another lock file,
# LIVE_LOOP_ENTRY the boot menu entry (try, install, or both, alternating;
# default both), ISOTEST_DISPLAY the graphics card (vga or virtio, default
# vga), ISOTEST_QEMU the QEMU program and LIVE_LOOP_FIRST the number of the
# first boot (to continue a stopped loop). While a package build or lint
# container runs, a boot waits for it to end, holding the lock: the host
# runs at most one virtual machine beside a build, so that it never swaps.
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

COUNT="${1:-}"
[[ "${COUNT}" =~ ^[1-9][0-9]*$ ]] || die "usage: $0 COUNT [bios|uefi]..."
shift
firmwares=("$@")
(( ${#firmwares[@]} > 0 )) || firmwares=(bios)
for firmware in "${firmwares[@]}"; do
    [[ "${firmware}" == bios || "${firmware}" == uefi ]] || die "unknown firmware: ${firmware}"
done
ENTRY="${LIVE_LOOP_ENTRY:-both}"
[[ "${ENTRY}" =~ ^(try|install|both)$ ]] || die "LIVE_LOOP_ENTRY must be try, install or both"

ISOTEST="${REPO_ROOT}/tests/vm/isotest.py"
ISOTEST_ISO="${ISOTEST_ISO:-${OUT_DIR}/iso/${DISTRO_ISO_NAME}-amd64.iso}"
VM_LOCK="${ISOTEST_VM_LOCK:-${OUT_DIR}/.vm.lock}"
LOOP_DIR="${OUT_DIR}/live-loop"
ISOTEST_LIVE_TRACE=1
ISOTEST_DISPLAY="${ISOTEST_DISPLAY:-vga}"
export ISOTEST_ISO ISOTEST_LIVE_TRACE ISOTEST_DISPLAY DISTRO_ID

[[ -f "${ISOTEST_ISO}" ]] || die "no ISO at ${ISOTEST_ISO}: run make iso ARCH=amd64"
[[ -f "${ISOTEST_ISO}.sha256" ]] || die "no checksum file next to ${ISOTEST_ISO}"
(cd "$(dirname "${ISOTEST_ISO}")" && sha256sum --quiet -c "$(basename "${ISOTEST_ISO}").sha256") \
    || die "the ISO does not match its checksum file"
if [[ " ${firmwares[*]} " == *" uefi "* ]]; then
    "${REPO_ROOT}/tests/vm/ovmf.sh"
    export ISOTEST_OVMF_CODE="${OUT_DIR}/cache/ovmf/OVMF_CODE_4M.secboot.fd"
    export ISOTEST_OVMF_VARS="${OUT_DIR}/cache/ovmf/OVMF_VARS_4M.ms.fd"
fi
install -d "${LOOP_DIR}/trace"

FIRST="${LIVE_LOOP_FIRST:-1}"
[[ "${FIRST}" =~ ^[1-9][0-9]*$ ]] || die "LIVE_LOOP_FIRST must be a positive number"
ENGINE="$(container_engine)"
export ENGINE

# Run inside the lock: wait while a container runs a package build
# (build/scripts/) or a lint, then start the boot.
# shellcheck disable=SC2016
WAIT_FOR_BUILDS='while "${ENGINE}" ps --no-trunc --format "{{.Command}}" 2>/dev/null | grep -qE "build/scripts/|lint"; do sleep 20; done; exec "$@"'

failures=0
for n in $(seq "${FIRST}" $((FIRST + COUNT - 1))); do
    for firmware in "${firmwares[@]}"; do
        entry="${ENTRY}"
        if [[ "${entry}" == both ]]; then
            if (( n % 2 == 1 )); then entry=try; else entry=install; fi
        fi
        dir="${OUT_DIR}/iso-test/${firmware}"
        rm -f "${dir}/live-${entry}"-*.log "${dir}/live-${entry}"-*.png
        start="$(date +%T)"
        tag="$(date +%Y%m%d-%H%M%S)-${firmware}-${ISOTEST_DISPLAY}-${n}"
        # The install entry starts as the install phase does (empty disk,
        # early serial login), where the failure of ADR-0433 was first seen.
        like_install=0
        [[ "${entry}" == install ]] && like_install=1
        if ISOTEST_LIVE_LIKE_INSTALL="${like_install}" flock "${VM_LOCK}" bash -c "${WAIT_FOR_BUILDS}" wait-for-builds python3 -I "${ISOTEST}" live "${firmware}" "${entry}" > "${LOOP_DIR}/last.log" 2>&1; then
            result=ok
            cp -a "${dir}/live-${entry}-trace.log" "${LOOP_DIR}/trace/${tag}.log" 2>/dev/null || true
        else
            result=FAIL
            failures=$((failures + 1))
            keep="${LOOP_DIR}/${tag}"
            install -d "${keep}"
            cp -a "${LOOP_DIR}/last.log" "${keep}/isotest.log"
            cp -a "${dir}/live-${entry}"-*.log "${dir}/live-${entry}"-*.png "${keep}/" 2>/dev/null || true
        fi
        line="$(printf '%s %-4s %-6s %3d %-7s %s-%s' "$(date +%F)" "${firmware}" "${ISOTEST_DISPLAY}" "${n}" "${entry}" "${start}" "$(date +%T)") ${result}"
        printf '%s\n' "${line}" | tee -a "${LOOP_DIR}/summary.txt"
    done
done
printf 'done: %d boots per firmware (%s, %s), %d failed\n' "${COUNT}" "${firmwares[*]}" "${ISOTEST_DISPLAY}" "${failures}" | tee -a "${LOOP_DIR}/summary.txt"
(( failures == 0 ))
