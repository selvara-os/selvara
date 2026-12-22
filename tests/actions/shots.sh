#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of the Actions menu and of Settings > Selvara Actions, with no
# screen and no virtual machine (ADR-0461).
#
# Usage: shots.sh THEME LANG
#
# THEME is dark or light, LANG one of en it fr de es nl. Writes to SHOTS
# (default out/beta1/shots/actions/):
#   menu-<theme>-<lang>.png        the real menu of the shell with the real
#                                  catalogue's names, on a stand-in desktop
#   menu-full-<theme>-en.png       (en only) the menu as it will look with the
#                                  other features: stand-in rows
#   page-<theme>-<lang>.png        the real page, with the real registry of
#                                  the shell behind it (tests/actions/
#                                  actions-fixture) and the real catalogue
#   page-full-<theme>-en.png       (en only) the page with stand-in actions
#                                  in both lists
# The programs run offscreen (QT_QPA_PLATFORM=offscreen): the pictures show
# what Qt Quick draws; the blur and the compositor's shadows are not in
# them. Needs run.sh's build (out/actions-tests/build), the packages of
# out/packages and GPU_ROOTFS (default out/gpu-session/rootfs).
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
SHOTS="${SHOTS:-${OUT_DIR}/beta1/shots/actions}"
SRC="${OUT_DIR}/build/src/distro-shell"
WORK="${OUT_DIR}/actions-tests"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
[[ -x "${WORK}/build/qml-host" ]] || die "no ${WORK}/build: run tests/actions/run.sh first"
install -d "${SHOTS}"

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

podman run --rm --security-opt label=disable \
    --volume "${OUT_DIR}/packages:/packages:ro" \
    --volume "${WORK}/build:/build:ro" \
    --volume "${SRC}/src/qml:/shellqml:ro" \
    --volume "${SRC}/data/actions:/catalogue:ro" \
    --volume "${SHOTS}:/shots" \
    --volume "${REPO_ROOT}/tests/actions:/tests:ro" \
    --volume "${REPO_ROOT}/tests/gpu:/gpu:ro" \
    --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
    --env "SCHEME=${scheme}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
    --env "DISTRO_ID=${DISTRO_ID}" \
    --rootfs "${ROOTFS}:O" bash /tests/inner-shots.sh
