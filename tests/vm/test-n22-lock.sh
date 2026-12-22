#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 2.2, area "lock": the clock of the login and lock screens and the
# music controls of the lock screen, on a copy of an installed system.
# Each clock choice is written the way Settings writes it (kscreenlockerrc for
# the lock screen, the greeter-background helper for the login screen), the
# session is locked and photographed; a stand-in music player
# (tests/vm/lock/fake-mpris.py) is driven from the lock screen with the keyboard.
#
# Usage: build/scripts/vm-slot.sh tests/vm/test-n22-lock.sh
#   LCK_DIR   scratch folder; its vm/ holds disk.qcow2 and efivars.fd (copies of
#             the installed system, never the golden ones)
#   LCK_BASE_DEBS  the packages of the night, installed first
#   LCK_DEBS  folder with the .deb files under test (default: out/packages)
# Logs and screens go to $LCK_DIR/log/.
# shellcheck disable=SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${LCK_DIR:?LCK_DIR: the scratch folder}"
LOG="${DIR}/log"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
MOCK="${REPO_ROOT}/tests/vm/lock/fake-mpris.py"
HELPER="/usr/libexec/${DISTRO_ID}/greeter-background"
[[ -r "${DIR}/vm/disk.qcow2" ]] || die "no disk in ${DIR}/vm"
install -d "${LOG}"
rm -f "${LOG:?}"/*

vm() { "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }

results=()
check() {
    local name="$1"
    shift
    if "$@" > "${LOG}/check-${name}.log" 2>&1; then
        results+=("PASS ${name}")
        printf 'PASS %s\n' "${name}"
    else
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 20
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
    fi
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    "${DEVVM}" stop >/dev/null 2>&1 || true
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
sid() {
    vm "for s in \$(loginctl list-sessions --no-legend | awk '\$3 == \"${ISOTEST_USER}\" { print \$1 }'); do
            [ \"\$(loginctl show-session \$s -p Remote --value)\" = no ] || continue
            case \"\$(loginctl show-session \$s -p Type --value)\" in wayland|x11) echo \$s ;; esac
        done" 2>/dev/null | tail -n1
}
STATE_DIR="${XDG_DATA_HOME:-${HOME}/.local/share}/${DISTRO_ID}-dev/iso-test"
type_password() {
    local password char i
    password="$(cat "${STATE_DIR}/user-password")"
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
    vm "sudo ${HELPER} clock ${k[0]}=${v[0]} ${k[1]}=${v[1]} ${k[2]}=${v[2]} ${k[3]}=${v[3]} ${k[4]}=${v[4]} ${k[5]}=${v[5]}"
}
# lock_shot NAME: lock, photograph, journal check.
lock_shot() {
    SID="$(sid)"
    vm "date '+%F %T' > /tmp/mark-lock; loginctl lock-session ${SID}"
    sleep 9
    shot "lock-$1"
    vm "sudo journalctl -b --since \"\$(cat /tmp/mark-lock)\" --no-pager" > "${LOG}/journal-$1.txt" 2>&1 || true
    check "lock-$1-no-qml-errors" bash -c "! grep -i 'kscreenlocker_greet' '${LOG}/journal-$1.txt' | grep -i -E 'qml|Clock|MediaControls|LockScreen|is not a type|not installed|Cannot assign|ReferenceError|TypeError|Binding loop'"
}
unlock() {
    type_password
    sleep 6
    vm "loginctl show-session ${SID} -p LockedHint --value" > "${LOG}/hint-$1.txt" 2>&1 || true
    check "unlock-$1" grep -q no "${LOG}/hint-$1.txt"
}

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 20

BASE_DEBS="${LCK_BASE_DEBS:-${MAIN_ROOT}/out/packages}"
DEBS="${LCK_DEBS:-${REPO_ROOT}/out/packages}"
vm "rm -rf /tmp/debs; mkdir /tmp/debs"
for deb in "${BASE_DEBS}"/*/*.deb "${DEBS}"/*/*.deb; do
    [[ "${deb}" == *dbgsym* ]] && continue
    vm "cat > /tmp/debs/$(basename "${deb}" | sed 's/%3a/:/')" < "${deb}"
done
vm "sudo dpkg -i --force-confnew /tmp/debs/*.deb" > "${LOG}/dpkg.txt" 2>&1 || true
vm "sudo apt-get -y -f install" >> "${LOG}/dpkg.txt" 2>&1 || true
vm "sudo mkdir -p /opt/lck && sudo tee /opt/lck/fake-mpris.py >/dev/null" < "${MOCK}"
vm "rm -rf ~/.cache/*/qmlcache; sudo find /var/lib/sddm/.cache -maxdepth 2 -name qmlcache -exec rm -r {} +" || true
vm "dpkg-query -W -f='\${Package} \${Version}\n' '${DISTRO_ID}-*'" > "${LOG}/versions.txt"
session "kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false" || true
session "systemctl --user restart ${DISTRO_ID}-shell"
sleep 20

