#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of the Selvara Settings pages, with no screen and no virtual
# machine.
#
# Usage: shots.sh THEME LANG WIDTHxHEIGHT [PAGE...]
#
# THEME is dark or light, LANG one of en it fr de es nl, WIDTHxHEIGHT the
# size of the (offscreen) screen: the window opens at the size it chooses
# for that screen, as it would on a real one. Without PAGE every page of
# ours is taken (the ids of the kcm_<id>_* modules, short form: appearance,
# wallpaper, ...). Pictures go to SHOTS (default out/beta1/shots/settings/).
# The packages of out/packages (artwork, settings, design) are installed in
# a throw-away overlay of an installed system image, GPU_ROOTFS (default
# out/gpu-session/rootfs, read only here). The program draws offscreen
# (QT_QPA_PLATFORM=offscreen); WINDOW=WIDTHxHEIGHT resizes the window first,
# to see the whole of a long page: the pictures show what Qt Quick draws; the
# blur and the title bar of the compositor are not in them. The log lines
# of the run (texts cut short, QML errors) go to <shots>/log-*.txt.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
SHOTS="${SHOTS:-${OUT_DIR}/beta1/shots/settings}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
install -d "${SHOTS}"

theme="${1:-dark}"
language="${2:-en}"
size="${3:-1366x768}"
shift $(( $# > 3 ? 3 : $# ))
pages="$*"
[[ -n "${pages}" ]] || pages="appearance wallpaper dock topbar spotlight clipboard privacy updates accessibility trackpad cursors shortcuts battery drivers about general"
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
    --volume "${REPO_ROOT}/tests/settings:/tests:ro" \
    --volume "${REPO_ROOT}/tests/gpu:/gpu:ro" \
    --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
    --env "SCHEME=${scheme}" --env "SIZE=${size}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
    --env "WINDOW=${WINDOW:-}" --env "PAGES=${pages}" --env "DISTRO_ID=${DISTRO_ID}" \
    --rootfs "${ROOTFS}:O" bash /tests/inner-shots.sh
