# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Area "widgets" of tests/vm/test-n22.sh (sourced): item 17, desktop widgets
# (steps of combined-checks.md of wip/n22-widgets).
#   widgets-menu       right-click on the empty desktop: the menu has "Add
#                      Widget" and Calendar, Music, Notes and Weather in it
#   widgets-add        Calendar, Music and Notes added: three entries in the
#                      [Widgets] group of the shell's config
#   widgets-restart    after the shell restarts the same three are back
#   widgets-notes      typed text in Notes reaches notes.txt within 2 s
#   widgets-weather-*  nothing contacts Open-Meteo or is enabled before the
#                      user agrees; adding Weather asks first (the dialog
#                      names Open-Meteo); Cancel adds nothing and contacts
#                      nothing
#   widgets-privacy    Settings > Privacy has the "Weather on the desktop"
#                      line
# The pictures (the widgets over the wallpaper, dark and light) are in the
# grid. Keyboard moves, snapping and the Minimal level are on the grid for a
# look, not scripted.

WIDGETS_RC="\$HOME/.config/${DISTRO_ID}-shellrc"
widget_count() { vm "sed -n '/^\[Widgets\]/,/^\[/p' ${WIDGETS_RC} 2>/dev/null | grep -c '^Layout_'" | tr -d '\r\n'; }
desktop_menu() {
    "${DEVVM}" pointer 900 700
    sleep 0.5
    "${DEVVM}" click right
    sleep 1.5
}
add_widget() { # add_widget NAME
    desktop_menu
    session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' 'Add Widget' 10" || { echo "no Add Widget row"; return 1; }
    sleep 1
    session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' '$1' 10" || { echo "no $1 row"; return 1; }
    sleep 2
}

widgets_menu() {
    desktop_menu
    shot widgets-menu
    names > "${LOG}/widgets-menu-names.txt"
    local want
    for want in "Add Widget"; do
        grep -qF "${want}" "${LOG}/widgets-menu-names.txt" || { echo "the menu lacks: ${want}"; return 1; }
    done
    session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' 'Add Widget' 10" >/dev/null 2>&1
    sleep 1
    names > "${LOG}/widgets-menu-names2.txt"
    for want in Calendar Music Notes Weather; do
        grep -qF "${want}" "${LOG}/widgets-menu-names2.txt" || { echo "the Add Widget list lacks: ${want}"; return 1; }
    done
    "${DEVVM}" key esc
    sleep 1
}
widgets_add() {
    local w
    for w in Calendar Music Notes; do add_widget "${w}" || return 1; done
    shot widgets-added
    local n
    n="$(widget_count)"
    echo "widgets in the config: ${n}"
    vm "sed -n '/^\[Widgets\]/,/^\[/p' ${WIDGETS_RC}"
    [[ "${n}" -ge 3 ]]
}
widgets_restart() {
    local before after
    before="$(vm "sed -n '/^\[Widgets\]/,/^\[/p' ${WIDGETS_RC} | grep '^Layout_' | sort")"
    session "systemctl --user restart ${DISTRO_ID}-shell.service"
    wait_session
    sleep 20
    after="$(vm "sed -n '/^\[Widgets\]/,/^\[/p' ${WIDGETS_RC} | grep '^Layout_' | sort")"
    shot widgets-restarted
    [[ -n "${before}" && "${before}" == "${after}" ]] || { echo "before: ${before}"; echo "after: ${after}"; return 1; }
    session "python3 -I /tmp/ui-test/names.py '*'" | grep -qiF "calendar" || { echo "no calendar widget after the restart"; return 1; }
}
widgets_notes() {
    session "python3 -I /tmp/ui-test/extents.py '*'" > "${LOG}/widgets-extents.txt" 2>&1
    local line x y w h
    line="$(awk -F'\t' 'tolower($2) ~ /notes/ && $5 > 40 {print $3, $4, $5, $6; exit}' "${LOG}/widgets-extents.txt")"
    [[ -n "${line}" ]] || { echo "no Notes widget in the accessibility tree"; return 1; }
    read -r x y w h <<< "${line}"
    "${DEVVM}" pointer $((x + w / 2)) $((y + h / 2))
    sleep 0.5
    "${DEVVM}" click
    sleep 1
    local k
    for k in h e l l o; do "${DEVVM}" key "${k}"; sleep 0.2; done
    sleep 3
    shot widgets-notes
    vm "cat ~/.local/share/${DISTRO_ID}/widgets/notes.txt" | tee "${LOG}/widgets-notes.txt"
    grep -q hello "${LOG}/widgets-notes.txt"
}
widgets_weather_before() {
    local c
    c="$(vm "ss -tnp 2>/dev/null | grep -c open-meteo || true" | tr -d '\r\n')"
    [[ "${c:-0}" == 0 ]] || { echo "open connections to open-meteo: ${c}"; return 1; }
    ! vm "grep -q WeatherEnabled ${WIDGETS_RC}"
}
widgets_weather_cancel() {
    add_widget Weather || return 1
    sleep 1
    shot widgets-weather-dialog
    names > "${LOG}/widgets-weather-names.txt"
    grep -qF "Open-Meteo" "${LOG}/widgets-weather-names.txt" || { echo "the dialog does not name Open-Meteo"; return 1; }
    press "Cancel" 10 || { echo "no Cancel button"; return 1; }
    sleep 2
    local c
    c="$(vm "ss -tnp 2>/dev/null | grep -c open-meteo || true" | tr -d '\r\n')"
    [[ "${c:-0}" == 0 ]] || { echo "connections after Cancel: ${c}"; return 1; }
    ! vm "grep -q 'WeatherEnabled=true' ${WIDGETS_RC}" || { echo "weather enabled after Cancel"; return 1; }
    [[ "$(widget_count)" -le 3 ]] || { echo "a fourth widget was added after Cancel"; return 1; }
}
widgets_privacy() {
    unit_start n22-privacy "${DISTRO_ID}-settings kcm_${DISTRO_ID}_privacy"
    sleep 10
    names > "${LOG}/widgets-privacy-names.txt"
    shot widgets-privacy
    unit_stop n22-privacy
    grep -qF "Weather on the desktop" "${LOG}/widgets-privacy-names.txt"
}

widgets_checks() {
    check widgets-before widgets_weather_before
    check widgets-menu widgets_menu
    check widgets-add widgets_add
    check widgets-restart widgets_restart
    check widgets-notes widgets_notes
    check widgets-weather-cancel widgets_weather_cancel
    check widgets-privacy widgets_privacy
}

widgets_grid() {
    grid_shot widgets desktop
    # Reduce transparency: the cards become opaque.
    vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key ReduceTransparency true"
    sleep 3
    grid_shot widgets reduced
    vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Appearance --key ReduceTransparency false"
    sleep 2
}
