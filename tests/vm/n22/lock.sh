# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Area "lock" of tests/vm/test-n22.sh (sourced): items 9 and 10, the clock of
# the login and lock screens and the music controls of the lock screen. The
# steps are those of tests/vm/test-n22-lock.sh (wip/n22-lock, which boots a
# VM of its own), run on this run's VM:
#   helper-*     the greeter-background helper refuses an unknown style and
#                keeps the login picture and the clock choice together
#   settings-*   Personalisation > "Clock on the login and lock screens"
#                exists, and one choice (Outline) reaches the lock screen
#                (kscreenlockerrc) and the login screen (theme.conf.user)
#   lock-*       the screen locked with a clock choice: no QML error from
#                kscreenlocker_greet, unlocks with the password
#   music-*      with a stand-in player (tests/vm/lock/fake-mpris.py) on the
#                bus the lock screen shows controls and Previous, Play/Pause
#                and Next reach the player through the keyboard
#   login-*      the login screen shows the choice with no QML error, and the
#                session starts after logging in (it ends the session, so it
#                runs after every grid)

LOCK_HELPER="/usr/libexec/${DISTRO_ID}/greeter-background"
LOCK_THEME_USER="/usr/share/sddm/themes/${DISTRO_ID}/theme.conf.user"
LOCK_STATE="${XDG_DATA_HOME:-${HOME}/.local/share}/${DISTRO_ID}-dev/iso-test"

