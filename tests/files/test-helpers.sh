#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Runs tests/files/test-helpers.cpp against the headers that patches
# distro-0009 and distro-0013 add to Files, and against the old behaviour.
#
# Usage: test-helpers.sh [new|old]    (default: both; old must fail)
#
# Needs a build container with the KDE Frameworks headers (BUILD_IMAGE,
# default localhost/polish-dev:trixie); nothing runs on the host.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

image="${BUILD_IMAGE:-localhost/polish-dev:trixie}"
patches="${REPO_ROOT}/forks/dolphin/debian/patches"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
install -d "${work}/src"

# The header of a patch's new file, with the branding tokens rendered.
extract() {
    local patch="$1" header="$2"
    awk -v want="+++ b/src/${header}" '
        $0 == want { on = 1; next }
        on && /^@@/ { next }
        on && /^\+/ { print substr($0, 2); next }
        on { exit }
    ' "${patches}/${patch}" | sed "s/@DISTRO_ID@/${DISTRO_ID}/g" > "${work}/src/${header}"
    [[ -s "${work}/src/${header}" ]] || die "no ${header} in ${patch}"
}
extract distro-0009-file-name-wrap.patch filenamewrap.h
extract distro-0013-size-words.patch sizeformat.h

run() {
    local mode="$1" define=()
    [[ "${mode}" == old ]] && define=(-DOLD)
    podman run --rm --security-opt label=disable -v "${work}:/w" -v "${REPO_ROOT}/tests/files:/t:ro" "${image}" bash -c '
        set -e
        inc=$(for d in /usr/include/KF6/KCoreAddons /usr/include/KF6/KI18n /usr/include/KF6; do printf -- "-I%s " "$d"; done)
        g++ -std=c++20 -fPIC "$@" -I/w/src ${inc} $(pkg-config --cflags Qt6Widgets) -o /w/test /t/test-helpers.cpp \
            -lKF6CoreAddons -lKF6I18n $(pkg-config --libs Qt6Widgets)
        /w/test' _ "${define[@]}"
}

case "${1:-both}" in
    new) run new ;;
    old) ! run old ;;
    both) run old || true; run new ;;
    *) die "usage: test-helpers.sh [new|old]" ;;
esac
