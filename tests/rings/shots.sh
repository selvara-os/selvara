#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of the Rings app and of Settings > Rings (ADR-0464), with no
# screen and no virtual machine.
#
# Usage: shots.sh THEME LANG
#
# THEME is dark or light, LANG one of en it fr de es nl. The packages of
# out/packages (rings, settings, design, artwork) are installed in a
# throw-away overlay of an installed system image, GPU_ROOTFS (default
# out/gpu-session/rootfs, read only here); a package missing from
# out/packages comes from GPU_FALLBACK_PACKAGES. The rings are sample data
# written where the helper writes them (/run/<id>/rings), and a stand-in
# helper answers the app, so no ring is made. Pictures and the log go to
# SHOTS (default out/beta1/shots/rings/). The programs draw offscreen: what
# the compositor adds (blur, the title bar) is not in the pictures.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
FALLBACK="${GPU_FALLBACK_PACKAGES:-${OUT_DIR}/packages}"
SHOTS="${SHOTS:-${OUT_DIR}/beta1/shots/rings}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
[[ -d "${FALLBACK}" ]] || FALLBACK="${OUT_DIR}/packages"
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

podman run --rm --security-opt label=disable --network none \
    --volume "${OUT_DIR}/packages:/packages:ro" \
    --volume "${FALLBACK}:/fallback:ro" \
    --volume "${SHOTS}:/shots" \
    --volume "${REPO_ROOT}/tests/rings:/tests:ro" \
    --volume "${REPO_ROOT}/tests/gpu:/gpu:ro" \
    --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
    --env "SCHEME=${scheme}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
    --env "DISTRO_ID=${DISTRO_ID}" --env "DISTRO_NAME=${DISTRO_NAME}" \
    --rootfs "${ROOTFS}:O" bash /tests/inner-shots.sh
