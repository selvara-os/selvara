#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Clicking a notification brings its application's window forward (Nightly 3,
# Block 1 item 12), on an installed system in the dev VM.
#
# Three applications, each covered by an Alacritty window:
#   selvara-settings   our own .deb application, which does not listen to
#                      notifications at all: only the shell can raise it
#   test.honour        tests/vm/notify-app.py as Thunderbird and GTK apps
#                      behave: it presents itself with the XDG activation
#                      token of the ActivationToken signal
#   test.late          notify-app.py as Discord behaves: it ignores the
#                      token and presents itself two seconds later
# Each gets a notification with a default action and its desktop-entry
# hint; the banner is clicked with the pointer, with the window in three
# states:
#   behind   another window covers it
#   minimized
#   other    on another virtual desktop
# After the click the window must be the active one, not minimized, and on
# the current desktop. For the two test applications the notification
# server must have handed them a token from KWin ("kwin-N") before the
# action, and test.honour must have been raised by its own token: KWin made it
# active before the shell's own raise (350 ms after the click) could. A
# notification of an application that has no window must not raise
# anything.
#
# Usage: NOTIFY_DIR=<scratch dir inside the worktree out/> \
#        NOTIFY_BASE=<folder with disk.qcow2 and efivars.fd> \
#        NOTIFY_DEBS="<selvara-shell deb ...>" tests/vm/test-notify-raise.sh
# Run through build/scripts/vm-slot.sh, with DEVVM_GPU=software. The guest
# needs gir1.2-gtk-4.0 (installed by the test when missing).
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${NOTIFY_DIR:?NOTIFY_DIR: the scratch folder}"
BASE_DIR="${NOTIFY_BASE:?NOTIFY_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${NOTIFY_DEBS:-}"
LOG="${DIR}/log"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
WIDTH="${DEVVM_RESOLUTION%x*}"
# Where the banner's body is, from the right edge and the top of the screen.
BANNER_X="${NOTIFY_BANNER_X:-$((WIDTH - 200))}"
BANNER_Y="${NOTIFY_BANNER_Y:-110}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*

vm() { timeout "${VM_TIMEOUT:-600}" "${DEVVM}" ssh "$@"; }
# Expanded in the guest.
# shellcheck disable=SC2016
SESSION='export XDG_RUNTIME_DIR=/run/user/$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus;'
session() { vm "${SESSION} $*"; }
shot() { "${DEVVM}" screenshot "${LOG}/$1.png" >/dev/null 2>&1 || true; }

results=()
failures=0
expect() {
    local what="$1" got="$2" want="$3"
    if [[ "${got}" == "${want}" ]]; then
        printf 'PASS %s: %s\n' "${what}" "${got}"
        results+=("PASS ${what}: ${got}")
    else
        printf 'FAIL %s: got "%s", expected "%s"\n' "${what}" "${got}" "${want}"
        results+=("FAIL ${what}: got \"${got}\", expected \"${want}\"")
        failures=$((failures + 1))
    fi
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1 || true
    echo "results in ${LOG}/result.txt; ${failures} failed"
    exit $((failures > 0))
}
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}

# kwin JS: runs a short KWin script and prints its print() lines.
kwin() {
    local tag="notifyraise$RANDOM"
    printf '%s\n' "$1" | "${DEVVM}" ssh "cat > /tmp/${tag}.js"
    "${DEVVM}" ssh "${SESSION}
        since=\$(date '+%Y-%m-%d %H:%M:%S')
        id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/${tag}.js ${tag} | awk '{print \$2}')
        busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run
        sleep 1
        busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s ${tag} >/dev/null
        rm -f /tmp/${tag}.js
        journalctl --user --since \"\${since}\" -o cat --no-pager | sed -n 's/^js: //p'"
}

# The state of a test window by its class: "active=<bool>
# minimized=<bool> here=<bool>", here being: on the current virtual desktop.
state() {
    kwin "
const t = workspace.windowList().find(w => w.resourceClass === '$1');
if (!t) print('none');
else print('active=' + (workspace.activeWindow === t) + ' minimized=' + t.minimized + ' here=' + (t.onAllDesktops || t.desktops.indexOf(workspace.currentDesktop) >= 0));
"
}

# prepare CLASS STATE: the test window in a state, the cover window active.
prepare() {
    local target="$1" how="$2"
    kwin "
const cover = workspace.windowList().find(w => w.resourceClass === 'cover');
const t = workspace.windowList().find(w => w.resourceClass === '${target}');
while (workspace.desktops.length < 2) workspace.createDesktop(workspace.desktops.length, 'Two');
const one = workspace.desktops[0], two = workspace.desktops[1];
workspace.currentDesktop = one;
for (const w of workspace.windowList()) if (w.normalWindow && w !== cover && w !== t) w.minimized = true;
t.minimized = false;
t.desktops = [one];
t.frameGeometry = {x: 200, y: 200, width: 800, height: 500};
cover.minimized = false;
cover.desktops = [one];
cover.frameGeometry = {x: 100, y: 150, width: 1100, height: 650};
workspace.activeWindow = cover;
if ('${how}' === 'minimized') t.minimized = true;
if ('${how}' === 'other') t.desktops = [two];
" > /dev/null
    sleep 1
}

# notify APP ACTIONS: a notification of an application, with the actions
# (a list as busctl takes it: COUNT key label ...). Never expires.
notify() {
    session "busctl --user call org.freedesktop.Notifications /org/freedesktop/Notifications org.freedesktop.Notifications Notify susssasa{sv}i '$1' 0 '' 'Message from $1' 'The body' $2 1 desktop-entry s '$1' 0"
}

