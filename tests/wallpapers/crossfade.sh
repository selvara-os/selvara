#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests the shell's cross-fade of the desktop picture (CrossFadeImage.qml)
# offscreen, in a throw-away overlay of an installed system image
# (GPU_ROOTFS, as shots.sh). Needs the shell source rendered by
# build-packages.sh (out/build/src/distro-shell). Usage: crossfade.sh [PACKAGE]
# (default: the Fold Blue wallpaper, whose two pictures differ most).
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config
ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
package="${1:-${DISTRO_ID}-fold-blue}"
work="${OUT_DIR}/wp-work/crossfade"
rm -rf "${work}"
install -d "${work}"
cp "${OUT_DIR}/build/src/distro-shell/src/qml/CrossFadeImage.qml" "${work}/"
cp "${REPO_ROOT}/tests/wallpapers/crossfade.qml" "${work}/"

podman run --rm --security-opt label=disable \
    --volume "${OUT_DIR}/packages:/packages:ro" --volume "${work}:/work" \
    --env "DISTRO_ID=${DISTRO_ID}" --env "PACKAGE=${package}" \
    --rootfs "${ROOTFS}:O" bash -c '
        dpkg -i --force-depends --force-confnew /packages/distro-artwork/*_all.deb >/dev/null 2>&1
        export HOME=/tmp/home XDG_RUNTIME_DIR=/tmp/xdg QT_QPA_PLATFORM=offscreen
        mkdir -p "${HOME}" "${XDG_RUNTIME_DIR}"; chmod 700 "${XDG_RUNTIME_DIR}"
        cd /work && timeout 60 qml6 --apptype gui -I /usr/lib/x86_64-linux-gnu/qt6/qml crossfade.qml /work "${PACKAGE}" 2>&1 | grep -E "crossfade|rror" || true'
python3 -I "${REPO_ROOT}/tests/wallpapers/crossfade.py" "${work}"
