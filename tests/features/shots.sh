#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures and page lists of the Welcome app and the installer slideshow,
# with no screen and no virtual machine (ADR-0425, ADR-0426).
#
# Usage: shots.sh pages            the pages the Welcome app builds, one per line
#        shots.sh slide-ids        the slides the slideshow builds, one per line
#        shots.sh welcome THEME LANG WIDTHxHEIGHT PAGE...
#                                  pictures of the given pages (1 is the first)
#        shots.sh slides THEME LANG WIDTHxHEIGHT [INDEX...]
#                                  pictures of the slideshow (all slides
#                                  when no index is given), and slides.txt
#
# THEME is dark or light, LANG one of en it fr de es nl. The pictures go to
# out/beta1/shots/welcome-slides/. The packages of out/packages (the
# features package, the Welcome app, the installer) are installed in a
# throw-away overlay of an installed system image, GPU_ROOTFS (default
# out/gpu-session/rootfs); the image itself is never changed. Videos for
# the tests are the files of out/testvideos, which stand in for real ones.
# FEATURES_READY=1 also offers the settings still marked pending.
# The programs draw offscreen (QT_QPA_PLATFORM=offscreen), so the picture
# shows what Qt Quick draws, not what the compositor adds.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
SHOTS="${OUT_DIR}/beta1/shots/welcome-slides"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
install -d "${SHOTS}" "${OUT_DIR}/testvideos"

mode="${1:-}"
shift || true
theme="${1:-dark}"
language="${2:-en}"
size="${3:-1366x768}"
if (( $# >= 3 )); then shift 3; else shift $#; fi

case "${language}" in
    en) locale="en_US.UTF-8" ;;
    it) locale="it_IT.UTF-8" ;;
    fr) locale="fr_FR.UTF-8" ;;
    de) locale="de_DE.UTF-8" ;;
    es) locale="es_ES.UTF-8" ;;
    nl) locale="nl_NL.UTF-8" ;;
    *) die "unknown language ${language}" ;;
esac
scheme="SelvaraOSDark"
[[ "${theme}" == light ]] && scheme="SelvaraOSLight"

run_in_image() {
    podman run --rm --security-opt label=disable \
        --volume "${OUT_DIR}/packages:/packages:ro" \
        --volume "${OUT_DIR}/testvideos:/testvideos:ro" \
        --volume "${SHOTS}:/shots" \
        --volume "${REPO_ROOT}/tests/features:/tests:ro" \
        --volume "${REPO_ROOT}/packages/distro-installer/branding:/branding-src:ro" \
        --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
        --env "SCHEME=${scheme}" --env "SIZE=${size}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
        --env "ARGS=$*" --env "MODE=${mode}" --env "FEATURES_READY=${FEATURES_READY:-}" \
        --rootfs "${ROOTFS}:O" bash /tests/inner-shots.sh
}

case "${mode}" in
    pages|slide-ids|welcome|slides) run_in_image "$@" ;;
    *) die "usage: shots.sh pages | slide-ids | welcome THEME LANG SIZE PAGE... | slides THEME LANG SIZE [INDEX...]" ;;
esac