lock_sid() {
    vm "for s in \$(loginctl list-sessions --no-legend | awk '\$3 == \"${ISOTEST_USER}\" { print \$1 }'); do
            [ \"\$(loginctl show-session \$s -p Remote --value)\" = no ] || continue
            case \"\$(loginctl show-session \$s -p Type --value)\" in wayland|x11) echo \$s ;; esac
        done" 2>/dev/null | tail -n1
}
type_password() {
    local password char i
    password="$(cat "${LOCK_STATE}/user-password")"
    for ((i = 0; i < ${#password}; i++)); do
        char="${password:i:1}"
        "${DEVVM}" key "${char}"
        sleep 0.15
    done
    sleep 0.3
    "${DEVVM}" key ret
}
# set_clock STYLE COLOR POSITION HOUR12 SECONDS DATEBELOW
set_clock() {
    local k=(ClockStyle ClockColor ClockPosition ClockHour12 ClockSeconds ClockDateBelow) i
    local v=("$@")
    for i in 0 1 2 3 4 5; do
        session "kwriteconfig6 --file kscreenlockerrc --group Greeter --group LnF --group General --key ${k[i]} '${v[i]}'"
    done
    vm "sudo ${LOCK_HELPER} clock ${k[0]}=${v[0]} ${k[1]}=${v[1]} ${k[2]}=${v[2]} ${k[3]}=${v[3]} ${k[4]}=${v[4]} ${k[5]}=${v[5]}"
}
# lock_shot NAME [GRID]: lock, photograph, journal check (a check unless GRID is set)
lock_shot() {
    LOCK_SID="$(lock_sid)"
    vm "date '+%F %T' > /tmp/mark-lock; loginctl lock-session ${LOCK_SID}"
    sleep 9
    if [[ -n "${2:-}" ]]; then grid_shot lock "$1"; else shot "lock-$1"; fi
    vm "sudo journalctl -b --since \"\$(cat /tmp/mark-lock)\" --no-pager" > "${LOG}/journal-lock-$1.txt" 2>&1 || true
    [[ -n "${2:-}" ]] || check "lock-$1-no-qml-errors" bash -c "! grep -i 'kscreenlocker_greet' '${LOG}/journal-lock-$1.txt' | grep -i -E 'qml|Clock|MediaControls|LockScreen|is not a type|not installed|Cannot assign|ReferenceError|TypeError|Binding loop'"
}
lock_unlock() { # lock_unlock NAME [GRID]
    type_password
    sleep 6
    vm "loginctl show-session ${LOCK_SID} -p LockedHint --value" > "${LOG}/hint-lock-$1.txt" 2>&1 || true
    if [[ -n "${2:-}" ]]; then return 0; fi
    check "unlock-$1" grep -q no "${LOG}/hint-lock-$1.txt"
}

lock_checks() {
    local mock="${REPO_ROOT}/tests/vm/lock/fake-mpris.py"
    if [[ ! -r "${mock}" ]]; then
        echo "no ${mock}" > "${LOG}/check-lock.log"
        results+=("FAIL lock/setup")
        echo "FAIL lock/setup"
        return 0
    fi
    vm "sudo mkdir -p /opt/lck && sudo tee /opt/lck/fake-mpris.py >/dev/null" < "${mock}"
    session "kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false" || true

    check helper-refuses vm "! sudo ${LOCK_HELPER} clock ClockStyle=comic 2>/dev/null"
    check helper-keeps-picture vm "sudo ${LOCK_HELPER} shipped /usr/share/wallpapers/${DISTRO_ID}-rings/contents/greeter_dark/1920x1080.jpg && sudo ${LOCK_HELPER} clock ClockStyle=thin && grep -q '^background=' ${LOCK_THEME_USER} && grep -q '^ClockStyle=thin' ${LOCK_THEME_USER} && sudo ${LOCK_HELPER} reset && grep -q '^ClockStyle=thin' ${LOCK_THEME_USER} && ! grep -q '^background=' ${LOCK_THEME_USER}"

    # Settings writes the same way: one choice through the page.
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group LockClock --key Style --delete; systemd-run --user --quiet --collect --unit=n22-lockpage ${DISTRO_ID}-settings kcm_${DISTRO_ID}_wallpaper" >/dev/null 2>&1
    sleep 12
    session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/lock-settings-names.txt" 2>&1 || true
    check settings-group grep -qF "Clock on the login and lock screens" "${LOG}/lock-settings-names.txt"
    session "PRESS_RADIO=1 python3 -I /tmp/ui-test/press.py '*' 'Outline' 20" > "${LOG}/lock-press.txt" 2>&1 || true
    sleep 6
    shot lock-settings-clock
    session "kreadconfig6 --file ${DISTRO_ID}rc --group LockClock --key Style" > "${LOG}/lock-rc-style.txt" 2>&1
    check settings-writes-rc grep -qx outline "${LOG}/lock-rc-style.txt"
    session "kreadconfig6 --file kscreenlockerrc --group Greeter --group LnF --group General --key ClockStyle" > "${LOG}/lock-locker-style.txt" 2>&1
    check settings-writes-lock grep -qx outline "${LOG}/lock-locker-style.txt"
    vm "grep '^ClockStyle=' ${LOCK_THEME_USER}" > "${LOG}/lock-login-style.txt" 2>&1
    check settings-writes-login grep -qx 'ClockStyle=outline' "${LOG}/lock-login-style.txt"
    unit_stop n22-lockpage

    # Nothing playing: no controls. Then the stand-in player and the keyboard.
    set_clock mono white centre auto false false
    lock_shot nomusic
    lock_unlock nomusic
    session "rm -f /tmp/mpris-calls; systemd-run --user --quiet --collect --unit=n22-fake-mpris python3 /opt/lck/fake-mpris.py /tmp/mpris-calls /usr/share/${DISTRO_ID}/avatars/face.png" >/dev/null 2>&1
    sleep 3
    set_clock bold accent left 12 true true
    lock_shot music
    local _
    for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
        "${DEVVM}" key tab
        sleep 0.4
        "${DEVVM}" key spc
        sleep 0.8
    done
    shot lock-music-after-keys
    vm "cat /tmp/mpris-calls" > "${LOG}/lock-calls.txt" 2>&1 || true
    check music-previous grep -q Previous "${LOG}/lock-calls.txt"
    check music-playpause grep -q PlayPause "${LOG}/lock-calls.txt"
    check music-next grep -q Next "${LOG}/lock-calls.txt"
    lock_unlock music
    unit_stop n22-fake-mpris
    set_clock outline white left auto true false
    lock_shot outline-dark
    lock_unlock outline-dark
}

# The login screen ends the session: run after every grid (lock_final).
lock_final() {
    LOCK_SID="$(lock_sid)"
    set_clock outline accent left 12 true true
    vm "loginctl terminate-session ${LOCK_SID}"
    sleep 35
    shot login-outline-accent
    vm "sudo journalctl -b -u sddm --no-pager" > "${LOG}/lock-journal-sddm.txt" 2>&1 || true
    check login-no-qml-errors bash -c "! grep -i -E 'sddm-greeter|Main.qml|Clock' '${LOG}/lock-journal-sddm.txt' | grep -i -E 'qml.*(error|not a type|not installed|Cannot assign)|ReferenceError|TypeError|is not a type|Binding loop'"
    type_password
    sleep 40
    check login-works wait_session
    push_helpers
    vm "sudo ${LOCK_HELPER} reset" >/dev/null 2>&1 || true
}

lock_grid() {
    set_clock bold accent left 12 true true
    lock_shot clock grid
    lock_unlock clock grid
}