# The helper keeps the picture and the clock together, refuses anything else.
THEME_USER="/usr/share/sddm/themes/${DISTRO_ID}/theme.conf.user"
check helper-refuses vm "! sudo ${HELPER} clock ClockStyle=comic 2>/dev/null"
check helper-keeps-picture vm "sudo ${HELPER} shipped /usr/share/wallpapers/${DISTRO_ID}-rings/contents/greeter_dark/1920x1080.jpg && sudo ${HELPER} clock ClockStyle=thin && grep -q '^background=' ${THEME_USER} && grep -q '^ClockStyle=thin' ${THEME_USER} && sudo ${HELPER} reset && grep -q '^ClockStyle=thin' ${THEME_USER} && ! grep -q '^background=' ${THEME_USER}"

# Settings writes the same way: one choice through the page, by accessibility.
vm "mkdir -p /tmp/ui-test && cat > /tmp/ui-test/press.py" < "${REPO_ROOT}/tests/vm/update/press.py"
vm "cat > /tmp/ui-test/names.py" < "${REPO_ROOT}/tests/vm/update/names.py"
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" || true
session "kwriteconfig6 --file ${DISTRO_ID}rc --group LockClock --key Style --delete; systemd-run --user --quiet --collect --unit=lck-page ${DISTRO_ID}-settings kcm_${DISTRO_ID}_wallpaper" >/dev/null 2>&1
sleep 12
session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/settings-names.txt" 2>&1 || true
check settings-group grep -qF "Clock on the login and lock screens" "${LOG}/settings-names.txt"
session "PRESS_RADIO=1 python3 -I /tmp/ui-test/press.py '*' 'Outline' 20" > "${LOG}/press.txt" 2>&1 || true
sleep 6
shot settings-clock
session "kreadconfig6 --file ${DISTRO_ID}rc --group LockClock --key Style" > "${LOG}/rc-style.txt" 2>&1
check settings-writes-rc grep -qx outline "${LOG}/rc-style.txt"
session "kreadconfig6 --file kscreenlockerrc --group Greeter --group LnF --group General --key ClockStyle" > "${LOG}/locker-style.txt" 2>&1
check settings-writes-lock grep -qx outline "${LOG}/locker-style.txt"
vm "grep '^ClockStyle=' ${THEME_USER}" > "${LOG}/login-style.txt" 2>&1
check settings-writes-login grep -qx 'ClockStyle=outline' "${LOG}/login-style.txt"
session "systemctl --user stop lck-page.service" >/dev/null 2>&1 || true

# Locked with nothing playing: no controls.
set_clock mono white centre auto false false
lock_shot nomusic-default
unlock nomusic-default

session "rm -f /tmp/mpris-calls; systemd-run --user --quiet --collect --unit=fake-mpris python3 /opt/lck/fake-mpris.py /tmp/mpris-calls /usr/share/${DISTRO_ID}/avatars/face.png" >/dev/null 2>&1
sleep 3

# Light desktop, then dark; clock variants, with the music playing.
session "plasma-apply-colorscheme BreezeLight >/dev/null 2>&1 || true"
set_clock thin white centre auto false false
lock_shot thin-light
unlock thin-light
set_clock bold accent left 12 true true
lock_shot bold-light
for _ in 1 2 3 4 5 6 7 8 9 10 11 12; do
    "${DEVVM}" key tab
    sleep 0.4
    "${DEVVM}" key spc
    sleep 0.8
done
shot lock-bold-light-after-keys
vm "cat /tmp/mpris-calls" > "${LOG}/calls.txt" 2>&1 || true
check music-previous grep -q Previous "${LOG}/calls.txt"
check music-playpause grep -q PlayPause "${LOG}/calls.txt"
check music-next grep -q Next "${LOG}/calls.txt"
unlock bold-light

session "plasma-apply-colorscheme BreezeDark >/dev/null 2>&1 || true"
set_clock mono wallpaper centre 24 false false
lock_shot mono-dark
unlock mono-dark
set_clock outline white left auto true false
lock_shot outline-dark
unlock outline-dark
set_clock bold wallpaper centre auto false true
lock_shot bold-dark
unlock bold-dark

# Login screen with the last choice (theme.conf.user), then back in.
SID="$(sid)"
set_clock outline accent left 12 true true
vm "date '+%F %T' > /tmp/mark-login; loginctl terminate-session ${SID}"
sleep 35
shot login-outline-accent
vm "sudo journalctl -b -u sddm --no-pager" > "${LOG}/journal-sddm.txt" 2>&1 || true
check login-no-qml-errors bash -c "! grep -i -E 'sddm-greeter|Main.qml|Clock' '${LOG}/journal-sddm.txt' | grep -i -E 'qml.*(error|not a type|not installed|Cannot assign)|ReferenceError|TypeError|is not a type|Binding loop'"
type_password
sleep 40
check login-works wait_session
set_clock thin white centre auto false false
SID="$(sid)"
vm "loginctl terminate-session ${SID}"
sleep 35
shot login-thin-white
type_password
sleep 40
check login-works-2 wait_session
shot desktop-after
finish
