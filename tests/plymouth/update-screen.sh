#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of the boot splash's update screen (ADR-0381) without a virtual
# machine: inside the build container, Plymouth draws the built theme with
# its X11 renderer on a virtual X server, the update helper's messages and
# progress are sent as during a real update, and the screen is saved at a
# few moments, in English and Italian, and once after a failed update.
# Usage: tests/plymouth/update-screen.sh   (after building distro-artwork,
#        distro-base); pictures in out/test/plymouth/.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

mkdir -p "${OUT_DIR}/test/plymouth"
"${REPO_ROOT}/build/scripts/container.sh" run bash /src/tests/plymouth/update-screen-inner.sh "${DISTRO_ID}"
