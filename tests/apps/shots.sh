#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures and layout checks of the Text Editor, Preview, Store and Welcome,
# with no screen and no virtual machine (ADR-0453 to ADR-0457).
#
# Usage: shots.sh THEME LANG APP...
#
# THEME is dark or light, LANG one of en it fr de es nl, APP one of
# text-editor, preview, store, app-icons (the Store's icons alone), welcome. Pictures and the log of each run go
# to SHOTS (default out/beta1/shots/apps/); check-apps.py reads them.
# The packages of out/packages are installed in a throw-away overlay of an
# installed system image, GPU_ROOTFS (default out/gpu-session/rootfs, read
# only here); a package missing from out/packages comes from
# GPU_FALLBACK_PACKAGES (default: the main checkout's out/packages).
# BINARIES=DIR puts the programs found there first in PATH, to try a build
# that is not packaged yet. The programs draw offscreen
# (QT_QPA_PLATFORM=offscreen): what the compositor adds (blur behind glass,
# the title bar) is not in the pictures.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
FALLBACK="${GPU_FALLBACK_PACKAGES:-${OUT_DIR}/packages}"
SHOTS="${SHOTS:-${OUT_DIR}/beta1/shots/apps}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
[[ -d "${FALLBACK}" ]] || FALLBACK="${OUT_DIR}/packages"
install -d "${SHOTS}"

theme="${1:-dark}"
language="${2:-en}"
shift $(( $# > 2 ? 2 : $# ))
apps="$*"
[[ -n "${apps}" ]] || die "usage: shots.sh THEME LANG APP..."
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

binaries=()
if [[ -n "${BINARIES:-}" ]]; then
    binaries=(--volume "${BINARIES}:/override:ro")
fi

podman run --rm --security-opt label=disable --network none \
    --volume "${OUT_DIR}/packages:/packages:ro" \
    --volume "${FALLBACK}:/fallback:ro" \
    --volume "${SHOTS}:/shots" \
    --volume "${REPO_ROOT}/tests/apps:/tests:ro" \
    --volume "${REPO_ROOT}/tests/gpu:/gpu:ro" \
    --volume "${REPO_ROOT}/packages/distro-store/src/qml:/storeqml:ro" \
    "${binaries[@]}" \
    --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
    --env "SCHEME=${scheme}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
    --env "APPS=${apps}" --env "DISTRO_ID=${DISTRO_ID}" --env "DISTRO_NAME=${DISTRO_NAME}" \
    --rootfs "${ROOTFS}:O" bash /tests/inner-shots.sh
