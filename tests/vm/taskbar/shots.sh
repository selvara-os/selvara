#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The taskbar layout's VM check (Nightly 3, docs/design/taskbar-layout):
# installs the built packages on a copy of an installed system, turns the
# layout on and takes the screenshot grid, dark and light, English and
# Italian: the floating bar, the bar attached under a maximized window, the
# App menu, the popover of each live activity (music, timer, download,
# call) and Settings > Taskbar. Then, in every dock style (the Dock, the
# taskbar, the taskbar layout floating and attached), it minimizes two
# windows and compares where KWin sends them with where their icons are.
#
# Usage (one VM slot, software rendering for screenshots):
#   DEVVM_GPU=software VM_SIZE=small build/scripts/vm-slot.sh \
#       tests/vm/taskbar/shots.sh BASE_DIR WORK_DIR OUT_DIR DEBS_DIR
# BASE_DIR holds disk.qcow2 and efivars.fd (copied, never written); the VM
# lives in WORK_DIR/vm and is left there powered off (TB_KEEP=1) for a later
# frame-time run, or removed. OUT_DIR gets the pictures, geometry.txt and
# log.txt. TB_LANGS and TB_THEMES narrow the grid (default "en it" and
# "dark light"). TB_HOLD names a file: once the packages are in and the
# session is up, the run waits while that file exists (the slot stays
# taken), for a look at the running VM.
set -euo pipefail

# shellcheck source=../../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config

BASE="${1:?BASE_DIR}"
WORK="${2:?WORK_DIR}"
OUT="${3:?OUT_DIR}"
DEBS="${4:?DEBS_DIR}"
HERE="${REPO_ROOT}/tests/vm/taskbar"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${WORK}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
RC="${DISTRO_ID}rc"
G=/tmp/tb
LANGS="${TB_LANGS:-en it}"
THEMES="${TB_THEMES:-dark light}"

[[ -r "${BASE}/disk.qcow2" && -r "${BASE}/efivars.fd" ]] || die "no disk in ${BASE}"
mkdir -p "${OUT}"
LOG="${OUT}/log.txt"
: >"${LOG}"
note() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "${LOG}"; }

