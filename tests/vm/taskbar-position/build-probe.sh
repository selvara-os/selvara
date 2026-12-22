#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Builds the frame probe plugin (frame-probe.cpp) in the build container:
# DIR/generic/libtaskbarframes.so, for position-cycle.py --probe DIR.
#
# Usage: build-probe.sh DIR
set -euo pipefail

DIR="${1:?usage: $0 DIR}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO="$(cd "${HERE}/../../.." && pwd)"
IMAGE="${IMAGE:-localhost/selvara-build:trixie}"
mkdir -p "${DIR}/generic"
DIR="$(cd "${DIR}" && pwd)"

# The container mounts the repository at /src: the library is built into a
# folder there and copied out.
work="${REPO}/out/frame-probe-build"
mkdir -p "${work}"
podman run --rm --security-opt label=disable -v "${REPO}:/src" -w /src/tests/vm/taskbar-position "${IMAGE}" bash -c '
    set -euo pipefail
    apt-get update -q > /dev/null
    apt-get install -y -q --no-install-recommends qt6-base-dev qt6-declarative-dev pkgconf g++ > /dev/null
    flags="$(pkg-config --cflags Qt6Quick Qt6Gui)"
    /usr/lib/qt6/libexec/moc ${flags} frame-probe.cpp -o /src/out/frame-probe-build/frame-probe.moc
    g++ -std=c++20 -fPIC -shared -O1 -I. -I/src/out/frame-probe-build ${flags} frame-probe.cpp \
        -o /src/out/frame-probe-build/libtaskbarframes.so $(pkg-config --libs Qt6Quick Qt6Gui)'
cp "${work}/libtaskbarframes.so" "${DIR}/generic/libtaskbarframes.so"
echo "${DIR}/generic/libtaskbarframes.so"
