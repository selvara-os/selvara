#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Every app follows the light and dark appearance (beta1-spec 6, ADR-0443):
# switches from dark to light the way Settings and the Control Center do,
# with Selvara Files and the Text Editor already open, and checks
#   - the window decoration, the icon theme, the Qt widget style (Kvantum)
#     and the terminal's colours are set to their light variants;
#   - Files and the Text Editor, open during the switch, turn light;
#   - Files started after the switch is light.
# With no screen and no virtual machine: the packages of out/packages
# (distro-design, distro-base) are installed in a throw-away overlay of an
# installed system image, GPU_ROOTFS (default out/gpu-session/rootfs), and
# the apps draw offscreen with the KDE platform theme. OLD=1 skips the
# packages, to see the test fail on the image's own behaviour.
#
# Usage: theme-follow.sh            pictures in out/test/theme-follow/
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
RESULTS="${OUT_DIR}/test/theme-follow"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"
rm -rf "${RESULTS}"
install -d "${RESULTS}"

podman run --rm --security-opt label=disable --network none \
    --volume "${OUT_DIR}/packages:/packages:ro" \
    --volume "${RESULTS}:/results" \
    --volume "${REPO_ROOT}/tests/themes:/tests:ro" \
    --env "DISTRO_ID=${DISTRO_ID}" --env "DISTRO_NAME=${DISTRO_NAME}" --env "OLD=${OLD:-}" \
    --rootfs "${ROOTFS}:O" bash /tests/theme-follow-inner.sh

python3 - "${RESULTS}" <<'PY'
import sys
from pathlib import Path
from PIL import Image

results = Path(sys.argv[1])
failures = []

checks = (results / "config.txt").read_text().splitlines()
for line in checks:
    print(line)
    if line.startswith("FAIL"):
        failures.append(line)


def dark_share(path):
    """The share of dark pixels (luminance under 0.3) in a window picture:
    near 1 for a dark window, near 0 for a light one, in between for a
    window whose content follows the theme and whose chrome does not."""
    image = Image.open(path).convert("L")
    histogram = image.histogram()
    return sum(histogram[:77]) / sum(histogram)


def picture(prefix):
    found = sorted(results.glob(prefix + "*.png"))
    return found[0] if found else None


for name, prefix, want in (
    ("Files open, before the switch", "files-0-", "dark"),
    ("Files open, after the switch", "files-1-", "light"),
    ("Text Editor open, before the switch", "editor-0-", "dark"),
    ("Text Editor open, after the switch", "editor-1-", "light"),
    ("Files started after the switch", "files-new-", "light"),
):
    path = picture(prefix)
    if path is None:
        failures.append(f"FAIL {name}: no picture")
        print(failures[-1])
        continue
    value = dark_share(path)
    ok = value > 0.85 if want == "dark" else value < 0.10
    line = f"{'ok  ' if ok else 'FAIL'} {name}: {want} wanted, dark pixels {value:.0%} ({path.name})"
    print(line)
    if not ok:
        failures.append(line)

sys.exit(1 if failures else 0)
PY
