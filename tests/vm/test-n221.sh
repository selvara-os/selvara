#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 2.2.1 (ADR-0711): Debian's KWin 4:6.3.6-1+deb13u1 against our KWin
# plugins, on a real Nightly 2.2 system with i386 multiarch and Steam. The
# base is a reflink copy (the original is never written); the candidate site
# is served from a local copy, as tests/vm/test-n22.sh does. The update from
# Settings > Software Update is tests/vm/test-n22.sh with this base.
#
# Modes:
#   apt       the terminal path: apt-get -s full-upgrade removes nothing and
#             brings the new KWin; apt-get full-upgrade; restart; the session
#             (decoration, rounded corners, window motion, Island, Dock);
#             the held stack holds afterwards
#   recovery  a tester who confirmed the removals of apt full-upgrade with
#             Nightly 2.2 published, then runs the recovery command once
#             2.2.1 is published; restart; the session
#   session   only the session checks, on a disk that is already updated
#   guard     the hard rule: with Nightly 2.2's plugins and Debian's new KWin
#             (an update that would remove them), Settings > Software Update
#             with the new Settings refuses with its plain message and
#             prepares nothing, and the restart's own check (offline-update)
#             refuses the same packages; N221_DEBS is a folder with the new
#             selvara-base, selvara-apt-source and selvara-settings
#
# Usage (one VM slot):
#   N221_DIR=/scratch N221_BASE=/base N221_SITE_STATE=/state N221_NEW=<version> \
#     build/scripts/vm-slot.sh tests/vm/test-n221.sh apt|recovery|session
# N221_BASE holds disk.qcow2 and efivars.fd; N221_SITE_STATE is the state
# folder of build/scripts/publish-updates.sh with release/site.tar.gz of the
# candidate site. Result: log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2317,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

MODE="${1:?usage: test-n221.sh apt|recovery|session}"
DIR="${N221_DIR:?N221_DIR: the scratch folder}"
BASE_DIR="${N221_BASE:?N221_BASE: folder with disk.qcow2 and efivars.fd}"
NEW="${N221_NEW:?N221_NEW: the version the update brings}"
STATE="${N221_SITE_STATE:-}"
KWIN_NEW="${N221_KWIN:-4:6.3.6-1+deb13u1}"
LIVE_URL="https://updates.selvaraos.org/"
LOG="${DIR}/log"
HTTP_PORT=$((8670 + ${DEVVM_SLOT:-1}))
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-virgl}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
case "${MODE}" in
    apt|recovery) [[ -r "${STATE}/release/site.tar.gz" ]] || die "no site.tar.gz in N221_SITE_STATE (${STATE})" ;;
    session) ;;
    guard) [[ -d "${N221_DEBS:-}" ]] || die "N221_DEBS: the folder with the new debs" ;;
    *) die "unknown mode ${MODE}" ;;
esac
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
START="$(date +%s)"

