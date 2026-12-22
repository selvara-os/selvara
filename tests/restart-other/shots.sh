#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of "Restart into Windows" (ADR-0483), with no screen and no
# virtual machine: the system menu with its row, the shell's confirmation
# (and the one after a refusal), the login screen with its button and its
# question, in the dark and the light theme (the login screen draws over
# its picture in both: the greeter's dark and light backdrops are shown).
#
# Usage: shots.sh [LANG...]   (default en it)
#
# Writes SHOTS (default out/beta1/shots/restart-windows/) and
# greeter-clicks.txt there (where the test clicks the login screen's
# button and Restart, at 1280x800). Runs offscreen
# (QT_QPA_PLATFORM=offscreen): what Qt Quick draws, without the blur and
# the compositor's shadows. Needs the packages of out/packages
# (distro-design, distro-shell, distro-artwork built) and GPU_ROOTFS
# (default out/gpu-session/rootfs of the main checkout, read only).
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
SHOTS="${SHOTS:-${OUT_DIR}/beta1/shots/restart-windows}"
SRC="${OUT_DIR}/build/src/distro-shell"
WORK="${OUT_DIR}/restart-shots"
DEV_IMAGE="${DEV_IMAGE:-localhost/polish-dev:trixie}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
[[ -d "${SRC}/src/qml" ]] || die "no rendered sources at ${SRC}: build distro-shell first"
install -d "${SHOTS}" "${WORK}/raw"
languages=("$@")
(( ${#languages[@]} > 0 )) || languages=(en it)

podman run --rm --security-opt label=disable \
    --volume "${REPO_ROOT}/tests:/tests:ro" --volume "${WORK}:/work" \
    "${DEV_IMAGE}" sh -c "cmake -S /tests/restart-other -B /work/build -DDISTRO_ID=${DISTRO_ID} -DCMAKE_BUILD_TYPE=Release >/dev/null && cmake --build /work/build -j4 >/dev/null"

rm -f "${WORK}"/raw/*.png "${WORK}"/raw/*.txt
for language in "${languages[@]}"; do
    case "${language}" in
        en) locale="en_US.UTF-8" ;; it) locale="it_IT.UTF-8" ;; fr) locale="fr_FR.UTF-8" ;;
        de) locale="de_DE.UTF-8" ;; es) locale="es_ES.UTF-8" ;; nl) locale="nl_NL.UTF-8" ;;
        *) die "unknown language ${language}" ;;
    esac
    for theme in dark light; do
        scheme="${DISTRO_NAME}Dark"
        [[ "${theme}" == light ]] && scheme="${DISTRO_NAME}Light"
        podman run --rm --security-opt label=disable \
            --volume "${OUT_DIR}/packages:/packages:ro" \
            --volume "${WORK}/build:/build:ro" \
            --volume "${SRC}/src/qml:/shellqml:ro" \
            --volume "${WORK}/raw:/raw" \
            --volume "${REPO_ROOT}/tests:/tests:ro" \
            --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
            --env "SCHEME=${scheme}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
            --env "DISTRO_ID=${DISTRO_ID}" \
            --rootfs "${ROOTFS}:O" bash /tests/restart-other/inner-shots.sh
    done
done
python3 -I "${REPO_ROOT}/tests/restart-other/compose.py" "${WORK}/raw" "${SHOTS}"
