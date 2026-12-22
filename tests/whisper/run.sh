#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests of Whisper (ADR-0475 to ADR-0477), with no screen, no sound card and
# no virtual machine.
#
# Usage: run.sh unit               the rules that need no sound server
#        run.sh pipewire           the real thing: a PipeWire, WirePlumber and
#                                  pipewire-pulse started for the test, two
#                                  null outputs, test players that say they
#                                  are two applications
#        run.sh shots THEME LANG   pictures of the level, the mark and the
#                                  menu (offscreen) to SHOTS
#
# THEME is dark or light, LANG one of en it fr de es nl. SHELL_SRC is the
# rendered source of the shell (default: rendered here from the checkout);
# tests change a copy of it to prove that a test fails on a broken rule.
# The build directory and the pictures stay under out/ (never committed).
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

mode="${1:-}"
case "${mode}" in unit | pipewire | shots) ;; *) die "usage: run.sh unit | pipewire | shots THEME LANG" ;; esac

ENGINE="$(container_engine)"
IMAGE="localhost/${DISTRO_ID}-whisper-dev:${DEBIAN_SUITE}"
WORK="${WHISPER_WORK:-${OUT_DIR}/whisper}"
SHELL_SRC="${SHELL_SRC:-${OUT_DIR}/build/src/distro-shell}"
install -d "${WORK}/build"

if ! "${ENGINE}" image exists "${IMAGE}"; then
    log "building ${IMAGE}"
    "${ENGINE}" build --tag "${IMAGE}" --file "${REPO_ROOT}/tests/whisper/Containerfile" "${REPO_ROOT}/tests/whisper"
fi

# Branding tokens in the sources (@DISTRO_ID@ and the others).
render() {
    local dir="$1"
    DISTRO_MAINTAINER="${DISTRO_MAINTAINER_NAME} <${DISTRO_MAINTAINER_EMAIL}>" DISTRO_KEYRING_NAME="${DISTRO_ID}-archive-keyring" \
        python3 -I "${REPO_ROOT}/build/scripts/render.py" "${REPO_ROOT}/packages/${dir}" "${OUT_DIR}/build/src/${dir}"
}
if [[ "${SHELL_SRC}" == "${OUT_DIR}/build/src/distro-shell" ]]; then
    export DISTRO_MAINTAINER="${DISTRO_MAINTAINER_NAME} <${DISTRO_MAINTAINER_EMAIL}>" DISTRO_KEYRING_NAME="${DISTRO_ID}-archive-keyring"
    render distro-shell
fi

case "${mode}" in
    unit | pipewire)
        "${ENGINE}" run --rm --security-opt label=disable --network none \
            --volume "${SHELL_SRC}:/shell:ro" \
            --volume "${WORK}/build:/build" \
            --volume "${REPO_ROOT}/tests/whisper:/tests:ro" \
            --env "MODE=${mode}" --env "WHISPER_REPEAT=${WHISPER_REPEAT:-1}" --env "WHISPER_TEST_ARGS=${WHISPER_TEST_ARGS:-}" --env "WHISPER_NO_DROPIN=${WHISPER_NO_DROPIN:-}" "${IMAGE}" bash /tests/inner.sh
        ;;
    shots)
        die "pictures: see tests/whisper/shots.sh"
        ;;
esac