vm() { timeout "${VM_TIMEOUT:-600}" "${DEVVM}" ssh "$@"; }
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
        sed 's/^/    /' "${LOG}/check-${name}.log" | tail -n 12
        results+=("FAIL ${name}")
        printf 'FAIL %s\n' "${name}"
    fi
}
finish() {
    printf '%s\n' "${results[@]}" > "${LOG}/result.txt"
    trap - EXIT
    vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1 || true
    kill "${SERVER:-0}" 2>/dev/null || true
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap 'kill "${SERVER:-0}" 2>/dev/null || true; "${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
restart() {
    vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    sleep 20
    wait_ssh && wait_session && sleep 30
}
point_to() { # point_to URL: the nightly source of the system
    vm "sudo ${OWN}-nightly enable >/dev/null 2>&1; sudo sed -i 's#^URIs: .*#URIs: $1#' /etc/apt/sources.list.d/${OWN}-nightly.sources; sudo apt-get update -q"
}

# No own package removed, the new KWin installed.
sim_clean() { # sim_clean FILE
    local file="$1"
    vm "sudo LC_ALL=C apt-get -s full-upgrade" > "${file}" 2>&1 || { cat "${file}"; return 1; }
    grep -E '^(Remv|Inst)' "${file}" | head -n 80
    if grep -q '^Remv ' "${file}"; then
        echo "something is removed"
        return 1
    fi
}
sim_new_kwin() {
    grep -E "^Inst kwin-wayland .*\(${KWIN_NEW//+/\\+} " "${LOG}/sim-before.txt"
}

# The Selvara session as a person sees it.
s_versions() {
    vm "dpkg-query -W kwin-wayland ${OWN}-base ${OWN}-decoration ${OWN}-rounded-corners ${OWN}-window-motion ${OWN}-desktop ${OWN}-shell; grep PRETTY_NAME /etc/os-release"
    [[ "$(vm "dpkg-query -W -f='\${Version}' kwin-wayland")" == "${KWIN_NEW}" ]] || return 1
    local p
    for p in base decoration rounded-corners window-motion desktop; do
        [[ "$(vm "dpkg-query -W -f='\${db:Status-Abbrev}' ${OWN}-${p}")" == ii* ]] || { echo "${OWN}-${p} not installed"; return 1; }
    done
    [[ "$(vm "dpkg-query -W -f='\${Version}' ${OWN}-decoration")" == "${NEW}" ]] || return 1
}
s_kwin() {
    session "busctl --user call org.kde.KWin /KWin org.kde.KWin supportInformation" > "${LOG}/support-information.txt" 2>&1 || return 1
    session "busctl --user get-property org.kde.KWin /Effects org.kde.kwin.Effects loadedEffects" > "${LOG}/loaded-effects.txt" 2>&1 || return 1
    cat "${LOG}/loaded-effects.txt"
    grep -o 'Plugin: [^\\]*' "${LOG}/support-information.txt" | head -n 3
    grep -q "Plugin: org.${OWN}.decoration" "${LOG}/support-information.txt" || { echo "decoration not loaded"; return 1; }
    grep -q "${OWN}_window_motion" "${LOG}/loaded-effects.txt" || { echo "window motion not loaded"; return 1; }
    grep -q 'shapecorners' "${LOG}/loaded-effects.txt" || { echo "rounded corners not loaded"; return 1; }
}
s_window() { # a window opens with our decoration, corners and the opening motion
    session "systemd-run --user --quiet --collect --unit=n221-settings ${OWN}-settings" >/dev/null 2>&1
    local i
    for i in 1 2 3 4 5 6; do
        sleep 0.15
        shot "window-open-${i}"
    done
    sleep 6
    shot window
    # Settings is one instance: a second start hands over and exits, so
    # the running process is what counts.
    vm "pgrep -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-settings( |$)'" || return 1
}
s_island_dock() {
    local tree
    tree="$(session "python3 -I - <<'PY'
import gi
gi.require_version('Atspi', '2.0')
from gi.repository import Atspi
desktop = Atspi.get_desktop(0)
for i in range(desktop.get_child_count()):
    app = desktop.get_child_at_index(i)
    if app and app.get_name() == '${OWN}-shell':
        def walk(node, depth):
            if depth > 12:
                return
            for j in range(node.get_child_count()):
                child = node.get_child_at_index(j)
                if child is None:
                    continue
                name = child.get_name()
                if name:
                    print(child.get_role_name() + '\t' + name)
                walk(child, depth + 1)
        walk(app, 0)
PY" 2>&1)"
    printf '%s\n' "${tree}" > "${LOG}/shell-names.txt"
    shot shell
    vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell"
    session "busctl --user list | grep -i -E 'org.kde.plasmashell|org.freedesktop.Notifications'"
    grep -c . "${LOG}/shell-names.txt"
    grep -q -i 'trash\|cestino' "${LOG}/shell-names.txt" || { echo "no Dock (Trash) in the shell's accessible names"; return 1; }
}
session_checks() {
    check versions s_versions
    check kwin-plugins s_kwin
    check window s_window
    check island-dock s_island_dock
    check journal-kwin bash -c "! timeout 60 ${DEVVM} ssh \"sudo journalctl -b -o cat --no-pager | grep -E 'Could not load|failed to load|Cannot load' | grep -i -E '${OWN}|shapecorners|decoration'\""
}

serve_site() {
    install -d "${DIR}/www"
    tar -xzf "${STATE}/release/site.tar.gz" -C "${DIR}/www"
    find "${DIR}/www" -exec touch {} +
    python3 -I -m http.server "${HTTP_PORT}" --bind 127.0.0.1 --directory "${DIR}/www" > "${LOG}/http.log" 2>&1 &
    SERVER=$!
    sleep 1
}

"${DEVVM}" start
check boot wait_ssh
check session-start wait_session
[[ "${results[*]}" != *FAIL* ]] || finish
sleep 20
vm "sudo -n true; sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1 || true
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1 || true
vm "dpkg --print-foreign-architectures; dpkg-query -W libc6:i386 libgl1-mesa-dri:i386; flatpak list --system --columns=application | grep -i steam" > "${LOG}/i386-steam.txt" 2>&1

case "${MODE}" in
apt)
    serve_site
    point_to "http://10.0.2.2:${HTTP_PORT}/" > "${LOG}/apt-update.txt" 2>&1
    check sim-before sim_clean "${LOG}/sim-before.txt"
    check sim-new-kwin sim_new_kwin
    vm "sudo DEBIAN_FRONTEND=noninteractive LC_ALL=C apt-get full-upgrade -y -q" > "${LOG}/full-upgrade.txt" 2>&1
    check full-upgrade bash -c "grep -E '[0-9]+ upgraded, [0-9]+ newly installed, 0 to remove' '${LOG}/full-upgrade.txt'"
    check restart restart
    shot after-restart
    session_checks
    check held-file vm "cat /etc/apt/preferences.d/${OWN}-held-stack.pref | head -n 30; apt-cache policy kwin-wayland libqt6core6t64 libgl1-mesa-dri:i386 mesa-vulkan-drivers:i386 | grep -E '^[a-z]|\\*\\*\\*|990'"
    check held-pins bash -c "timeout 60 ${DEVVM} ssh 'apt-cache policy kwin-wayland' | grep -E '^ +\\*\\*\\* .* 990$'"
    check sim-after sim_clean "${LOG}/sim-after.txt"
    ;;
