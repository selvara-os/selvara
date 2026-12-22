#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The lock screen takes the password (ADR-0887): after the screen it was made
# for is gone and a new one was made (a monitor back from standby: the old
# screen failed here), after a normal lock, after suspend and resume, after
# the screens were switched off and on, and after a wrong password.
# Usage: T_BASE=DIR T_OUT=DIR tests/vm/test-lock-unlock.sh setup
#        T_OUT=DIR tests/vm/test-lock-unlock.sh deploy   (the tree's screen)
#        T_OUT=DIR tests/vm/test-lock-unlock.sh run views normal suspend dpms wrong
# T_BASE holds disk.qcow2 and efivars.fd of an installed system; it is
# copied, never written. The VM has two displays.
set -euo pipefail
W="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
OUT="${T_OUT:?T_OUT: where the VM and the evidence go}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="$OUT/vm" DEVVM_SLOT=2 DEVVM_GPU=software DEVVM_SECOND_DISPLAY=1
DEVVM="$W/build/devvm/devvm.sh"
PW_FILE="${XDG_DATA_HOME:-$HOME/.local/share}/selvara-dev/iso-test/user-password"
vm() { timeout 120 "$DEVVM" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
nap() { read -r -t "$1" <> <(:) || true; }
# The loops run in the VM.
# shellcheck disable=SC2016
sid() { vm 'for s in $(loginctl list-sessions --no-legend | awk "\$3 == \"tester\" {print \$1}"); do [ "$(loginctl show-session $s -p Type --value)" = wayland ] && echo $s; done' | tail -n1; }
locked() { vm "loginctl show-session $(sid) -p LockedHint --value"; }
type_pw() { # the VM's test password, never printed
    local pw i
    pw="$(cat "$PW_FILE")"
    for ((i = 0; i < ${#pw}; i++)); do "$DEVVM" key "${pw:i:1}" >/dev/null; nap 0.15; done
    nap 0.3
    "$DEVVM" key ret >/dev/null
}
lock() {
    vm "loginctl lock-session $(sid)"
    nap 8
    [[ "$(locked)" == yes ]] || { echo "could not lock"; exit 1; }
}
failed=0
result() { # result NAME: unlocked within 8 s
    local i
    for i in $(seq 16); do
        [[ "$(locked)" == no ]] && { echo "PASS $1: unlocked"; return 0; }
        nap 0.5
    done
    echo "FAIL $1: still locked"
    failed=1
    "$DEVVM" screenshot "$OUT/fail-$1.png" >/dev/null 2>&1 || true
    vm 'journalctl --user --since "-40s" -o cat | grep -iE "kscreenlocker|pam|qml" | tail -n 8' || true
    vm "loginctl unlock-session $(sid)"
    nap 3
    return 0
}

case "$1" in
setup)
    mkdir -p "$OUT/vm"
    chattr +C "$OUT/vm" 2>/dev/null || true
    cp --reflink=auto "${T_BASE:?T_BASE: an installed disk}/disk.qcow2" "$T_BASE/efivars.fd" "$OUT/vm/"
    chmod u+w "$OUT/vm/disk.qcow2" "$OUT/vm/efivars.fd"
    "$DEVVM" start >/dev/null
    for _ in $(seq 100); do vm true 2>/dev/null && break; nap 3; done
    for _ in $(seq 60); do vm 'pgrep -x selvara-shell >/dev/null' && break; nap 3; done
    nap 20
    session 'kscreen-doctor -o | grep -E "Output:"'
    ;;
deploy)
    T="$(mktemp -d)"
    for f in lockscreen/contents/lockscreen/LockScreen.qml greeter/translations.js; do
        sed -e 's/@DISTRO_ID@/selvara/g' -e 's/@DISTRO_NAME@/SelvaraOS/g' -e 's/@DISTRO_MAINTAINER@/SelvaraOS/g' "$W/packages/distro-artwork/$f" > "$T/$(basename "$f")"
    done
    "$DEVVM" ssh 'sudo tee /usr/share/plasma/shells/org.selvara.desktop/contents/lockscreen/LockScreen.qml >/dev/null' < "$T/LockScreen.qml"
    "$DEVVM" ssh 'sudo tee /usr/share/selvara/greeter/translations.js >/dev/null' < "$T/translations.js"
    session 'find ~/.cache -path "*qmlcache*" -name "*.qmlc" -delete 2>/dev/null; true'
    echo deployed
    ;;
run)
    shift
    for c in "$@"; do
        case "$c" in
        views)
            lock
            # Both screens go in turn: the only view left was made after
            # PAM asked for the password.
            session 'kscreen-doctor output.Virtual-1.disable >/dev/null'; nap 4
            session 'kscreen-doctor output.Virtual-1.enable >/dev/null'; nap 6
            session 'kscreen-doctor output.Virtual-2.disable >/dev/null'; nap 6
            "$DEVVM" pointer 900 500 >/dev/null; nap 1; "$DEVVM" click >/dev/null; nap 1
            type_pw
            result views
            session 'kscreen-doctor output.Virtual-2.enable >/dev/null'; nap 4
            ;;
        normal)
            lock
            type_pw
            result normal
            ;;
        suspend)
            lock
            vm 'sudo systemctl suspend' >/dev/null 2>&1 || true
            nap 10
            python3 -I "$W/build/devvm/qmp.py" "$OUT/vm/qmp.sock" system_wakeup >/dev/null
            for _ in $(seq 30); do vm true 2>/dev/null && break; nap 2; done
            nap 8
            "$DEVVM" key shift >/dev/null; nap 2
            type_pw
            result suspend
            ;;
        dpms)
            lock
            session 'kscreen-doctor --dpms off >/dev/null'; nap 8
            session 'kscreen-doctor --dpms on >/dev/null'; nap 5
            "$DEVVM" key shift >/dev/null; nap 2
            type_pw
            result dpms
            ;;
        wrong)
            lock
            for k in n o n q u e s t a; do "$DEVVM" key "$k" >/dev/null; nap 0.15; done
            "$DEVVM" key ret >/dev/null; nap 6
            if [[ "$(locked)" == yes ]]; then echo "PASS wrong: a wrong password keeps it locked"; else echo "FAIL wrong: unlocked"; failed=1; fi
            "$DEVVM" screenshot "$OUT/wrong.png" >/dev/null 2>&1 || true
            type_pw
            result wrong-then-right
            ;;
        esac
    done
    exit "$failed"
    ;;
esac
