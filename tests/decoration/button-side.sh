#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The side of the window buttons reaches KWin, GTK and the decoration
# (docs/features/window-controls.md): sets it to the right and back to the
# left the way the Welcome and Settings do (Appearance.buttonsOnLeft) and
# checks for each side
#   - kwinrc: ButtonsOnLeft and ButtonsOnRight (XIA and nothing, or
#     nothing and IAX);
#   - GTK: gtk-decoration-layout in settings.ini of GTK 3 and 4 and the
#     GSettings key org.gnome.desktop.wm.preferences button-layout;
#   - the decoration, drawn from that kwinrc: close, minimise, maximise at
#     the left edge, or minimise, maximise, close at the right edge.
# With no screen and no virtual machine: the decoration and its offscreen
# drawing tool are built in the build container (out/test/decoration/
# build), and distro-design from out/packages is installed in a throw-away
# overlay of an installed system image, GPU_ROOTFS (default
# out/gpu-session/rootfs). OLD=1 keeps the image's own distro-design, to see
# the test fail on the behaviour before this change.
#
# Usage: button-side.sh            results in out/test/decoration/side/
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
BUILD="${OUT_DIR}/test/decoration/build"
RESULTS="${OUT_DIR}/test/decoration/side"
SOURCE="${OUT_DIR}/build/src/distro-decoration"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
[[ -f "${SOURCE}/CMakeLists.txt" ]] || die "distro-decoration is not rendered: build it first (build-packages.sh build distro-decoration)"
if [[ -z "${OLD:-}" ]]; then
    compgen -G "${OUT_DIR}/packages/distro-design/*.deb" > /dev/null \
        || die "distro-design is not built: build-packages.sh build distro-design"
fi

# The plugin and render-decoration, built once against the KWin of the
# build container (the same Debian KWin as the image).
if [[ ! -x "${BUILD}/bin/render-decoration" ]]; then
    install -d "${BUILD}"
    "${REPO_ROOT}/build/scripts/container.sh" run bash -c "
        set -euo pipefail
        apt-get update -q > /dev/null
        apt-get build-dep -y -q --no-install-recommends /src/out/build/src/distro-decoration > /dev/null
        cmake -S /src/out/build/src/distro-decoration -B /src/out/test/decoration/build \
            -DBUILD_TESTING=ON -DCMAKE_BUILD_TYPE=Release > /dev/null
        cmake --build /src/out/test/decoration/build -j 3 > /dev/null"
fi

rm -rf "${RESULTS}"
install -d "${RESULTS}"
podman run --rm --security-opt label=disable --network none \
    --volume "${OUT_DIR}/packages/distro-design:/packages:ro" \
    --volume "${BUILD}:/decoration:ro" \
    --volume "${RESULTS}:/results" \
    --volume "${REPO_ROOT}/tests/decoration:/tests:ro" \
    --env "DISTRO_ID=${DISTRO_ID}" --env "OLD=${OLD:-}" \
    --rootfs "${ROOTFS}:O" bash /tests/button-side-inner.sh

python3 -I - "${RESULTS}" <<'PY'
import sys
from pathlib import Path

results = Path(sys.argv[1])
failures = 0
expected = {
    "left": {"kwinrc": "ButtonsOnLeft=XIA\nButtonsOnRight=", "gtk": "close,minimize,maximize:",
             "order": ["close", "minimize", "maximize"]},
    "right": {"kwinrc": "ButtonsOnLeft=\nButtonsOnRight=IAX", "gtk": ":minimize,maximize,close",
              "order": ["minimize", "maximize", "close"]},
}


def check(label, wanted, actual):
    global failures
    if wanted == actual:
        print(f"ok   {label}: {actual!r}")
    else:
        failures += 1
        print(f"FAIL {label}: {actual!r}, wanted {wanted!r}")


for side, want in expected.items():
    folder = results / side
    check(f"{side}: kwinrc", want["kwinrc"], (folder / "kwinrc.txt").read_text().strip())
    for version in (3, 4):
        check(f"{side}: GTK {version} settings.ini", f"gtk-decoration-layout={want['gtk']}",
              (folder / f"gtk{version}.txt").read_text().strip())
    check(f"{side}: GSettings", f"set org.gnome.desktop.wm.preferences button-layout {want['gtk']}",
          (folder / "gsettings.txt").read_text().strip())
    cells = []
    cells_file = folder / "cells.txt"
    if cells_file.exists():
        for line in cells_file.read_text().splitlines():
            _name, symbol, x, _y, w, _h = line.split()
            cells.append((float(x), symbol))
    cells.sort()
    check(f"{side}: decoration buttons from left to right", want["order"], [symbol for _x, symbol in cells])
    if cells:
        # Title bar width: the stand-in window is 420 px wide plus 1 px
        # borders; the buttons sit in the half of their side.
        on_left = cells[0][0] < 211
        check(f"{side}: decoration buttons at the left edge", side == "left", on_left)
print(f"{failures} failures")
sys.exit(1 if failures else 0)
PY