recovery)
    # Nightly 2.2 as it is live today: the tester confirms the removals.
    point_to "${LIVE_URL}" > "${LOG}/apt-update-live.txt" 2>&1
    vm "sudo LC_ALL=C apt-get -s full-upgrade" > "${LOG}/sim-broken.txt" 2>&1
    vm "sudo DEBIAN_FRONTEND=noninteractive LC_ALL=C apt-get full-upgrade -y -q" > "${LOG}/broken-upgrade.txt" 2>&1
    check broken bash -c "grep -E '^Removing ${OWN}-(desktop|decoration)' '${LOG}/broken-upgrade.txt'"
    check restart-broken restart
    shot broken
    session "busctl --user get-property org.kde.KWin /Effects org.kde.kwin.Effects loadedEffects" > "${LOG}/broken-effects.txt" 2>&1 || true
    # 2.2.1 published: the local copy of the candidate site stands for it.
    serve_site
    vm "sudo sed -i 's#^URIs: .*#URIs: http://10.0.2.2:${HTTP_PORT}/#' /etc/apt/sources.list.d/${OWN}-nightly.sources"
    # The recovery command, as testers paste it (answers given with yes).
    vm "yes | sudo LC_ALL=C sh -c 'apt update && apt install ${OWN}-desktop && apt full-upgrade'" > "${LOG}/recovery-command.txt" 2>&1
    check recovery-command bash -c "grep -E 'Setting up ${OWN}-decoration' '${LOG}/recovery-command.txt' && ! grep -E '^Removing ${OWN}' '${LOG}/recovery-command.txt'"
    check restart restart
    shot after-recovery
    session_checks
    ;;
guard)
    vm "rm -rf /tmp/nd; mkdir -p /tmp/nd /tmp/ui-test"
    for f in "${N221_DEBS}"/*.deb; do vm "cat > /tmp/nd/$(basename "${f}")" < "${f}"; done
    for f in press.py names.py; do vm "cat > /tmp/ui-test/${f}" < "${REPO_ROOT}/tests/vm/update/${f}"; done
    vm "sudo DEBIAN_FRONTEND=noninteractive dpkg -i /tmp/nd/*.deb" > "${LOG}/install-new.txt" 2>&1
    point_to "${LIVE_URL}" > "${LOG}/apt-update-live.txt" 2>&1
    vm "sudo LC_ALL=C apt-get -s full-upgrade" > "${LOG}/sim-danger.txt" 2>&1
    check danger-exists bash -c "grep -E '^Remv ${OWN}-' '${LOG}/sim-danger.txt'"
    session "systemd-run --user --quiet --collect --unit=n221-updates ${OWN}-settings kcm_${OWN}_updates" >/dev/null 2>&1
    sleep 12
    session "python3 -I /tmp/ui-test/press.py '*' 'Restart and Update' 90" > "${LOG}/press-1.txt" 2>&1
    sleep 3
    shot guard-confirm
    session "python3 -I /tmp/ui-test/press.py '*' 'Restart and Update' 30" > "${LOG}/press-2.txt" 2>&1
    refused() {
        local i
        for i in $(seq 40); do
            session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/guard-names.txt" 2>&1 || true
            grep -q 'take away parts of' "${LOG}/guard-names.txt" && break
            sleep 3
        done
        shot guard-message
        grep 'take away parts of\|fit together' "${LOG}/guard-names.txt" || return 1
        vm "test ! -e /system-update" || { echo "an update was prepared"; return 1; }
    }
    check settings-refuses refused
    # The restart's check, on exactly what PackageKit would prepare.
    backstop() {
        vm "cat > /tmp/backstop.sh" <<'GUEST'
set -u
ids=$(LC_ALL=C apt list --upgradable 2>/dev/null | sed -n 's#^\([^/]*\)/\([^ ]*\) \([^ ]*\) \([^ ]*\) .*#\1;\3;\4;\2#p' | paste -sd, -)
printf '[update]\nprepared_ids=%s\n' "${ids}" > /var/lib/PackageKit/prepared-update
cut -c1-300 /var/lib/PackageKit/prepared-update
sed -n '/^PK_PREPARED=/p; /^log() {/,/^}/p; /^keeps_own_packages() {/,/^}/p' "/usr/libexec/$1/offline-update" > /tmp/guard.sh
echo 'keeps_own_packages && echo KEPT || echo REFUSED' >> /tmp/guard.sh
bash /tmp/guard.sh
rm -f /var/lib/PackageKit/prepared-update
GUEST
        vm "sudo bash /tmp/backstop.sh ${OWN}" 2>&1 | tee "${LOG}/backstop.txt"
        grep -qx REFUSED "${LOG}/backstop.txt"
    }
    check offline-refuses backstop
    ;;
session)
    session_checks
    ;;
esac
finish