"${DEVVM}" start
wait_ssh || { echo "no ssh"; exit 1; }
wait_session || { echo "no session"; exit 1; }
if [[ -n "${DEBS}" ]]; then
    # shellcheck disable=SC2086
    "${DEVVM}" install ${DEBS} > "${LOG}/install.txt" 2>&1
    vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    sleep 20
    wait_ssh && wait_session
fi
sleep 40
vm "dpkg-query -W ${OWN}-shell" | tee "${LOG}/shell-version.txt"
shot start

APP=/tmp/notify-app.py
"${DEVVM}" ssh "cat > ${APP}" < "${REPO_ROOT}/tests/vm/notify-app.py"
vm "python3 -c 'import gi; gi.require_version(\"Gtk\", \"4.0\")' 2>/dev/null || sudo apt-get install -y -q gir1.2-gtk-4.0" > "${LOG}/gtk.txt" 2>&1
for mode in honour late; do
    # An application id as GTK wants it, and a desktop file of that name,
    # so the dock and the shell know the application.
    vm "printf '%s\n' '[Desktop Entry]' 'Type=Application' 'Name=Test ${mode}' 'Exec=python3 ${APP} test.${mode} ${mode} /tmp/notify-test.${mode}.log' 'Icon=mail-message' | sudo tee /usr/share/applications/test.${mode}.desktop >/dev/null"
    session "rm -f /tmp/notify-test.${mode}.log; systemd-run --user --quiet --collect --unit=notify-${mode} python3 ${APP} test.${mode} ${mode} /tmp/notify-test.${mode}.log"
done
session "pgrep -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-settings( |\$)' >/dev/null || systemd-run --user --quiet --collect --unit=notify-target ${OWN}-settings"
session "systemd-run --user --quiet --collect --unit=notify-cover alacritty --class cover,cover --title cover"
sleep 8
shot windows

# KWin prints the time of every activation of a test window.
WATCH="workspace.windowActivated.connect(function (w) { if (w) print('raisewatch ' + w.resourceClass + ' ' + Date.now()); });"
printf '%s\n' "${WATCH}" | "${DEVVM}" ssh "cat > /tmp/raisewatch.js"
session "busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/raisewatch.js raisewatch >/dev/null; busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting start >/dev/null"

for target in ${OWN}-settings test.honour test.late; do
    for how in behind minimized other; do
        want="active=false minimized=$([[ ${how} == minimized ]] && echo true || echo false) here=$([[ ${how} == other ]] && echo false || echo true)"
        prepare "${target}" "${how}"
        # A slow session may still be finishing the last activation: once more.
        [[ "$(state "${target}")" == "${want}" ]] || prepare "${target}" "${how}"
        expect "${target} ${how}: before the click" "$(state "${target}")" "${want}"
        since=$(vm "date '+%Y-%m-%d %H:%M:%S'")
        if [[ "${target}" == "${OWN}-settings" ]]; then
            notify "${target}" "2 default Open"
        else
            session "systemctl --user kill -s USR1 notify-${target#test.}.service"
        fi
        sleep 5
        shot "${target}-${how}-banner"
        "${DEVVM}" pointer "${BANNER_X}" "${BANNER_Y}"
        sleep 1
        "${DEVVM}" click
        sleep 4
        shot "${target}-${how}-after"
        expect "${target} ${how}: after the click" "$(state "${target}")" "active=true minimized=false here=true"
        [[ "${target}" == "${OWN}-settings" ]] && continue
        vm "cat /tmp/notify-${target}.log" > "${LOG}/${target}.log" || true
        vm "journalctl --user --since '${since}' -o cat --no-pager | sed -n 's/^js: raisewatch ${target} //p' | head -1" > "${LOG}/${target}-${how}-raised.txt" || true
        token=$(awk '$2 == "token" {t = $4} END {print t}' "${LOG}/${target}.log")
        expect "${target} ${how}: the server handed a token from KWin" "$([[ ${token} == kwin-* ]] && echo yes || echo "no (${token:-none})")" "yes"
        if [[ "${target}" == test.honour ]]; then
            raised=$(cat "${LOG}/${target}-${how}-raised.txt")
            presented=$(awk '$2 == "present" {p = $3} END {print p}' "${LOG}/${target}.log")
            # The action reaches the application right after the click; the
            # shell raises the window 350 ms after it.
            acted=$(awk '$2 == "action" {a = $1} END {print a}' "${LOG}/${target}.log")
            expect "${target} ${how}: presented itself with the token" "${presented}" "${token}"
            expect "${target} ${how}: raised by its own token, before the shell's raise" "$([[ -n ${raised} ]] && (( raised - acted < 300 )) && echo yes || echo "no ($(( ${raised:-0} - ${acted:-0} )) ms)")" "yes"
        fi
    done
done

# An application without a window: nothing is raised, nothing breaks.
prepare "${OWN}-settings" behind
notify nowindow "2 default Open"
sleep 3
"${DEVVM}" pointer "${BANNER_X}" "${BANNER_Y}"
sleep 1
"${DEVVM}" click
sleep 4
expect "no window: the covered window stays where it was" "$(state "${OWN}-settings")" "active=false minimized=false here=true"
expect "no window: the shell is still running" "$(vm "pgrep -u ${ISOTEST_USER} -c -x ${OWN}-shell")" "1"

finish
