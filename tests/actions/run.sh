#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The tests of the Actions menu that need more than the package build
# gives (ADR-0461), with no screen and no virtual machine:
#   1. the catalogue check (tests/actions/check-catalogue.py);
#   2. actionregistrytest again, and actionservicetest: the shell's registry against a session bus and the
#      real shortcut daemon (Meta+A registered, a change over D-Bus reaches
#      the daemon, a feature's words go with its connection);
#   3. MenuTest.qml: the real ActionsMenu of the shell (ShellPopup, MenuRow)
#      opens when the registry's menu signal fires, closes on a second one,
#      runs a row's action, and stays closed with no action.
#
# Usage: run.sh [--broken]
# Needs the packages of out/packages (distro-shell built, so its rendered
# sources are in out/build/src/distro-shell; distro-design) and a system
# image, GPU_ROOTFS (default out/gpu-session/rootfs, read only here).
# --broken runs the checks against a deliberately broken case and must
# fail: the menu does not listen to the registry, Meta+A is not the menu's
# default and the user's removals are not kept.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

broken=0
[[ "${1:-}" == "--broken" ]] && broken=1

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
SRC="${OUT_DIR}/build/src/distro-shell"
WORK="${OUT_DIR}/actions-tests"
DEV_IMAGE="${DEV_IMAGE:-localhost/polish-dev:trixie}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
[[ -f "${SRC}/src/actionregistry.cpp" ]] || die "no rendered sources at ${SRC}: build distro-shell first"
mkdir -p "${WORK}"

python3 -I "${REPO_ROOT}/tests/actions/check-catalogue.py"

# Built in the development image, run in the system image: same Debian
# release, same libraries.
build_dir=build
(( broken )) && build_dir=build-broken
# Always from scratch: an old build of another source would look up to date.
rm -rf "${WORK:?}/${build_dir}"
if (( broken )); then
    # A deliberately broken registry: Meta+A is not the menu's default.
    rm -rf "${WORK}/src"
    cp -r "${SRC}" "${WORK}/src"
    sed -i 's/Qt::META | Qt::Key_A/Qt::META | Qt::Key_B/' "${WORK}/src/src/actionregistry.cpp"
    # ... and the user's removals are not kept.
    sed -i 's/return !m_hidden.contains(definition.id);/return true;/' "${WORK}/src/src/actionregistry.cpp"
    build_src="${WORK}/src"
else
    build_src="${SRC}"
fi
podman run --rm --security-opt label=disable \
    --volume "${REPO_ROOT}/tests/actions:/tests:ro" \
    --volume "${build_src}:/shell:ro" \
    --volume "${WORK}:/work" \
    "${DEV_IMAGE}" sh -c "cmake -S /tests -B /work/${build_dir} -DSHELL_SRC=/shell -DDISTRO_ID=${DISTRO_ID} -DCMAKE_BUILD_TYPE=Release >/dev/null && cmake --build /work/${build_dir} -j4 >/dev/null"

menu_args=""
(( broken )) && menu_args="--broken"
podman run --rm --security-opt label=disable \
    --volume "${OUT_DIR}/packages:/packages:ro" \
    --volume "${WORK}/${build_dir}:/build:ro" \
    --volume "${SRC}/src/qml:/shellqml:ro" \
    --volume "${REPO_ROOT}/tests/actions:/tests:ro" \
    --env "DISTRO_ID=${DISTRO_ID}" --env "MENU_ARGS=${menu_args}" \
    --rootfs "${ROOTFS}:O" bash /tests/inner-run.sh
