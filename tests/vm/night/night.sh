#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Overnight verification of one item on a copy of the 2.2.2 base with the
# release candidate's packages installed. Runs through vm-slot.sh:
#   VM_SIZE=small DEVVM_GPU=software build/scripts/vm-slot.sh \
#       tests/vm/night/night.sh ITEM OUT_DIR
# NIGHT_BASE (disk.qcow2, efivars.fd), NIGHT_DEBS (the .deb files),
# NIGHT_WORK (scratch). DEVVM_RESOLUTION and NIGHT_SCALE set the display.
# Writes OUT_DIR/result.txt (PASS/FAIL per check), versions.txt, log.txt.
set -uo pipefail

# shellcheck source=../../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config
# load_config sets its own DEVVM_RESOLUTION: the wanted mode comes in NIGHT_MODE.
[[ -z "${NIGHT_MODE:-}" ]] || export DEVVM_RESOLUTION="${NIGHT_MODE}"

ITEM="${1:?ITEM}"
OUT="${2:?OUT_DIR}"
BASE="${NIGHT_BASE:-${MAIN_ROOT}/../selvara-worktrees/n3b-night/out/verify-scratch/base-rc3}"
DEBS="${NIGHT_DEBS:-${MAIN_ROOT}/out/rc1-debs}"
WORK="${NIGHT_WORK:?NIGHT_WORK}/${ITEM}"
STAMP_WANTED="${NIGHT_STAMP:-n202611222200}"
OWN="${DISTRO_ID}"
HERE="${REPO_ROOT}/tests/vm"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${WORK}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
mkdir -p "${OUT}"
: > "${OUT}/result.txt"
FAILED=0

