#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of Settings > Wallpaper, with no screen and no virtual machine.
#
# Usage: shots.sh THEME LANG WIDTHxHEIGHT [PAGE]
#
# THEME is dark or light, LANG one of en it fr de es nl, PAGE the Settings
# page (default kcm_selvara_wallpaper; kcm_selvara_about for the credits).
# The packages of out/packages (artwork, settings, shell, design) are
# installed in a throw-away overlay of an installed system image,
# GPU_ROOTFS (default out/gpu-session/rootfs, read only here: set it to the
# lead's checkout when this one has no image). Pictures go to
# out/beta1/shots/wallpapers/. The program draws offscreen
# (QT_QPA_PLATFORM=offscreen), so the picture shows what Qt Quick draws.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
SHOTS="${OUT_DIR}/beta1/shots/wallpapers"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
install -d "${SHOTS}"

theme="${1:-dark}"
language="${2:-en}"
size="${3:-1280x1500}"
page="${4:-kcm_${DISTRO_ID}_wallpaper}"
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

podman run --rm --security-opt label=disable \
    --volume "${OUT_DIR}/packages:/packages:ro" \
    --volume "${SHOTS}:/shots" \
    --volume "${REPO_ROOT}/tests/wallpapers:/tests:ro" \
    --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
    --env "SCHEME=${scheme}" --env "SIZE=${size}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
    --env "PAGE=${page}" --env "DISTRO_ID=${DISTRO_ID}" \
    --rootfs "${ROOTFS}:O" bash /tests/inner-shots.sh
