#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# End to end check and pictures of Twins, with no screen and no virtual
# machine (ADR-0472, ADR-0474).
#
# Usage: run.sh identify              the real opener on a program file for
#                                     every sample of tests/twins/samples.json
#        run.sh shots THEME LANG      pictures of the question (and of what
#                                     follows "Don't ask again")
#
# THEME is dark or light, LANG one of en it fr de es nl. Pictures go to
# SHOTS (default out/beta1/shots/twins/). The packages of out/packages are
# installed in a throw-away overlay of an installed system image,
# GPU_ROOTFS (default out/gpu-session/rootfs, never changed); a package
# missing from out/packages comes from GPU_FALLBACK_PACKAGES (default: the
# main checkout's out/packages). The program draws offscreen
# (QT_QPA_PLATFORM=offscreen): what the compositor adds is not in the
# pictures. No Windows program is used: the files are made by check-list.py.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
FALLBACK="${GPU_FALLBACK_PACKAGES:-${OUT_DIR}/packages}"
SHOTS="${SHOTS:-${OUT_DIR}/beta1/shots/twins}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
install -d "${SHOTS}"

mode="${1:-}"
theme="${2:-dark}"
language="${3:-en}"
case "${mode}" in identify | shots) ;; *) die "usage: run.sh identify | shots THEME LANG" ;; esac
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

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
python3 "${REPO_ROOT}/tests/twins/check-list.py" --emit "${work}/programs"

podman run --rm --security-opt label=disable --network none \
    --volume "${OUT_DIR}/packages:/packages:ro" \
    --volume "${FALLBACK}:/fallback:ro" \
    --volume "${SHOTS}:/shots" \
    --volume "${work}/programs:/programs:ro" \
    --volume "${REPO_ROOT}/tests/twins:/tests:ro" \
    --volume "${REPO_ROOT}/tests/gpu:/gpu:ro" \
    --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
    --env "SCHEME=${scheme}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
    --env "MODE=${mode}" --env "DISTRO_ID=${DISTRO_ID}" --env "DISTRO_NAME=${DISTRO_NAME}" \
    --rootfs "${ROOTFS}:O" bash /tests/inner.sh
