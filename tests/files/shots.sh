#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures and checks of Selvara Files, with no screen and no virtual machine.
#
# Usage: shots.sh THEME NAME FOLDER [KEYS]
#
# THEME is dark or light, NAME the picture's name, FOLDER a folder of the
# test home (Pictures, Documents, ...; "." for the home itself), KEYS the
# keys pressed before the picture (GRAB_KEYS of tests/gpu/grab-windows.cpp).
# Environment: HOLD is the text of a tool button to press for a second
# (GRAB_HOLD); PLACES=old starts the user with the sidebar of an image made
# before the user folders were added (Home, one place of the user's own and
# the Trash); WINDOW is the window size (default 1000x620).
# The packages of FILES_DEBS (default out/packages/dolphin) are installed in
# a throw-away overlay of an installed system image, GPU_ROOTFS (default
# out/gpu-session/rootfs, read only here: set it to the lead's checkout when
# this one has no image). The picture goes to out/beta1/shots/polish/files/
# as NAME-THEME.png; the lines of grab-windows (titles, widgets) are printed
# and kept in NAME-THEME.log. The program draws offscreen with the Kvantum
# style of the system (QT_STYLE_OVERRIDE), so the picture shows what the
# widgets draw; the window frame and the compositor's blur are not in it.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
DEBS="${FILES_DEBS:-${OUT_DIR}/packages/dolphin}"
SHOTS="${OUT_DIR}/beta1/shots/polish/files"
FIXTURE="${OUT_DIR}/files-fixture"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
[[ -d "${DEBS}" ]] || die "no packages at ${DEBS}: set FILES_DEBS"
install -d "${SHOTS}"

theme="${1:-dark}"
name="${2:-files}"
folder="${3:-Pictures}"
keys="${4:-}"
scheme="${DISTRO_NAME}Dark"
[[ "${theme}" == light ]] && scheme="${DISTRO_NAME}Light"

# A small home: pictures, documents, one empty folder of every kind.
if [[ ! -d "${FIXTURE}/Pictures" ]]; then
    install -d "${FIXTURE}"/{Desktop,Documents/Projects,Downloads,Pictures,Music}
    while IFS=: read -r picture colour; do
        magick -size 640x400 "xc:${colour}" "${FIXTURE}/Pictures/${picture}"
    done <<'LIST'
Lake at dawn.jpg:#9db4c0
Misty valley.jpg:#2f5d3a
Mountain stream.jpg:#4b4f48
Winter forest.jpg:#c8d6d6
LIST
    printf 'Milk\nBread\nCoffee\n' > "${FIXTURE}/Documents/Shopping list.txt"
    printf 'Agenda\n1. Budget\n2. Dates\n' > "${FIXTURE}/Documents/Meeting notes.txt"
    printf 'Item,Cost\nRent,900\nFood,300\n' > "${FIXTURE}/Documents/Budget 2026.csv"
    : > "${FIXTURE}/Documents/archive.tar.gz"
fi

podman run --rm --security-opt label=disable \
    --volume "${DEBS}:/debs:ro" \
    --volume "${SHOTS}:/shots" \
    --volume "${FIXTURE}:/fixture:ro" \
    --volume "${REPO_ROOT}/tests/files:/tests:ro" \
    --volume "${REPO_ROOT}/tests/gpu:/gpu:ro" \
    --env "SCHEME=${scheme}" --env "THEME=${theme}" --env "NAME=${name}" \
    --env "FOLDER=${folder}" --env "KEYS=${keys}" --env "DISTRO_ID=${DISTRO_ID}" \
    --env "GRAB_DUMP_HIDDEN=${DUMP_HIDDEN:-}" --env "DUMP=${DUMP:-}" --env "HOLD=${HOLD:-}" --env "PLACES=${PLACES:-}" --env "WINDOW=${WINDOW:-1000x620}" \
    --volume "${REPO_ROOT}/packages/distro-icons/debian/app-icons.py:/app-icons.py:ro" \
    --rootfs "${ROOTFS}:O" bash /tests/inner-shots.sh | tee "${SHOTS}/${name}-${theme}.log"