vm() { timeout "${VM_TIMEOUT:-300}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
res() { # PASS|FAIL text
    printf '%s %s\n' "$1" "$2" | tee -a "${OUT}/result.txt"
    [[ "$1" == PASS ]] || FAILED=1
}
shot() { "${DEVVM}" screenshot "${OUT}/$1.png" >/dev/null 2>&1 || true; }
wait_session() { for _ in $(seq 150); do vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }
names() { session "python3 -I /tmp/ui-test/names.py '${1:-*}'"; }
press() { session "${PRESS_RADIO:+PRESS_RADIO=1} python3 -I /tmp/ui-test/press.py '${2:-*}' '$1' ${3:-20}"; }
pagestop() { session "pkill -f '^/usr/bin/${OWN}-settings' >/dev/null 2>&1; systemctl --user stop walk-app.service >/dev/null 2>&1; true"; }
open_page() { # kcm name, language
    pagestop
    local lang="${2:-en}" loc=en_US.UTF-8
    [[ "${lang}" == it ]] && loc=it_IT.UTF-8
    session "systemd-run --user --quiet --collect --unit=walk-app --setenv=LANGUAGE=${lang} --setenv=LANG=${loc} --setenv=LC_ALL=${loc} ${OWN}-settings $1"
    sleep 6
}
click() { # accessible name: a real pointer click through the extents
    local row x y w h ox oy
    row="$(session "python3 -I /tmp/ui-test/extents.py '*'" | awk -F'\t' -v n="$1" '$2==n && $5>0 && $6>0 && !r {r=$0} END{print r}')"
    if [[ -z "${row}" ]]; then
        session "python3 -I /tmp/ui-test/extents.py '*'" > "${OUT}/click-fail-${1// /_}.txt" 2>&1
        return 1
    fi
    IFS=$'\t' read -r _ _ x y w h <<<"${row}"
    ox=0; oy=0
    if [[ "${CLICK_REL:-1}" == 1 ]]; then
        read -r ox oy < <(origin)
    fi
    # the accessibility extents are logical pixels: the screen has scale times as many
    "${DEVVM}" pointer "$(python3 -I -c 'import sys;print(int((int(sys.argv[1])+int(sys.argv[2])+int(sys.argv[3])//2)*float(sys.argv[4])))' "${x}" "${ox}" "${w}" "${NIGHT_SCALE:-1}")" "$(python3 -I -c 'import sys;print(int((int(sys.argv[1])+int(sys.argv[2])+int(sys.argv[3])//2)*float(sys.argv[4])))' "${y}" "${oy}" "${h}" "${NIGHT_SCALE:-1}")" >/dev/null
    sleep 0.6
    "${DEVVM}" click >/dev/null
}
origin() {
    session "echo 'var ws = workspace.windowList().filter(function (x) { return x.caption.indexOf(\"Selvara Settings\") >= 0; }); var w = ws.length ? ws[0] : workspace.activeWindow; if (w) { print(\"night-origin \" + w.clientGeometry.x + \" \" + w.clientGeometry.y); }' > /tmp/o.js; since=\$(date '+%Y-%m-%d %H:%M:%S'); id=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/o.js nightorigin | awk '{print \$2}'); busctl --user call org.kde.KWin /Scripting/Script\$id org.kde.kwin.Script run >/dev/null; sleep 1; busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s nightorigin >/dev/null; journalctl --user --since \"\$since\" -o cat --no-pager | sed -n 's/^js: night-origin //p' | tail -n1" | awk 'NF==2{print int($1), int($2)} NF!=2{print 0, 0}'
}

up() {
    [[ -r "${BASE}/disk.qcow2" && -r "${BASE}/efivars.fd" ]] || die "no base in ${BASE}"
    rm -rf "${WORK}"; install -d "${WORK}/vm"
    cp --reflink=auto "${BASE}/disk.qcow2" "${BASE}/efivars.fd" "${WORK}/vm/"
    [[ ! -r "${BASE}/known_hosts" ]] || cp "${BASE}/known_hosts" "${WORK}/vm/"
    chmod 644 "${WORK}"/vm/*
    for _ in $(seq 18); do timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1 || break; sleep 10; done
    "${DEVVM}" start || die "VM did not start"
    for _ in $(seq 90); do vm true 2>/dev/null && break; sleep 5; done
    wait_session || die "no session"
    sleep 15
    vm "mkdir -p /tmp/ui-test /tmp/rcdebs"
    for f in press.py names.py extents.py; do vm "cat > /tmp/ui-test/${f}" < "${HERE}/update/${f}"; done
    vm "cat > /tmp/ui-test/states.py" < "${HERE}/walk/states.py"
    vm "cat > /tmp/ui-test/guest.py" < "${REPO_ROOT}/tests/migration/guest.py"
    for deb in "${DEBS}"/*.deb; do
        [[ "${deb}" == *-dbgsym_* ]] && continue
        vm "cat > /tmp/rcdebs/$(basename "${deb}")" < "${deb}"
    done
    local try
    for try in 1 2 3; do
        vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --allow-downgrades /tmp/rcdebs/*.deb" > "${OUT}/install.txt" 2>&1 && break
        tail -n 8 "${OUT}/install.txt"; sleep 45
        [[ ${try} == 3 ]] && die "packages did not install"
    done
    vm "dpkg-query -W '${OWN}-*'" > "${OUT}/versions.txt" 2>&1
    grep -q "${STAMP_WANTED}" "${OUT}/versions.txt" || { echo "INVALID: no ${STAMP_WANTED} installed" | tee -a "${OUT}/result.txt"; die "wrong packages"; }
    grep -E "^${OWN}-(base|shell)\b" "${OUT}/versions.txt" | tee -a "${OUT}/result.txt"
    vm 'rm -rf ~/.cache/*/qmlcache'
    # The mode is chosen at boot: forget the output layout the base remembered.
    [[ -z "${NIGHT_MODE:-}" ]] || vm 'rm -rf ~/.local/share/kscreen ~/.config/kwinoutputconfig.json'
    # A reboot: SDDM restarted in place does not always sign the user in again.
    vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    sleep 30
    for _ in $(seq 90); do vm true 2>/dev/null && break; sleep 5; done
    wait_session || { shot session-missing; vm "journalctl -b -u sddm --no-pager | tail -n 30" > "${OUT}/sddm-journal.txt" 2>&1; die "session did not come back"; }
    sleep 20
    # /tmp is cleared by the reboot: the helpers go in again
    vm "mkdir -p /tmp/ui-test"
    for f in press.py names.py extents.py; do vm "cat > /tmp/ui-test/${f}" < "${HERE}/update/${f}"; done
    vm "cat > /tmp/ui-test/states.py" < "${HERE}/walk/states.py"
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"
    # The first-login Welcome covers the desktop on the base; it is not the subject here.
    vm "pgrep -a ${OWN}-welcome; grep -A2 '^\[Welcome\]' ~/.config/${OWN}rc; ps -o args= -C ${OWN}-welcome; ls -la ~/.config/autostart; echo '--- journal'; journalctl --user -b --no-pager -o short-precise | grep -i -E 'welcome|whatsnew' | head -20; echo '--- parent'; ps -o pid,ppid,args -C ${OWN}-welcome; ps -eo pid,ppid,args | grep -E 'ksmserver|${OWN}-shell' | head -4" > "${OUT}/welcome-state.txt" 2>&1
    shot after-login
    session "pkill -x ${OWN}-welcome; true"
    sleep 2
}
item_checkrc() { res PASS "recorded welcome-state.txt and after-login.png"; }
COMPLETED=0
down() {
    "${DEVVM}" stop >/dev/null 2>&1
    rm -f "${WORK}/vm/disk.qcow2"
    if (( ! COMPLETED )); then echo "OVERALL FAIL (the run aborted before the checks finished: test infrastructure, no product verdict)" >> "${OUT}/result.txt"
    elif (( FAILED )); then echo "OVERALL FAIL" >> "${OUT}/result.txt"; else echo "OVERALL PASS" >> "${OUT}/result.txt"; fi
}
trap down EXIT

item_probe() {
    for page in storage users displays; do
        open_page "kcm_${OWN}_${page}"
        shot "probe-${page}"
        names "${OWN}-settings*" > "${OUT}/names-${page}.txt" 2>&1 || names '*' > "${OUT}/names-${page}.txt" 2>&1
    done
    res PASS "probe done"
}


has() { grep -qF -- "$1" "$2"; }
size_bytes() { # "28.6 MiB" -> bytes
    python3 -I -c 'import sys;n,u=sys.argv[1].split();m={"B":1,"kB":1e3,"KB":1e3,"MB":1e6,"GB":1e9,"KiB":1024,"MiB":1048576,"GiB":1073741824}
print(int(float(n.replace(",","."))*m[u]))' "$1"
}
app_row() { # confirm dialog for an app: action label, app name; keeps the dialog text in $OUT/dialog-N.txt
    local verb="$1" name="$2" tag="$3" label
    press "${verb} ${name}" || return 1
    sleep 2
    shot "dialog-${tag}"
    names > "${OUT}/dialog-${tag}.txt" 2>&1
    return 0
}

item_storage() {
    vm "bash -s" < "${HERE}/night/fixtures-storage.sh" > "${OUT}/fixtures.txt" 2>&1 || { tail -n 5 "${OUT}/fixtures.txt"; res FAIL "fixtures did not install (test problem)"; return; }
    open_page "kcm_${OWN}_storage"
    sleep 20
    "${DEVVM}" pointer 1080 700 >/dev/null; sleep 1
    wheel 25
    sleep 2; shot page-bottom
    press "Show all apps" '*' 40 || { session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true"; sleep 5; press "Show all apps" '*' 40 || res FAIL "no Show all apps button"; }
    sleep 12
    CLICK_REL=1 click "Search apps" >/dev/null 2>&1 && typetext night
    sleep 35
    names > "${OUT}/names-apps.txt" 2>&1; shot apps-list
    for n in "SysApp" "UserApp" "Night Deb App" "NightImage"; do
        has "${n}" "${OUT}/names-apps.txt" && res PASS "listed: ${n}" || res FAIL "not listed: ${n}"
    done
    # clear cache: the confirmation's size matches what is deleted
    local before dialog bytes diff
    vm "du -sb --max-depth=2 ~/.var/app; flatpak list --app --columns=application,name,size,installation,origin; dpkg-query -W -f='\${Package} \${Installed-Size}\n' nightdeb; ls ~/.cache" > "${OUT}/raw-sizes.txt" 2>&1
    before="$(vm 'du -sb ~/.cache/NightImage | cut -f1')"
    app_row "Clear the cache of" "NightImage" cache
    dialog="$(grep -o 'Its [0-9.,]* [KMGi]*B of cache' "${OUT}/dialog-cache.txt" | head -n1)"
    echo "dialog: ${dialog}; on disk before: ${before} bytes" >> "${OUT}/result.txt"
    if [[ -z "${dialog}" ]]; then res FAIL "no cache confirmation text"; else
        bytes="$(size_bytes "$(sed 's/^Its //; s/ of cache//' <<<"${dialog}")")"
        diff=$(( bytes > before ? bytes - before : before - bytes ))
        (( diff * 20 <= before )) && res PASS "cache confirmation (${dialog}) matches ${before} bytes" || res FAIL "cache confirmation ${dialog} vs ${before} bytes"
    fi
    press "Clear cache" || res FAIL "no Clear cache button in the confirmation"
    sleep 6; shot after-cache
    local left; left="$(vm 'du -sb ~/.cache/NightImage | cut -f1'; vm 'test -e ~/Applications/NightImage.AppImage && echo data-kept')"
    grep -q data-kept <<<"${left}" && [[ "$(head -n1 <<<"${left}")" -lt 100000 ]] && res PASS "cache cleared, data kept" || res FAIL "cache not cleared or data lost: ${left}"
    # user flatpak
    app_row Uninstall "UserApp" user-flatpak
    has "Its " "${OUT}/dialog-user-flatpak.txt" && res PASS "uninstall confirmation shown" || res FAIL "no uninstall confirmation text"
    press Uninstall; sleep 15; shot after-user-flatpak
    vm "flatpak list --user --app --columns=application" | grep -q nighttest && res FAIL "user Flatpak still installed" || res PASS "user Flatpak removed"
    vm "test -d ~/.var/app/org.nighttest.UserApp" && res FAIL "user Flatpak data left behind" || res PASS "user Flatpak data removed with it"
    # AppImage to the trash and back
    app_row Uninstall "NightImage" appimage
    has "moved to the trash" "${OUT}/dialog-appimage.txt" && res PASS "AppImage confirmation says trash" || res FAIL "AppImage confirmation does not say trash"
    press Uninstall; sleep 8; shot after-appimage
    vm 'test ! -e ~/Applications/NightImage.AppImage && test -e ~/.local/share/Trash/files/NightImage.AppImage' && res PASS "AppImage is in the Trash" || res FAIL "AppImage not moved to the Trash"
    vm 'cat ~/.local/share/Trash/info/NightImage.AppImage.trashinfo; p=$(sed -n "s/^Path=//p" ~/.local/share/Trash/info/NightImage.AppImage.trashinfo); mkdir -p "$(dirname "$p")"; mv ~/.local/share/Trash/files/NightImage.AppImage "$p" && rm ~/.local/share/Trash/info/NightImage.AppImage.trashinfo' > "${OUT}/restore.txt" 2>&1
    vm 'test -e ~/Applications/NightImage.AppImage' && res PASS "AppImage restored from the Trash" || res FAIL "AppImage not restored ($(head -c 150 "${OUT}/restore.txt"))"
    # system Flatpak and .deb through the policy prompt: first no answer
    app_row Uninstall "SysApp" system-flatpak
    press Uninstall; sleep 6; shot polkit-flatpak
    names > "${OUT}/polkit-flatpak-names.txt" 2>&1
    grep -qi -E "authenticat|administrator password|polkit" "${OUT}/polkit-flatpak-names.txt" && res PASS "system Flatpak: the policy prompt asks for authentication" || res FAIL "system Flatpak: no authentication prompt seen"
    "${DEVVM}" key esc >/dev/null; sleep 8; shot polkit-flatpak-cancelled
    vm "flatpak list --system --app --columns=application" | grep -q nighttest && res PASS "system Flatpak kept when the prompt is cancelled" || res FAIL "system Flatpak removed without authentication"
    app_row Uninstall "Night Deb App" deb
    press Uninstall; sleep 8; shot polkit-deb
    names > "${OUT}/polkit-deb-names.txt" 2>&1
    grep -qi -E "authenticat|administrator password|polkit" "${OUT}/polkit-deb-names.txt" && res PASS ".deb: the policy prompt asks for authentication" || res FAIL ".deb: no authentication prompt seen"
    "${DEVVM}" key esc >/dev/null; sleep 8
    vm "dpkg -s nightdeb 2>/dev/null | grep -q '^Status: install ok installed'" && res PASS ".deb kept when the prompt is cancelled" || res FAIL ".deb removed without authentication"
    # now authorised by a rule for the test user (the password itself is not typed): the actions run
    vm "sudo tee /etc/polkit-1/rules.d/49-night-test.rules >/dev/null" <<RULES
polkit.addRule(function(action, subject) {
    if (action.id == "org.${OWN}.storage.apps-remove" && subject.user == "${ISOTEST_USER}") { return polkit.Result.YES; }
});
RULES
    vm "sudo systemctl restart polkit"; sleep 3
    app_row Uninstall "SysApp" system-flatpak2; press Uninstall; sleep 20; shot after-system-flatpak
    vm "flatpak list --system --app --columns=application" | grep -q nighttest && res FAIL "system Flatpak still installed after authorisation" || res PASS "system Flatpak removed after authorisation"
    app_row Uninstall "Night Deb App" deb2; press Uninstall; sleep 20; shot after-deb
    vm "dpkg -s nightdeb 2>/dev/null | grep -q '^Status: install ok installed'" && res FAIL ".deb still installed after authorisation" || res PASS ".deb removed after authorisation"
    names > "${OUT}/names-final.txt" 2>&1
    grep -q -P '^list item\tNight Deb App' "${OUT}/names-final.txt" && res FAIL "removed .deb still listed" || res PASS "removed .deb leaves the list"
    vm "flatpak uninstall --help | grep -i -E 'assumeyes|--yes'; echo '--- helper run as root:'; sudo /usr/libexec/${OWN}/storage-helper apps-remove flatpak org.nighttest.SysApp 2>&1 | tail -n 3; echo \"exit=\$?\"" > "${OUT}/flatpak-helper-evidence.txt" 2>&1
    # the system disk stays read-only
    has "System disk, read-only here" "${OUT}/names-final.txt" && res PASS "the system disk is read-only on the page" || res FAIL "system disk read-only line not found"
    vm "journalctl --user -b -o cat --no-pager | grep -a -i 'storage' | tail -n 20" > "${OUT}/storage-journal.txt" 2>&1
}

typetext() { local c; for ((i = 0; i < ${#1}; i++)); do c="${1:i:1}"; "${DEVVM}" key "${c}" >/dev/null; done; }
press_any() { session "PRESS_ANY=1 python3 -I /tmp/ui-test/press.py '*' '$1' ${2:-20}"; }
cfg() { vm "$*" 2>&1; }

snap() { vm "echo '--- sddm'; cat /etc/sddm.conf.d/zz-${OWN}-autologin.conf 2>&1; echo '--- groups'; id -nG tester; echo '--- locker'; cat ~/.config/kscreenlockerrc 2>&1 | head -8; echo '--- shadow-status'; sudo passwd -S tester" > "${OUT}/state-$1.txt" 2>&1; }
item_users() {
    local pw="nt$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n' | tr -c 'a-z0-9' x)" new
    new="${pw}z"
    vm "echo 'tester:${pw}' | sudo chpasswd; sudo useradd -m -G sudo -s /bin/bash nightadmin; sudo usermod -L nightadmin; sudo usermod -aG sudo tester"
    session "pkexec --version >/dev/null"
    open_page "kcm_${OWN}_users"; sleep 8
    shot page-dark; names > "${OUT}/names-page.txt" 2>&1
    for n in "Change Password…" "Use this computer without a password" "Log in automatically"; do
        has "${n}" "${OUT}/names-page.txt" && res PASS "page shows: ${n}" || res FAIL "page lacks: ${n}"
    done
    # avatar picker: the Selvara set, no stock KDE avatars
    press "Change Picture…" || res FAIL "no Change Picture button"
    sleep 3; shot picker; names > "${OUT}/names-picker.txt" 2>&1
    grep -qi -E "konqi|kde" "${OUT}/names-picker.txt" && res FAIL "picker lists KDE avatars" || res PASS "picker lists no KDE avatars (see picker.png)"
    press "Leaf" >/dev/null 2>&1; sleep 4; shot after-avatar
    vm 'test -s ~/.face.icon' && res PASS "avatar written to ~/.face.icon" || res FAIL "no ~/.face.icon after choosing an avatar"
    vm "busctl --system call org.freedesktop.Accounts /org/freedesktop/Accounts org.freedesktop.Accounts FindUserByName s tester" | grep -q . && res PASS "AccountsService knows the user"
    cfg "busctl --system get-property org.freedesktop.Accounts /org/freedesktop/Accounts/User1000 org.freedesktop.Accounts.User IconFile" > "${OUT}/iconfile.txt"
    grep -q "face\|tester\|AccountsService" "${OUT}/iconfile.txt" && res PASS "AccountsService IconFile: $(cat "${OUT}/iconfile.txt")" || res FAIL "IconFile not set: $(cat "${OUT}/iconfile.txt")"
    # lock screen shows the avatar
    session "loginctl lock-session"; sleep 5; shot lockscreen-avatar
    session "loginctl unlock-session"; sleep 3
    # account type: standard needs an administrator prompt
    open_page "kcm_${OWN}_users"; sleep 6
    PRESS_RADIO=1 press "Standard" >/dev/null 2>&1; sleep 5; shot polkit-account-type
    names > "${OUT}/polkit-type-names.txt" 2>&1
    grep -qi -E "authenticat|administrator password|polkit" "${OUT}/polkit-type-names.txt" && res PASS "account type change asks for authentication" || res FAIL "account type change shows no prompt (see polkit-account-type.png)"
    "${DEVVM}" key esc >/dev/null; sleep 4
    vm "id -nG tester" | grep -qw sudo && res PASS "still administrator after the prompt is cancelled" || res FAIL "administrator lost without authentication"
    vm "ls /etc/polkit-1/rules.d /usr/share/polkit-1/rules.d; sudo -n true && echo NOPASSWD-sudo" > "${OUT}/polkit-state.txt" 2>&1
    # automatic login: prompt first, then a rule lets it through
    vm "sudo rm -f /etc/sddm.conf.d/zz-${OWN}-autologin.conf"
    open_page "kcm_${OWN}_users"; sleep 6
    click "Log in automatically" >/dev/null 2>&1; sleep 5; shot polkit-autologin
    names > "${OUT}/polkit-autologin-names.txt" 2>&1
    grep -qi -E "authenticat|administrator password|polkit" "${OUT}/polkit-autologin-names.txt" && res PASS "automatic login asks for authentication" || res FAIL "automatic login shows no prompt"
    "${DEVVM}" key esc >/dev/null; sleep 4
    vm "test -e /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && res FAIL "automatic login set without authentication" || res PASS "automatic login not set when the prompt is cancelled"
    vm "sudo tee /etc/polkit-1/rules.d/49-night-users.rules >/dev/null" <<RULES
polkit.addRule(function(action, subject) {
    if ((action.id == "org.${OWN}.users.autologin" || action.id.indexOf("org.freedesktop.accounts.") == 0) && subject.user == "${ISOTEST_USER}") { return polkit.Result.YES; }
});
RULES
    vm "sudo systemctl restart polkit"; sleep 3
    open_page "kcm_${OWN}_users"; sleep 6
    click "Log in automatically" >/dev/null 2>&1; sleep 6; shot autologin-on; snap autologin-on
    vm "grep -q 'User=tester' /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && res PASS "automatic login written for the user" || res FAIL "automatic login not written after authorisation"
    click "Log in automatically" >/dev/null 2>&1; sleep 6
    vm "test -e /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && res FAIL "automatic login not removed" || res PASS "automatic login removed"
    # standard / administrator with the rule
    PRESS_RADIO=1 press "Standard" >/dev/null 2>&1; sleep 6; shot account-standard; snap account-standard
    vm "id -nG tester" | grep -qw sudo && res FAIL "account type did not change to standard" || res PASS "account type changed to standard"
    PRESS_RADIO=1 press "Administrator" >/dev/null 2>&1; sleep 6
    vm "id -nG tester" | grep -qw sudo && res PASS "account type back to administrator" || res FAIL "account type not restored"
    # no-password option
    click "Use this computer without a password" >/dev/null 2>&1; sleep 4; shot nopassword-prompt
    names > "${OUT}/names-nopw.txt" 2>&1
    press "Turn On" >/dev/null 2>&1; sleep 6; shot nopassword-on; snap nopassword-on
    vm "grep -q 'User=tester' /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && vm "cat ~/.config/kscreenlockerrc" | grep -q -i "Autolock=false" && res PASS "no-password: automatic login on and lock screen off" || res FAIL "no-password option did not write both settings ($(vm 'cat ~/.config/kscreenlockerrc' | tr '\n' ' '))"
    click "Use this computer without a password" >/dev/null 2>&1; sleep 5
    vm "cat ~/.config/kscreenlockerrc" | grep -q -i "Autolock=false" && res FAIL "lock screen stays off after turning the option off" || res PASS "option off: lock screen settings restored"
    # password change through passwd
    open_page "kcm_${OWN}_users"; sleep 6
    press "Change Password…"; sleep 3
    # the dialog's fields are not exposed by name: the first one has the focus, Tab moves on
    typetext "${pw}"; "${DEVVM}" key tab >/dev/null; typetext "${new}"; "${DEVVM}" key tab >/dev/null; typetext "${new}"
    shot password-dialog
    press "Change Password" >/dev/null 2>&1; sleep 8; shot password-result; snap password-result
    names > "${OUT}/names-password.txt" 2>&1
    has "Your password was changed." "${OUT}/names-password.txt" && res PASS "page reports the password was changed" || res FAIL "no success message after the password change"
    vm "echo '${new}' | sudo -S -k -v" >/dev/null 2>&1 && res PASS "the new password works for sudo (passwd changed)" || res FAIL "the new password is not the system password"
    # login screen with the avatar
    vm "sudo systemctl restart sddm" >/dev/null 2>&1; sleep 10; shot login-screen-avatar
    vm "sudo rm -f /etc/sddm.conf.d/zz-${OWN}-autologin.conf; sudo systemctl restart sddm" >/dev/null 2>&1; sleep 12; shot login-screen-avatar-2
}

wheel() { # wheel NOTCHES: real wheel events over the pointer
    local i
    for ((i = 0; i < $1; i++)); do
        python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${WORK}/vm/qmp.sock" input-send-event '{"events": [{"type": "btn", "data": {"down": true, "button": "wheel-down"}}]}' >/dev/null
        python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${WORK}/vm/qmp.sock" input-send-event '{"events": [{"type": "btn", "data": {"down": false, "button": "wheel-down"}}]}' >/dev/null
        sleep 0.25
    done
}
ksd() { session "kscreen-doctor -o" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
item_displays() {
    open_page "kcm_${OWN}_displays"; sleep 14
    shot displays-dark; names > "${OUT}/names-page.txt" 2>&1
    for n in "Arrange displays" "Resolution" "Refresh rate" "Scale" "Orientation" "Brightness" "Night Light"; do
        has "${n}" "${OUT}/names-page.txt" && res PASS "page shows: ${n}" || res FAIL "page lacks: ${n}"
    done
    ksd > "${OUT}/ksd-before.txt"
    local outputs; outputs="$(grep -c '^Output:' "${OUT}/ksd-before.txt")"
    echo "outputs: ${outputs}" >> "${OUT}/result.txt"
    # scale 125% with a real click
    click "125%" || res FAIL "no 125% control"
    sleep 6; shot scale-125; ksd > "${OUT}/ksd-125.txt"
    grep -q "Scale: 1.25" "${OUT}/ksd-125.txt" && res PASS "scale 125% applied (kscreen-doctor)" || res FAIL "scale not 1.25 ($(grep -m1 Scale "${OUT}/ksd-125.txt"))"
    names > "${OUT}/names-after-scale.txt" 2>&1
    grep -qi -E "keep|revert" "${OUT}/names-after-scale.txt" && { shot confirm-dialog; res PASS "confirm-or-revert shown after the change (see confirm-dialog.png)"; press "Keep" >/dev/null 2>&1; }
    click "100%" || true; sleep 6
    ksd | grep -q "Scale: 1.0\?0\?$\|Scale: 1$" && res PASS "scale back to 100%" || res FAIL "scale not back to 100% ($(ksd | grep -m1 Scale))"
    # night light
    press_any "Night Light" >/dev/null 2>&1; sleep 4; shot night-light-on
    vm "kreadconfig6 --file kwinrc --group NightColor --key Active" | grep -q true && res PASS "Night Light switch writes Active=true" || res FAIL "Night Light not active in kwinrc"
    press_any "Night Light" >/dev/null 2>&1; sleep 3
    # orientation: open the list and pick the next entry by keyboard
    click "Orientation" ; sleep 2; shot orientation-open
    "${DEVVM}" key down >/dev/null; "${DEVVM}" key ret >/dev/null; sleep 6; shot orientation-changed
    ksd > "${OUT}/ksd-rot.txt"
    grep -q -i "Rotation: 1$\|Rotation: normal" "${OUT}/ksd-rot.txt" && res FAIL "orientation did not change ($(grep -m1 Rotation "${OUT}/ksd-rot.txt"))" || res PASS "orientation changed ($(grep -m1 -i Rotation "${OUT}/ksd-rot.txt"))"
    names > "${OUT}/names-after-rot.txt" 2>&1; press "Keep" >/dev/null 2>&1
    session "kscreen-doctor output.1.rotation.normal" >/dev/null 2>&1; sleep 4
    # resolution
    click "Resolution"; sleep 2; shot resolution-open
    "${DEVVM}" key down >/dev/null; "${DEVVM}" key ret >/dev/null; sleep 6; shot resolution-changed
    ksd > "${OUT}/ksd-res.txt"
    cmp -s <(grep -m1 -o 'Geometry: [0-9,]*' "${OUT}/ksd-before.txt") <(grep -m1 -o 'Geometry: [0-9,]*' "${OUT}/ksd-res.txt") && res FAIL "resolution did not change" || res PASS "resolution changed ($(grep -m1 -o 'Modes:.*' "${OUT}/ksd-res.txt" | head -c 80))"
    press "Keep" >/dev/null 2>&1
    # refresh rate list
    click "Refresh rate"; sleep 2; shot refresh-open; "${DEVVM}" key esc >/dev/null
    # arrangement with two displays
    if (( outputs >= 2 )); then
        names > "${OUT}/names-two.txt" 2>&1; shot two-displays
        grep -c "Virtual-" "${OUT}/names-two.txt" | grep -q "^[2-9]" && res PASS "two displays listed" || res FAIL "second display not listed on the page"
        ksd | grep -o 'Geometry: [0-9,]*' > "${OUT}/geom-before.txt"
        click "$(grep -m1 -o 'Virtual-1[^	]*' "${OUT}/names-two.txt" | head -n1)" >/dev/null 2>&1
        "${DEVVM}" key right >/dev/null; sleep 4; shot arranged
        ksd | grep -o 'Geometry: [0-9,]*' > "${OUT}/geom-after.txt"
        cmp -s "${OUT}/geom-before.txt" "${OUT}/geom-after.txt" && res FAIL "arrow key did not move a display" || res PASS "arrangement changed with the keyboard"
    else
        res FAIL "only one output in this VM: the arrangement was not exercised (test setup)"
    fi
}

# Shell popups at the current resolution and scale, light and dark.
item_popups() {
    local scale="${NIGHT_SCALE:-1}" theme n mode="${NIGHT_MODE:-${DEVVM_RESOLUTION:-1920x1080}}"
    # The guest keeps the mode it knew for the output: set it explicitly.
    session "kscreen-doctor output.Virtual-1.mode.${mode}@60 output.Virtual-1.scale.${scale}" > "${OUT}/kscreen-set.txt" 2>&1
    sleep 10
    ksd > "${OUT}/screen.txt"
    shot screen-size
    python3 -I -c 'import sys,struct;d=open(sys.argv[1],"rb").read(24);print("%dx%d"%struct.unpack(">II",d[16:24]))' "${OUT}/screen-size.png" > "${OUT}/png-size.txt"
    echo "wanted ${mode} scale ${scale}; screenshot $(cat "${OUT}/png-size.txt"); $(grep -m1 -o 'Scale: [0-9.]*' "${OUT}/screen.txt"); $(grep -m1 -o '[0-9]*x[0-9]*@[0-9.]*\*' "${OUT}/screen.txt")" >> "${OUT}/result.txt"
    [[ "$(cat "${OUT}/png-size.txt")" == "${mode}" ]] && res PASS "display is ${mode}" || res FAIL "display is $(cat "${OUT}/png-size.txt"), not ${mode} (test setup: the mode could not be set)"
    for theme in dark light; do
        session "plasma-apply-colorscheme ${DISTRO_NAME}$([[ ${theme} == dark ]] && echo Dark || echo Light) >/dev/null 2>&1"; sleep 5
        session "python3 -I /tmp/ui-test/extents.py '*'" > "${OUT}/extents-${theme}-bar.txt" 2>&1
        shot "${theme}-desktop"
        # the Island through its global action
        session "busctl --user call org.kde.kglobalaccel /component/${OWN}_shell org.kde.kglobalaccel.Component invokeShortcut s toggle_activity_island" >/dev/null 2>&1
        sleep 3; shot "${theme}-island"
        session "python3 -I /tmp/ui-test/extents.py '*'" > "${OUT}/extents-${theme}-island.txt" 2>&1
        "${DEVVM}" key esc >/dev/null; sleep 1
        for n in "Control Center" "Clipboard" "Notifications" "Calendar" "Application menu"; do
            local slug="${n// /-}" label="${n}"
            if [[ "${n}" == Calendar ]]; then
                label="$(session "python3 -I /tmp/ui-test/extents.py '*'" | awk -F'\t' '$1=="button" && $2 ~ /^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) [0-9]/ {print $2; exit}')"
            fi
            CLICK_REL=0 click "${label}" >/dev/null 2>&1 && { sleep 3; shot "${theme}-${slug}"; session "python3 -I /tmp/ui-test/extents.py '*'" > "${OUT}/extents-${theme}-${slug}.txt" 2>&1; "${DEVVM}" key esc >/dev/null; sleep 1; if python3 -I -c 'import sys;from PIL import Image,ImageChops;a=Image.open(sys.argv[1]).convert("L");b=Image.open(sys.argv[2]).convert("L");d=ImageChops.difference(a,b).point(lambda v:255 if v>24 else 0);sys.exit(0 if sum(1 for v in d.getdata() if v)>3000 else 1)' "${OUT}/${theme}-desktop.png" "${OUT}/${theme}-${slug}.png"; then res PASS "${theme}: ${n} opened (the picture differs from the desktop)"; else res FAIL "${theme}: ${n} clicked but nothing new on the screen"; fi; } || res FAIL "${theme}: no ${n} control found to click (names in extents-${theme}-bar.txt)"
        done
    done
}

item_quicklook() {
    local assets="${NIGHT_QL_ASSETS:-${MAIN_ROOT}/out/n22/quicklook-assets}"
    [[ -d "${assets}" ]] || { res FAIL "no sample files in ${assets} (test setup)"; return; }
    vm "pgrep -x selvara-quickloo; true" >/dev/null
    timeout 1500 "${REPO_ROOT}/tests/vm/test-quicklook.sh" "${assets}" "${OUT}/shots" > "${OUT}/quicklook-run.log" 2>&1
    grep -E '\] (PASS|FAIL)' "${OUT}/quicklook-run.log" | sed 's/^\[[0-9:]*\] //' >> "${OUT}/result.txt"
    grep -q '\] FAIL' "${OUT}/quicklook-run.log" && FAILED=1
    return 0
}

# One-off: a copy of the base whose Welcome is marked finished (the base is
# a first-login system, and the Welcome window would be tiled, covered, etc.).
item_prepbase() {
    local dest="${NIGHT_WORK}/base-rc3"
    rm -rf "${WORK}"; install -d "${WORK}/vm" "${dest}"
    cp --reflink=auto "${BASE}/disk.qcow2" "${BASE}/efivars.fd" "${WORK}/vm/"
    [[ ! -r "${BASE}/known_hosts" ]] || cp "${BASE}/known_hosts" "${WORK}/vm/"
    chmod 644 "${WORK}"/vm/*
    "${DEVVM}" start || die "VM did not start"
    for _ in $(seq 90); do vm true 2>/dev/null && break; sleep 5; done
    wait_session || die "no session"
    sleep 20
    # No saved session (it would bring back Welcome and Settings), What's new seen for the RC.
    session "kwriteconfig6 --file ${OWN}rc --group Welcome --key Finished true; kwriteconfig6 --file ${OWN}rc --group WhatsNew --key LastSeenVersion 0.1.0~beta1+n202611222200; pkill -x ${OWN}-welcome; pkill -f '^/usr/bin/${OWN}-settings'; rm -rf ~/.config/session/* ~/.config/ksmserverrc; mkdir -p ~/.config/autostart; for f in ${OWN}-welcome-autostart ${OWN}-whatsnew-autostart; do printf '[Desktop Entry]\\nType=Application\\nHidden=true\\n' > ~/.config/autostart/\$f.desktop; done; sync"
    sleep 3
    session "kreadconfig6 --file ${OWN}rc --group Welcome --key Finished" | grep -q true || die "flag not written"
    vm "sync; sudo sync"
    "${DEVVM}" stop >/dev/null 2>&1
    mv "${WORK}/vm/disk.qcow2" "${WORK}/vm/efivars.fd" "${dest}/"
    cp "${WORK}/vm/known_hosts" "${dest}/" 2>/dev/null || true
    res PASS "base prepared in ${dest}"
}
item_checkbase() {
    rm -rf "${WORK}"; install -d "${WORK}/vm"
    cp --reflink=auto "${BASE}/disk.qcow2" "${BASE}/efivars.fd" "${WORK}/vm/"
    chmod 644 "${WORK}"/vm/*
    "${DEVVM}" start || die "VM did not start"
    for _ in $(seq 90); do vm true 2>/dev/null && break; sleep 5; done
    wait_session || die "no session"
    sleep 30
    vm 'ls -la ~/.config/selvararc; cat ~/.config/selvararc; pgrep -a selvara-welcome; dpkg-query -W selvara-welcome selvara-base' > "${OUT}/state.txt" 2>&1
    shot desktop
    res PASS "state recorded"
}
if [[ "${ITEM}" == checkbase ]]; then item_checkbase; COMPLETED=1; exit 0; fi
if [[ "${ITEM}" == prepbase ]]; then item_prepbase; COMPLETED=1; exit 0; fi
up
"item_${ITEM}"
COMPLETED=1
