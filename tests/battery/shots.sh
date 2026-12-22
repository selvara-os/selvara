#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of Settings > Battery
# (ADR-0484 to ADR-0486), with no screen and no virtual machine.
#
# Usage: shots.sh THEME LANG
#
# THEME is dark or light, LANG one of en it fr de es nl. The packages of
# out/packages (settings, design, artwork, features) are installed in
# a throw-away overlay of an installed system image, GPU_ROOTFS (default
# out/gpu-session/rootfs, read only here). The computer is made up: fake
# power_supply trees stand in for /sys (BATTERY_CARE_ROOT for the helper, a
# bind mount for the programs that look at /sys directly), a stand-in UPower
# answers on the session bus, and stand-ins for journalctl and systemctl list
# some apps. The programs draw offscreen: what the compositor adds (blur,
# the title bar) is not in the pictures. Pictures go to SHOTS (default
# out/beta1/shots/battery).
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${MAIN_ROOT}/out/gpu-session/rootfs}"
SHOTS="${SHOTS:-${MAIN_ROOT}/out/beta1/shots/battery}"
FAKE="${OUT_DIR}/build/battery-fake"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
install -d "${SHOTS}" "${FAKE}"

theme="${1:-dark}"
language="${2:-en}"
case "${language}" in
    en) locale="en_US.UTF-8" ;;
    it) locale="it_IT.UTF-8" ;;
    fr) locale="fr_FR.UTF-8" ;;
    de) locale="de_DE.UTF-8" ;;
    es) locale="es_ES.UTF-8" ;;
    nl) locale="nl_NL.UTF-8" ;;
    *) die "unknown language ${language}" ;;
esac
scheme="${DISTRO_NAME}Dark"
[[ "${theme}" == light ]] && scheme="${DISTRO_NAME}Light"

# The helper as the package installs it.
sed -e "s/@DISTRO_ID@/${DISTRO_ID}/g" -e "s/@DISTRO_MAINTAINER@/${DISTRO_NAME}/g" \
    "${REPO_ROOT}/packages/distro-base/battery-care/battery-care" >"${FAKE}/battery-care"
chmod +x "${FAKE}/battery-care"

# Three made-up computers: a laptop that allows the limit, one that does not,
# a desktop. Each tree is /sys/class/power_supply of its computer.
rm -rf "${FAKE:?}/laptop" "${FAKE:?}/locked" "${FAKE:?}/desktop"
for kind in laptop locked desktop; do
    mkdir -p "${FAKE}/${kind}/sys/class/power_supply/AC" "${FAKE}/${kind}/sys/module" "${FAKE}/${kind}/var/lib"
    printf 'Mains\n' >"${FAKE}/${kind}/sys/class/power_supply/AC/type"
done
for kind in laptop locked; do
    mkdir -p "${FAKE}/${kind}/sys/class/power_supply/BAT0"
    printf 'Battery\n' >"${FAKE}/${kind}/sys/class/power_supply/BAT0/type"
done
printf '100\n' >"${FAKE}/laptop/sys/class/power_supply/BAT0/charge_control_end_threshold"
printf '96\n' >"${FAKE}/laptop/sys/class/power_supply/BAT0/charge_control_start_threshold"
mkdir -p "${FAKE}/laptop/sys/module/thinkpad_acpi"
chmod -R a+rX "${FAKE}"

podman run --rm --security-opt label=disable --network none \
    --volume "${OUT_DIR}/packages:/packages:ro" \
    --volume "${SHOTS}:/shots" \
    --volume "${FAKE}:/fake" \
    --volume "${FAKE}/laptop/sys/class/power_supply:/sys/class/power_supply:ro" \
    --volume "${REPO_ROOT}/tests/battery:/tests:ro" \
    --volume "${REPO_ROOT}/tests/gpu:/gpu:ro" \
    --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
    --env "SCHEME=${scheme}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
    --env "DISTRO_ID=${DISTRO_ID}" --env "DISTRO_NAME=${DISTRO_NAME}" \
    --rootfs "${ROOTFS}:O" bash /tests/inner-shots.sh
