#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of Whisper, and its menu tried with the keyboard, with no screen
# and no virtual machine (ADR-0477).
#
# Usage: shots.sh pictures THEME LANG   level, mark and menu pictures
#        shots.sh keys                  the keyboard on the menu: prints what
#                                       each key did
#        shots.sh wheel                 wheel and touchpad events through the
#                                       real handler: prints what it reported
#
# THEME is dark or light, LANG one of en it fr de es nl. Pictures go to
# SHOTS (default out/beta1/shots/whisper/). The real QML files of the shell
# are drawn offscreen (QT_QPA_PLATFORM=offscreen) in a throw-away overlay of
# an installed system image, GPU_ROOTFS (default out/gpu-session/rootfs,
# never changed); the design package comes from out/packages, else from
# GPU_FALLBACK_PACKAGES (default: the main checkout's out/packages). What
# the compositor adds (the blur behind the glass) is not in the pictures.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

mode="${1:-}"
theme="${2:-dark}"
language="${3:-en}"
case "${mode}" in pictures | keys | wheel) ;; *) die "usage: shots.sh pictures THEME LANG | keys | wheel" ;; esac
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

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
FALLBACK="${GPU_FALLBACK_PACKAGES:-${OUT_DIR}/packages}"
SHOTS="${SHOTS:-${OUT_DIR}/beta1/shots/whisper}"
WORK="${WHISPER_WORK:-${OUT_DIR}/whisper}"
SHELL_SRC="${SHELL_SRC:-${OUT_DIR}/build/src/distro-shell}"
ENGINE="$(container_engine)"
IMAGE="localhost/${DISTRO_ID}-whisper-dev:${DEBIAN_SUITE}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
"${ENGINE}" image exists "${IMAGE}" || die "no image ${IMAGE}: run tests/whisper/run.sh unit first"
install -d "${SHOTS}" "${WORK}/harness-build" "${WORK}/stage" "${OUT_DIR}/packages"

# The harness and the QML of the shell, with the branding tokens filled in.
export DISTRO_MAINTAINER="${DISTRO_MAINTAINER_NAME} <${DISTRO_MAINTAINER_EMAIL}>" DISTRO_KEYRING_NAME="${DISTRO_ID}-archive-keyring"
if [[ "${SHELL_SRC}" == "${OUT_DIR}/build/src/distro-shell" ]]; then
    python3 -I "${REPO_ROOT}/build/scripts/render.py" "${REPO_ROOT}/packages/distro-shell" "${SHELL_SRC}"
fi
python3 -I "${REPO_ROOT}/build/scripts/render.py" "${REPO_ROOT}/tests/whisper/harness" "${WORK}/harness-src"

# Built and the translations compiled in the image that has the compilers.
"${ENGINE}" run --rm --security-opt label=disable --network none \
    --volume "${SHELL_SRC}:/shell:ro" --volume "${WORK}/harness-src:/harness:ro" \
    --volume "${WORK}/harness-build:/build" --volume "${WORK}/stage:/stage" \
    --env "DISTRO_ID=${DISTRO_ID}" "${IMAGE}" bash -c '
        set -euo pipefail
        cmake -S /harness -B /build -DCMAKE_BUILD_TYPE=Release >/build/configure.log 2>&1 || { tail -20 /build/configure.log >&2; exit 1; }
        cmake --build /build >/build/build.log 2>&1 || { grep -E "error" /build/build.log | head >&2; exit 1; }
        rm -rf /stage/qml /stage/locale
        mkdir -p /stage/qml
        cp /build/whisper-shots /stage/whisper-shots
        cp /harness/Shots.qml /stage/qml/
        for f in WhisperLevel WhisperMark WhisperRows WhisperWheel DockMenuRows MenuRow; do cp "/shell/src/qml/${f}.qml" /stage/qml/; done
        for po in /shell/po/*/*.po; do
            lang="$(basename "$(dirname "${po}")")"
            mkdir -p "/stage/locale/${lang}/LC_MESSAGES"
            msgfmt -o "/stage/locale/${lang}/LC_MESSAGES/${DISTRO_ID}-shell.mo" "${po}"
        done'

"${ENGINE}" run --rm --interactive --security-opt label=disable --network none \
    --volume "${OUT_DIR}/packages:/packages:ro" --volume "${FALLBACK}:/fallback:ro" \
    --volume "${SHOTS}:/shots" --volume "${WORK}/stage:/stage:ro" \
    --env "LANGUAGE=${language}" --env "LANG=${locale}" --env "LC_ALL=${locale}" \
    --env "SCHEME=${scheme}" --env "THEME=${theme}" --env "LANGCODE=${language}" \
    --env "MODE=${mode}" --env "DISTRO_ID=${DISTRO_ID}" --env "DISTRO_NAME=${DISTRO_NAME}" \
    --rootfs "${ROOTFS}:O" bash -s < "${REPO_ROOT}/tests/whisper/inner-shots.sh"
