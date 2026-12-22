#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Pictures of the shutdown screen when the system is going back to a ring
# (ADR-0949), without a virtual machine: inside the build container,
# Plymouth draws the theme of this checkout in its shutdown mode with its X11
# renderer on a virtual X server, "rings announce" sends its line, and the
# screen is saved in English and Italian.
# Usage: tests/plymouth/restore-screen.sh   (after building distro-artwork);
#        pictures in out/test/plymouth/.
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

mkdir -p "${OUT_DIR}/test/plymouth"
"${REPO_ROOT}/build/scripts/container.sh" run bash /src/tests/plymouth/restore-screen-inner.sh "${DISTRO_ID}"