vm() { timeout "${VM_TIMEOUT:-300}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
wait_ssh() { local _; for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    local _
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
cleanup() {
    "${DEVVM}" stop >/dev/null 2>&1 || true
    [[ "${TB_KEEP:-0}" == 1 ]] || rm -f "${WORK}/vm/disk.qcow2"
}
trap cleanup EXIT

shot() {
    # Software rendering draws a popup's first frame slowly (icons load).
    sleep "${2:-3.5}"
    if "${DEVVM}" screenshot "${OUT}/$1.png" >/dev/null 2>&1; then
        note "shot $1"
    else
        note "shot $1 FAILED"
    fi
}
# A control that is not there is noted, and the run goes on.
press() { session "python3 -I ${G}/guest.py press '$1' ${2:-20}" >>"${LOG}" 2>&1 || true; }
setkey() { session "kwriteconfig6 --file ${RC} --group $1 --key $2 $3 --notify '$4'"; }
kwin_script() {
    local file
    file="$(mktemp)"
    printf '%s\n' "$1" >"${file}"
    vm "cat > ${G}/script.js" <"${file}"
    rm -f "${file}"
    session "id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss ${G}/script.js tb | awk '{print \$2}'); busctl --user call org.kde.KWin /Scripting/Script\${id} org.kde.kwin.Script run >/dev/null; sleep 0.3; busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s tb >/dev/null || true"
}
maximize() { kwin_script "for (const w of workspace.windowList()) { if (w.resourceClass == \"$1\") { w.setMaximize($2, $2); workspace.activeWindow = w; } }"; }
# Closes a popup; a second press in case the first came before it took
# the keyboard (software rendering is slow to show it).
key_esc() {
    "${DEVVM}" key esc >/dev/null 2>&1 || true
    sleep 1
    "${DEVVM}" key esc >/dev/null 2>&1 || true
    sleep 0.5
}

# --- the VM -------------------------------------------------------------------
rm -rf "${WORK}/vm"
install -d "${WORK}/vm"
cp --reflink=auto "${BASE}/disk.qcow2" "${BASE}/efivars.fd" "${WORK}/vm/"
[[ ! -r "${BASE}/known_hosts" ]] || cp "${BASE}/known_hosts" "${WORK}/vm/"
chmod 644 "${WORK}"/vm/*
"${DEVVM}" start >>"${LOG}" 2>&1
wait_ssh || die "no SSH"
wait_session || die "no session"
sleep 10
vm "mkdir -p /tmp/tbdebs"
for deb in "${DEBS}"/*.deb; do
    [[ "${deb}" == *-dbgsym_* ]] && continue
    name="$(basename "${deb}")"
    vm "cat > /tmp/tbdebs/${name}" <"${deb}"
done
vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --allow-downgrades /tmp/tbdebs/*.deb" >>"${LOG}" 2>&1 || die "the packages did not install (log.txt)"
vm "dpkg-query -W -f='\${Package} \${Version}\n' ${DISTRO_ID}-shell ${DISTRO_ID}-settings ${DISTRO_ID}-design ${DISTRO_ID}-decoration ${DISTRO_ID}-welcome 2>/dev/null" | tee -a "${LOG}"
# What the App menu's More opens (kio-extras' recentlyused worker).
vm "ls /usr/lib/x86_64-linux-gnu/qt6/plugins/kf6/kio/ | grep -i recent || echo 'no recentlyused worker'" | sed 's/^/kio: /' | tee -a "${LOG}"
vm "sudo systemctl reboot" >/dev/null 2>&1 || true
sleep 30
wait_ssh || die "no SSH after the reboot"
wait_session || die "no session after the reboot"
sleep 25
vm "pkill -x ${DISTRO_ID}-welcome; pkill -f '^/usr/bin/${DISTRO_ID}-settings'; true" >/dev/null 2>&1
# The new shell must be running: a QML error stops it at start.
if ! session "systemctl --user is-active --quiet ${DISTRO_ID}-shell.service"; then
    session "journalctl --user -b -u ${DISTRO_ID}-shell.service --no-pager -o cat | tail -n 60" >"${OUT}/shell-start.txt" 2>&1 || true
    die "the shell did not start (shell-start.txt)"
fi

vm "mkdir -p ${G}"
vm "cat > ${G}/guest.py" <"${HERE}/guest.py"
session "kwriteconfig6 --file ${RC} --group Welcome --key Finished true; pkill -x ${DISTRO_ID}-welcome || true"
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
# Recent files for the App menu: a few documents opened by the system's
# own record (recently-used.xbel, as applications write it).
session "mkdir -p ~/Documents && for n in 'Nightly 3 notes.md' 'Taskbar spec.pdf' 'Forest wallpaper.png' 'Release checklist.ods'; do echo x > ~/Documents/\"\$n\"; done"
session "python3 -I - <<'PY'
import os, time, urllib.parse
home = os.path.expanduser('~')
names = ['Nightly 3 notes.md', 'Taskbar spec.pdf', 'Forest wallpaper.png', 'Release checklist.ods']
now = time.time()
rows = []
for i, n in enumerate(names):
    t = time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime(now - i * 9000))
    href = 'file://' + urllib.parse.quote(home + '/Documents/' + n)
    rows.append('<bookmark href=\"%s\" added=\"%s\" modified=\"%s\" visited=\"%s\"/>' % (href, t, t, t))
open(home + '/.local/share/recently-used.xbel', 'w').write('<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<xbel version=\"1.0\">\n' + '\n'.join(rows) + '\n</xbel>\n')
PY"
ART="$(vm "ls /usr/share/wallpapers/${DISTRO_ID}-*/contents/images/*.jpg /usr/share/wallpapers/${DISTRO_ID}-*/contents/images/*.png 2>/dev/null | head -n1" | tr -d '\r')"
note "artwork ${ART:-none}"
# A microphone for the call: a virtual source to record from.
session "pactl load-module module-null-sink sink_name=tbmic media.class=Audio/Source/Virtual >/dev/null 2>&1 || true"

if [[ -n "${TB_HOLD:-}" ]]; then
    note "holding while ${TB_HOLD} exists"
    while [[ -e "${TB_HOLD}" ]]; do sleep 5; done
fi

# Only the windows of the check: the Settings window the session opened goes.
session "pkill -f '^/usr/bin/${DISTRO_ID}-settings' >/dev/null 2>&1; true"

# The taskbar layout on, a Files window to the side as in the design.
setkey Dock TaskbarLayout --type=bool true
sleep 4
note "kwinrc buttons: $(session "kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnLeft")|$(session "kreadconfig6 --file kwinrc --group org.kde.kdecoration2 --key ButtonsOnRight")"

open_files() {
    session "systemctl --user stop tb-files.service >/dev/null 2>&1; systemd-run --user --quiet --collect --unit=tb-files --setenv=LANGUAGE=$1 --setenv=LANG=$2 dolphin ~/Documents"
    sleep 5
    kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "org.kde.dolphin" || w.resourceClass == "dolphin") { w.setMaximize(false, false); w.frameGeometry = { x: 230, y: 96, width: 920, height: 650 }; workspace.activeWindow = w; } }'
    sleep 1
}

for lang in ${LANGS}; do
    case "${lang}" in
        it) code=it locale=it_IT.UTF-8 ;;
        *) code=en locale=en_US.UTF-8 ;;
    esac
    session "systemctl --user set-environment LANGUAGE=${code} LANG=${locale}; systemctl --user restart ${DISTRO_ID}-shell.service"
    sleep 12
    open_files "${code}" "${locale}"
    for theme in ${THEMES}; do
        session "plasma-apply-colorscheme ${DISTRO_NAME}${theme^} >/dev/null 2>&1 || true"
        sleep 5
        tag="${lang}-${theme}"

        shot "${tag}-01-floating" 2
        maximize org.kde.dolphin true
        shot "${tag}-02-attached" 2.5
        # The application menu button in the title bar (after the three
        # window buttons of the maximized window), its menu open.
        "${DEVVM}" pointer "${TB_MENU_X:-85}" "${TB_MENU_Y:-14}" >/dev/null 2>&1 || true
        sleep 0.6
        "${DEVVM}" click >/dev/null 2>&1 || true
        shot "${tag}-02b-title-menu" 2
        key_esc
        "${DEVVM}" pointer 960 500 >/dev/null 2>&1 || true
        maximize org.kde.dolphin false
        sleep 2

        if [[ "${lang}" == it ]]; then press "Menu app"; else press "App menu"; fi
        shot "${tag}-03-app-menu"
        key_esc
        sleep 1

        # Music.
        session "systemd-run --user --quiet --collect --unit=tb-media python3 -I ${G}/guest.py media '${ART}'"
        sleep 4
        if [[ "${lang}" == it ]]; then press "In riproduzione"; else press "Now playing"; fi
        shot "${tag}-04-media"
        key_esc
        session "systemctl --user stop tb-media.service" || true
        sleep 2

        # The timer, started from the Island's presets (the only place a
        # timer starts), then shown by the taskbar's pill.
        setkey Taskbar LiveActivities "" island
        sleep 2
        session "busctl --user call org.kde.kglobalaccel /component/${DISTRO_ID//-/_}_shell org.kde.kglobalaccel.Component invokeShortcut s toggle_activity_island" >/dev/null 2>&1 || true
        sleep 2
        press "Timer" 6 || true
        sleep 1
        if [[ "${lang}" == it ]]; then press "10 minuti" 6; else press "10 minutes" 6; fi
        key_esc
        setkey Taskbar LiveActivities "" taskbar
        sleep 3
        press "Timer"
        shot "${tag}-05-timer"
        if [[ "${lang}" == it ]]; then press "Annulla" 5; else press "Cancel" 5; fi
        sleep 2

        # A download.
        session "systemd-run --user --quiet --collect --unit=tb-job python3 -I ${G}/guest.py job \$HOME/Downloads/${DISTRO_ID}-2.2.2.iso"
        sleep 4
        press "${DISTRO_ID}-2.2.2.iso"
        shot "${tag}-06-download"
        key_esc
        session "systemctl --user stop tb-job.service" || true
        sleep 3

        # A call: a program recording from the microphone.
        session "systemd-run --user --quiet --collect --unit=tb-call pw-record --target tbmic /dev/null"
        sleep 6
        if [[ "${lang}" == it ]]; then press "Chiamata"; else press "Call"; fi
        shot "${tag}-07-call"
        key_esc
        session "systemctl --user stop tb-call.service" || true
        sleep 4

        # Settings > Taskbar.
        session "pkill -f '^/usr/bin/${DISTRO_ID}-settings' >/dev/null 2>&1; systemctl --user stop tb-settings.service >/dev/null 2>&1; systemd-run --user --quiet --collect --unit=tb-settings --setenv=LANGUAGE=${code} --setenv=LANG=${locale} ${DISTRO_ID}-settings kcm_${DISTRO_ID}_taskbar"
        sleep 12
        shot "${tag}-08-settings" 1
        session "systemctl --user stop tb-settings.service >/dev/null 2>&1; pkill -f '^/usr/bin/${DISTRO_ID}-settings' >/dev/null 2>&1; true"
        sleep 2
    done
done

# --- where windows minimize to, in every dock style ---------------------------
session "systemctl --user set-environment LANGUAGE=en LANG=en_US.UTF-8; systemctl --user restart ${DISTRO_ID}-shell.service"
sleep 12
GEO="${OUT}/geometry.txt"
: >"${GEO}"
session "systemctl --user stop tb-term.service >/dev/null 2>&1; systemd-run --user --quiet --collect --unit=tb-term alacritty"
open_files en en_US.UTF-8
sleep 3
style() {
    local name="$1"
    sleep 4
    # The icons as the screen reader sees them (the dock's surface is at the
    # bottom of the screen: its height comes with them).
    session "python3 -I - <<'PY'
import gi
gi.require_version('Atspi', '2.0')
from gi.repository import Atspi
def walk(n, d=0):
    if n is None or d > 60:
        return
    for i in range(n.get_child_count()):
        c = n.get_child_at_index(i)
        if c is None:
            continue
        yield c
        yield from walk(c, d + 1)
desk = Atspi.get_desktop(0)
for i in range(desk.get_child_count()):
    app = desk.get_child_at_index(i)
    if app is None or '${DISTRO_ID}-shell' not in (app.get_name() or ''):
        continue
    for w in range(app.get_child_count()):
        win = app.get_child_at_index(w)
        if win is None or win.get_name() != 'Dock':
            continue
        we = win.get_extents(Atspi.CoordType.WINDOW)
        print('DOCKWINDOW %d %d' % (we.width, we.height))
        for c in walk(win):
            if c.get_role() == Atspi.Role.PUSH_BUTTON and c.get_name():
                e = c.get_extents(Atspi.CoordType.WINDOW)
                print('ICON %s %d %d %d %d' % (c.get_name(), e.x, e.y, e.width, e.height))
PY" | sed "s/^/${name} /" >>"${GEO}" 2>&1 || true
    kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "Alacritty" || w.resourceClass == "org.kde.dolphin") { w.minimized = true; } }'
    sleep 2
    kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "Alacritty" || w.resourceClass == "org.kde.dolphin") { const g = w.iconGeometry; console.info("TBGEO " + w.resourceClass + " " + Math.round(g.x) + " " + Math.round(g.y) + " " + Math.round(g.width) + " " + Math.round(g.height)); } }'
    sleep 1
    session "journalctl --user -b --since=-60s --no-pager -o cat | grep -a TBGEO | tail -n 2" | sed "s/^.*TBGEO/${name} KWIN/" >>"${GEO}" 2>&1 || true
    "${DEVVM}" screenshot "${OUT}/geometry-${name}.png" >/dev/null 2>&1 || true
    kwin_script 'for (const w of workspace.windowList()) { if (w.resourceClass == "Alacritty" || w.resourceClass == "org.kde.dolphin") { w.minimized = false; } }'
    sleep 2
}
setkey Dock TaskbarLayout --type=bool false
setkey Dock Style "" dock
style dock
setkey Dock Style "" taskbar
style taskbar
setkey Dock Style "" dock
setkey Dock TaskbarLayout --type=bool true
style layout-floating
maximize org.kde.dolphin true
style layout-attached
maximize org.kde.dolphin false
note "geometry: $(wc -l <"${GEO}") lines"
session "journalctl --user -b -u ${DISTRO_ID}-shell.service --no-pager -o short-monotonic | grep -aiE 'qml|warning|error' | tail -n 200" >"${OUT}/shell-warnings.txt" 2>&1 || true
vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
note "done"
