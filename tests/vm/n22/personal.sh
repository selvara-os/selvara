# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Area "personal" of tests/vm/test-n22.sh (sourced): items 8, 11, 12, 13, 14, 15
# (Personalisation page, top bar toggles, Control Center tiles, scheduled Do
# Not Disturb, per-app notifications, rotating wallpaper) and the lock clock
# group of the Personalisation page. Runs the agent's own script,
# tests/vm/test-n22-personal.sh, against this run's VM; see combined-checks.md
# of wip/n22-personal for what each check does.

personal_checks() {
    suite personal "${REPO_ROOT}/tests/vm/test-n22-personal.sh"
}

personal_grid() {
    unit_start n22-pers "${DISTRO_ID}-settings kcm_${DISTRO_ID}_personalisation"
    sleep 10
    grid_shot personal page
    unit_stop n22-pers
    "${DEVVM}" pointer $((WIDTH - 70)) 14
    "${DEVVM}" click
    sleep 2
    grid_shot personal control-center
    "${DEVVM}" key esc
    sleep 1
}
