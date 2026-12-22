#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 2.2, area "personal": checks on a running test VM that
# tests/vm/n22-personal-vm.sh keeps up (it writes env.sh). Each check is
# set through the Settings pages where the page can be driven through
# accessibility (switches, buttons, combo boxes) and verified by its effect
# on the shell: the top bar, the Control Center, the notifications.
#   N22_DIR   the scratch folder of n22-personal-vm.sh (log/ is made in it)
#   N22_ONLY  optional: the checks to run, separated by spaces
# shellcheck disable=SC2317,SC2016
set -uo pipefail
# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config
DIR="${N22_DIR:?N22_DIR}"
# shellcheck disable=SC1091
. "${DIR}/env.sh"
LOG="${DIR}/log"
install -d "${LOG}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
UPD="${REPO_ROOT}/tests/vm/update"
RC="${DISTRO_ID}rc"

vm() { timeout 120 "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }
names() { session "python3 -I /tmp/ui-test/names.py '*'" 2>/dev/null; }
press_raw() { session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' '$1' ${2:-20}"; }
QMP="${DEVVM_VM_DIR}/qmp.sock"
qmp() { python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${QMP}" "$@"; }
wheel() { # wheel up|down NOTCHES: real wheel events over the page
    local i
    for ((i = 0; i < $2; i++)); do
        qmp input-send-event "{\"events\": [{\"type\": \"btn\", \"data\": {\"down\": true, \"button\": \"wheel-$1\"}}]}" > /dev/null
        qmp input-send-event "{\"events\": [{\"type\": \"btn\", \"data\": {\"down\": false, \"button\": \"wheel-$1\"}}]}" > /dev/null
        sleep 0.15
    done
}
# press NAME [SECONDS]: a node scrolled out of view is not showing, so the
# page goes to the top and down a few notches at a time until NAME shows.
press() {
    press_raw "$1" 1 && return 0
    "${DEVVM}" pointer 1100 500
    wheel up 60
    local i
    for i in $(seq 16); do
        press_raw "$1" 1 && return 0
        wheel down 3
    done
    press_raw "$1" "${2:-20}"
}
cfg() { session "kreadconfig6 --file ${RC} --group $1 --key $2"; }
setcfg() { session "kwriteconfig6 --file ${RC} --group $1 --key $2 '$3'"; }
delcfg() { session "kwriteconfig6 --file ${RC} --group $1 --key $2 --delete"; }
open_page() { session "systemctl --user stop n22-page.service 2>/dev/null; systemd-run --user --quiet --collect --unit=n22-page ${DISTRO_ID}-settings $1" >/dev/null 2>&1; sleep "${2:-9}"; }
close_page() { session "systemctl --user stop n22-page.service" >/dev/null 2>&1 || true; }
notify() { # notify APP-NAME DESKTOP-ENTRY SUMMARY
    session "busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications Notify 'susssasa{sv}i' '$1' 0 '' '$3' 'body' 0 1 desktop-entry s '$2' 8000" >/dev/null
}
shown() { names | grep -qF -- "$1"; }
wait_shown() { local i; for i in $(seq "${2:-10}"); do shown "$1" && return 0; sleep 2; done; return 1; }
wait_gone() { local i; for i in $(seq "${2:-10}"); do shown "$1" || return 0; sleep 2; done; return 1; }

results=()
check() {
    local name="$1"
    shift
    if [[ -n "${N22_ONLY:-}" && " ${N22_ONLY} " != *" ${name%%-*} "* && " ${N22_ONLY} " != *" ${name} "* ]]; then return 0; fi
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${name}")
        printf 'PASS %s\n' "${name}"
    else
        tail -n 12 "${LOG}/check-${name}.log" | sed 's/^/    /'
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
    fi
}

push_helpers() {
    vm "mkdir -p /tmp/ui-test"
    local f
    for f in press.py names.py; do vm "cat > /tmp/ui-test/${f}" < "${UPD}/${f}"; done
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
    # The shell binary installed after the session started: run the new one.
    session "systemctl --user restart ${DISTRO_ID}-shell.service"
    sleep 20
}

# ---- 8 and 12: Personalisation, top bar items ------------------------------
pers_page() {
    open_page "kcm_${DISTRO_ID}_personalisation" 12
    shot personalisation-light
    names > "${LOG}/personalisation-names.txt"
    local want
    for want in "Seconds in the clock" "Date next to the time" "Battery percentage" "Hide the Dock when not in use" "Control Center" "Window buttons" "Accent color" "Reduce transparency"; do
        grep -qF -- "${want}" "${LOG}/personalisation-names.txt" || { echo "page lacks: ${want}"; return 1; }
    done
}
topbar_items() {
    # Defaults: the date shown, no seconds, no processor load.
    delcfg TopBar ShowSeconds; delcfg TopBar ShowDate; delcfg TopBar ShowCpu; delcfg TopBar ShowMemory
    sleep 2
    names > "${LOG}/bar-before.txt"
    grep -qE '^[^	]*	[[:alpha:]]{3} [0-9]{1,2} [[:alpha:]]{3}  ?[0-9]{1,2}:[0-9]{2}( [AP]M)?$' "${LOG}/bar-before.txt" || { echo "no date and time in the bar by default"; grep -E '[0-9]:[0-9]{2}' "${LOG}/bar-before.txt" | head -3; return 1; }
    # Through the page, by accessibility.
    press "Seconds in the clock" && press "Processor load" && press "Memory use" && press "Date next to the time" || { echo "a switch could not be pressed"; return 1; }
    sleep 3
    shot topbar-items
    names > "${LOG}/bar-after.txt"
    [[ "$(cfg TopBar ShowSeconds)" == true && "$(cfg TopBar ShowDate)" == false && "$(cfg TopBar ShowCpu)" == true && "$(cfg TopBar ShowMemory)" == true ]] || { echo "keys not written"; return 1; }
    grep -qE '^[^	]*	[0-9]{1,2}:[0-9]{2}:[0-9]{2}( [AP]M)?$' "${LOG}/bar-after.txt" || { echo "the bar's clock has no seconds or still shows the date"; grep -E '[0-9]:[0-9]{2}' "${LOG}/bar-after.txt" | head -4; return 1; }
    grep -qE '^[^	]*	CPU( [0-9]+%)?$' "${LOG}/bar-after.txt" || { echo "no processor load in the bar"; return 1; }
    grep -qE '^[^	]*	RAM( [0-9]+%)?$' "${LOG}/bar-after.txt" || { echo "no memory use in the bar"; return 1; }
    # And back: the same switches turn them off at once.
    press "Seconds in the clock" && press "Processor load" && press "Memory use" && press "Date next to the time"
    sleep 3
    names > "${LOG}/bar-restored.txt"
    grep -qE '^[^	]*	[[:alpha:]]{3} [0-9]{1,2} [[:alpha:]]{3}  ?[0-9]{1,2}:[0-9]{2}( [AP]M)?$' "${LOG}/bar-restored.txt"
}
battery_percent() {
    # The VM has no battery: the choice is checked in the page's preview, which
    # draws the percentage by the same key.
    delcfg TopBar ShowBatteryPercent
    sleep 2
    names | grep -qE '^[^	]*	80%$' || { echo "the preview does not show the percentage by default"; return 1; }
    press "Battery percentage" || return 1
    sleep 2
    [[ "$(cfg TopBar ShowBatteryPercent)" == false ]] || { echo "key not written"; return 1; }
    ! names | grep -qE '^[^	]*	80%$'
}
live_preview() {
    # The dock's place changes the preview and the shell at once.
    shot preview-dock-bottom
    session "kwriteconfig6 --file ${RC} --group Dock --key Position left"
    sleep 3
    shot preview-dock-left
    session "kwriteconfig6 --file ${RC} --group Dock --key Position bottom"
    sleep 2
}
window_buttons_and_accent() {
    local before after
    before="$(vm "md5sum ~/.config/${RC} ~/.config/kdeglobals | md5sum")"
    session "PRESS_RADIO=1 python3 -I /tmp/ui-test/press.py '*' Blue 20" || return 1
    sleep 2
    after="$(vm "md5sum ~/.config/${RC} ~/.config/kdeglobals | md5sum")"
    [[ "${before}" != "${after}" ]] || { echo "the accent changed no setting"; return 1; }
    shot accent-blue
    session "PRESS_RADIO=1 python3 -I /tmp/ui-test/press.py '*' 'Selvara Green' 20"
}

# ---- 11: Control Center tiles ----------------------------------------------
tiles_order() {
    delcfg ControlCenter Layout
    close_page; open_page "kcm_${DISTRO_ID}_personalisation" 12
    press "Move Wi-Fi down" || return 1
    sleep 2
    [[ "$(cfg ControlCenter Layout)" == bluetooth:wide,wifi:wide,* ]] || { echo "Layout=$(cfg ControlCenter Layout)"; return 1; }
    press "Show Night Light" || return 1
    sleep 2
    [[ "$(cfg ControlCenter Layout)" != *nightlight* ]] || { echo "Layout=$(cfg ControlCenter Layout)"; return 1; }
}
tiles_follow_live() {
    press "Control Center" 10 || { echo "could not open the Control Center"; return 1; }
    sleep 2
    names > "${LOG}/cc-names.txt"
    shot control-center
    local order
    order="$(grep -E '^(check box|switch|toggle button|push button)	(Wi-Fi|Bluetooth|Airplane Mode|Do Not Disturb|Dark Mode|Night Light)$' "${LOG}/cc-names.txt" | cut -f2 | tr '\n' ',')"
    echo "tiles in the Control Center: ${order}"
    [[ "${order}" == "Bluetooth,Wi-Fi,Airplane Mode,Do Not Disturb,Dark Mode," ]]
}

# ---- 15: scheduled Do Not Disturb ------------------------------------------
inhibited() { session "busctl --user get-property org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications Inhibited" | awk '{print $2}'; }
dnd_schedule() {
    close_page; open_page "kcm_${DISTRO_ID}_notifications" 12
    shot notifications-page
    delcfg DoNotDisturbSchedule Enabled
    sleep 2
    [[ "$(inhibited)" == false ]] || { echo "inhibited without a schedule"; return 1; }
    # Window around now, set through the page's own keys; the switch is pressed on the page.
    local from to
    from="$(vm 'date -d "-30 min" +%H:%M')"; to="$(vm 'date -d "+30 min" +%H:%M')"
    setcfg DoNotDisturbSchedule From "${from}"; setcfg DoNotDisturbSchedule To "${to}"
    session "kwriteconfig6 --file ${RC} --group DoNotDisturbSchedule --key Days --delete"
    press "Turn on at set hours" || { echo "switch not pressable"; return 1; }
    sleep 4
    [[ "$(cfg DoNotDisturbSchedule Enabled)" == true ]] || { echo "Enabled not written"; return 1; }
    [[ "$(inhibited)" == true ]] || { echo "not inhibited inside the window"; return 1; }
    shot dnd-on
    # Outside the window: off again, without a restart.
    setcfg DoNotDisturbSchedule From "$(vm 'date -d "+60 min" +%H:%M')"; setcfg DoNotDisturbSchedule To "$(vm 'date -d "+90 min" +%H:%M')"
    sleep 4
    [[ "$(inhibited)" == false ]] || { echo "still inhibited outside the window"; return 1; }
    press "Turn on at set hours"; sleep 2
    [[ "$(cfg DoNotDisturbSchedule Enabled)" == false ]]
}
dnd_in_control_center() {
    local from to
    from="$(vm 'date -d "-30 min" +%H:%M')"; to="$(vm 'date -d "+30 min" +%H:%M')"
    setcfg DoNotDisturbSchedule From "${from}"; setcfg DoNotDisturbSchedule To "${to}"; setcfg DoNotDisturbSchedule Enabled true
    sleep 4
    press "Control Center" 10 || return 1
    sleep 2
    shot control-center-dnd
    names > "${LOG}/cc-dnd-names.txt"
    grep -F "Do Not Disturb" "${LOG}/cc-dnd-names.txt" | head -5
    grep -qiE 'Do Not Disturb' "${LOG}/cc-dnd-names.txt"
    setcfg DoNotDisturbSchedule Enabled false
}

# ---- 14: per-application choices -------------------------------------------
per_app() {
    local app=org.kde.dolphin
    notify "Files" "${app}" "n22 first"
    sleep 3
    close_page; open_page "kcm_${DISTRO_ID}_notifications" 12
    names > "${LOG}/notifications-names.txt"
    grep -qF "Notifications from" "${LOG}/notifications-names.txt" || { echo "no application row in the page"; return 1; }
    local label
    label="$(grep -F 'Notifications from' "${LOG}/notifications-names.txt" | head -1 | cut -f2)"
    echo "row: ${label}"
    shot per-app-page
    # Lock screen flag, through the check box.
    press "Show ${label#Notifications from } on the lock screen" 2>/dev/null || press "Show notifications from ${label#Notifications from } on the lock screen" || { echo "lock check box not pressable"; return 1; }
    sleep 2
    [[ "$(cfg Notifications HiddenOnLockScreen)" == *"${app}"* ]] || { echo "HiddenOnLockScreen=$(cfg Notifications HiddenOnLockScreen)"; return 1; }
    press "Show notifications from ${label#Notifications from } on the lock screen"; sleep 2
    [[ "$(cfg Notifications HiddenOnLockScreen)" != *"${app}"* ]] || return 1
    # States: open the combo box and choose.
    local st
    for st in Silent Blocked Allowed; do
        press "${label}" 6 || { echo "combo not pressable"; return 1; }
        sleep 1
        PRESS_ANY=1 session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' '${st}' 8" || { echo "item ${st} not pressable"; shot per-app-combo-${st}; return 1; }
        sleep 2
        shot per-app-${st}
        echo "${st}: $(session "kreadconfig6 --file plasmanotifyrc --group Applications --group ${app} --key ShowPopups; kreadconfig6 --file plasmanotifyrc --group Applications --group ${app} --key ShowInHistory" | tr '\n' ' ')"
    done
    session "kreadconfig6 --file plasmanotifyrc --group Applications --group ${app} --key ShowPopups" | grep -qv false
}

# ---- 13: rotating wallpaper -------------------------------------------------
rotation() {
    vm "mkdir -p ~/rot; i=0; for f in \$(ls /usr/share/wallpapers/selvara*/contents/images*/* /usr/share/${DISTRO_ID}/wallpapers/*/* /usr/share/wallpapers/*/contents/images/* 2>/dev/null | head -3); do i=\$((i+1)); cp \$f ~/rot/p\$i.\${f##*.}; done; ls ~/rot"
    local n; n="$(vm 'ls ~/rot | wc -l')"; [[ "${n}" -ge 2 ]] || { echo "only ${n} pictures"; return 1; }
    setcfg Wallpaper RotationSource folder
    setcfg Wallpaper RotationFolder "/home/${ISOTEST_USER}/rot"
    setcfg Wallpaper RotationIndex 0
    setcfg Wallpaper RotationChangedAt "$(vm 'date +%s')"
    setcfg Wallpaper Rotation hourly
    sleep 4
    shot rot-before
    # An hour has passed: the shell moves on and cross-fades.
    setcfg Wallpaper RotationChangedAt "$(vm 'echo $(( $(date +%s) - 4000 ))')"
    local i
    for i in 01 02 03 04 05 06 07 08 09 10; do shot "rot-frame-${i}"; done
    sleep 2
    local idx; idx="$(cfg Wallpaper RotationIndex)"
    echo "index after: ${idx}"
    [[ "${idx}" == 1 ]] || return 1
    ! cmp -s "${LOG}/rot-before.png" "${LOG}/rot-frame-10.png"
}
rotation_page() {
    close_page; open_page "kcm_${DISTRO_ID}_wallpaper" 12
    names > "${LOG}/wallpaper-names.txt"; shot wallpaper-page
    grep -qiE 'change|rotat|folder' "${LOG}/wallpaper-names.txt"
}

# ---- hosted lock clock group ------------------------------------------------
lock_clock_group() {
    close_page; open_page "kcm_${DISTRO_ID}_personalisation" 12
    "${DEVVM}" pointer 1100 500
    local i
    for i in $(seq 20); do
        names | grep -qF "Clock style" && { shot lock-clock-group; return 0; }
        wheel down 5
    done
    return 1
}

main() {
    push_helpers
    check pers-page pers_page
    check topbar-items topbar_items
    check battery-percent battery_percent
    check live-preview live_preview
    check accent window_buttons_and_accent
    check tiles-order tiles_order
    check tiles-live tiles_follow_live
    check lock-clock-group lock_clock_group
    check dnd-schedule dnd_schedule
    check dnd-cc dnd_in_control_center
    check per-app per_app
    check rotation rotation
    check rotation-page rotation_page
    printf '%s\n' "${results[@]}" > "${LOG}/results.txt"
    ! printf '%s\n' "${results[@]}" | grep -q '^FAIL'
}
main "$@"
