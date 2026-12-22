# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=sh
# Sourced by the Plasma session start (startplasma) for every user, so it
# reaches KWin's environment (ADR-0190). Without GPU acceleration KWin turns
# its own animations off (window open and close, minimize, desktop switch);
# @DISTRO_NAME@ keeps every effect on and makes it fast instead
# (ADR-0172). With a GPU this changes nothing.
export KWIN_EFFECTS_FORCE_ANIMATIONS=1
