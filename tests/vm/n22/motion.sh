# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Area "motion" of tests/vm/test-n22.sh (sourced): items 3 to 6.
#   3 gtk-links      the GTK themes that came with the update keep link,
#                    accent, selection and secondary text at WCAG AA (4.5:1)
#                    on every ground (tests/lint/gtk-contrast.py on the
#                    installed themes), each is a Flatpak theme extension, and
#                    the user's gtk.css files are as the GTK settings service
#                    leaves them
#   4 minimize-*     a maximized window minimized with the title bar button,
#                    with Meta+M and with its Dock icon: the window is
#                    minimized and the screen shows a smooth burst of frames
#                    (recorded at 60 fps; tests/vm/n22/motion.py)
#   5 panorama-*     Meta+W opens and Meta+W closes Panorama: two bursts, each
#                    short and smooth
#   6 font-*         Geist is installed, and the dock label, the Settings
#                    sidebar and the Island title are in the grid as crops to
#                    look at (the family is a property of the QML, not shown
#                    by the accessibility tree)

MOTION_MIN_FRAMES="${N22_MIN_FRAMES:-6}"
MOTION_MAX_GAP="${N22_MAX_GAP_MS:-70}"

term_class='Alacritty'
term_focus() { kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${term_class}') { c.minimized = false; workspace.activeWindow = c; }" > /dev/null; sleep 1; }
term_state() { kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${term_class}') print(c.x + ' ' + c.y + ' ' + c.width + ' ' + c.height + ' min=' + c.minimized);" | tail -n1; }
term_maximize() { # a big window: the case the fix is about
    term_focus
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${term_class}') c.setMaximize(true, true);" > /dev/null
    sleep 2.5
}
# burst NAME BURSTS: analyse; save a strip of the frames
burst() {
    python3 -I "${N22}/motion.py" "${LOG}/rec-$1" "$2" "${MOTION_MIN_FRAMES}" 100 900 "${MOTION_MAX_GAP}"
}

gtk_links() {
    local tree="${DIR}/gtk-tree"
    rm -rf "${tree}"
    install -d "${tree}"
    vm "cd /usr/share/themes && tar -c ${DISTRO_NAME}*" | tar -x -C "${tree}" || return 1
    python3 -I "${REPO_ROOT}/tests/lint/gtk-contrast.py" --themes "${tree}" || return 1
    # every theme is also a Flatpak theme extension (a sandboxed Firefox)
    vm "for t in /usr/share/themes/${DISTRO_NAME}*; do test -f /var/lib/flatpak/extension/org.gtk.Gtk3theme.\${t##*/}/\$(uname -m)/3.22/gtk.css || exit 1; done" \
        || { echo "a GTK theme has no Flatpak theme extension"; return 1; }
    # the user's files, written by the GTK settings service at login: the
    # colours for GTK 4, and none for GTK 3, whose theme carries them
    vm "grep -q 'link_color' ~/.config/gtk-4.0/gtk.css && ! grep -qs 'link_color' ~/.config/gtk-3.0/gtk.css" \
        || { echo "wrong colours in the user's gtk.css files"; return 1; }
}

minimize_run() { # minimize_run NAME ACTION: ACTION is a function that minimizes
    local name="$1" action="$2"
    term_maximize
    record_start "${name}" 6
    "${action}"
    sleep 2.5
    record_stop
    local state
    state="$(term_state)"
    echo "window after the action: ${state}"
    [[ "${state}" == *"min=true"* ]] || { shot "minimize-${name}-failed"; term_focus; return 1; }
    burst "${name}" 1
    local rc=$?
    term_focus
    return "${rc}"
}
min_button() {
    # The title bar's buttons are on the left (kwinrc: X I A): the second is
    # minimize. The cell is 22 px wide after an 8 px margin; try the centre
    # and then a little to the right until the window is minimized.
    local gx gy off
    read -r gx gy _ < <(term_state)
    for off in 43 48 54; do
        "${DEVVM}" pointer $((gx + off)) $((gy + 14))
        sleep 0.4
        "${DEVVM}" click
        sleep 1.2
        [[ "$(term_state)" == *"min=true"* ]] && { echo "minimize button at +${off},+14"; return 0; }
        # a missed click may have toggled maximize: put the window back
        term_maximize
        read -r gx gy _ < <(term_state)
    done
    return 0
}
min_metam() { "${DEVVM}" key meta_l-m; }
min_dock() {
    session "python3 -I /tmp/ui-test/extents.py '*'" > "${LOG}/dock-extents.txt" 2>&1
    local line x y w h
    line="$(awk -F'\t' -v top=$((HEIGHT - 200)) 'tolower($2) ~ /terminal|alacritty/ && $4 > top {print $3, $4, $5, $6; exit}' "${LOG}/dock-extents.txt")"
    [[ -n "${line}" ]] || { echo "no Dock icon for the terminal in the accessibility tree"; return 0; }
    read -r x y w h <<< "${line}"
    echo "dock icon at ${x},${y} ${w}x${h}"
    "${DEVVM}" pointer $((x + w / 2)) $((y + h / 2))
    sleep 0.8
    "${DEVVM}" click
}

panorama() {
    term_focus
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${term_class}') c.setMaximize(false, false);" > /dev/null
    sleep 2
    record_start panorama 7
    "${DEVVM}" key meta_l-w
    sleep 2.5
    "${DEVVM}" key meta_l-w
    sleep 3
    record_stop
    # Meta+W again must not leave it open: a third press would reopen; look at the frames instead
    burst panorama 2
}

fonts() {
    vm "fc-list : family | grep -ix 'Geist'" || { echo "Geist is not installed"; return 1; }
    vm "fc-list : family | grep -ix 'Geist Mono'" || { echo "Geist Mono is not installed"; return 1; }
    echo "the dock label, the Settings sidebar and the Island title: crops in grid/*-motion-typo-*.png (Geist, not Geist Mono)"
}

island_set() { # island_set on|off: the Top Bar page's switch, pressed only if the state differs
    unit_start n22-topbar "${DISTRO_ID}-settings kcm_${DISTRO_ID}_taskbar"
    sleep 10
    session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' 'Always show the Activity Island' 30" || true
    sleep 1
    unit_stop n22-topbar
    sleep 3
}

motion_checks() {
    unit_start n22-term "alacritty -e sh -c 'clear; sleep 1800'"
    sleep 6
    term_focus
    check gtk-links gtk_links
    check minimize-button minimize_run button min_button
    check minimize-metam minimize_run metam min_metam
    check minimize-dock minimize_run dock min_dock
    check panorama panorama
    check font-installed fonts
    # leave the terminal for the others
    kwin "for (const c of workspace.stackingOrder) if (c.resourceClass === '${term_class}') c.closeWindow();" > /dev/null
    unit_stop n22-term
}

motion_grid() {
    local w=${WIDTH} h=${HEIGHT}
    # Settings: the sidebar names
    unit_start n22-typo-settings "${DISTRO_ID}-settings"
    sleep 9
    grid_shot motion typo-settings
    unit_stop n22-typo-settings
    sleep 1
    # the Dock: the pill label of the hovered icon
    "${DEVVM}" pointer $((w / 2)) $((h - 40))
    sleep 1.5
    "${DEVVM}" pointer $((w / 2 + 6)) $((h - 40))
    sleep 1.2
    grid_crop motion typo-dock $((w / 2 - 300)) $((h - 220)) 600 220
    "${DEVVM}" pointer $((w / 2)) $((h / 2))
    # the Island: its title, with the switch on, and the minimized window
    island_set on
    grid_crop motion typo-island $((w / 2 - 300)) 0 600 120
    island_set off
}
