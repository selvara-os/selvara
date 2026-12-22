#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 2, P1 items on a copy of an installed system, driven through the
# session (ADR-0610 to ADR-0612): the macOS scheme's XKB option, the login
# and lock screen picture (default, a shipped wallpaper, the desktop's own
# picture, back to the default), the password store of Chromium-based apps,
# the text of Settings > Software Update in the accessibility tree.
#
# Usage: build/scripts/vm-slot.sh tests/vm/test-nightly2-p1.sh
#   P1_DIR   scratch folder; its vm/ holds disk.qcow2 and efivars.fd (copies
#            of the installed system, never the golden ones)
#   P1_BASE_DEBS  the packages of the night, installed first
#   P1_EXTRA_DEBS  packages the night set lacks (default $P1_DIR/extra)
#   P1_DEBS  folder with the .deb files under test (default: out/packages)
# Logs and screens go to $P1_DIR/log/.
# shellcheck disable=SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${P1_DIR:?P1_DIR: the scratch folder}"
LOG="${DIR}/log"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
PRESS="${REPO_ROOT}/tests/vm/update/press.py"
NAMES="${REPO_ROOT}/tests/vm/update/names.py"
[[ -r "${DIR}/vm/disk.qcow2" ]] || die "no disk in ${DIR}/vm"
install -d "${LOG}"
rm -f "${LOG}"/*

vm() { "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0; $*"; }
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

wait_ssh() {
    for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done
    return 1
}
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 20

# The packages: the nightly set first, then the ones under test.
BASE_DEBS="${P1_BASE_DEBS:-${MAIN_ROOT}/out/packages}"
EXTRA_DEBS="${P1_EXTRA_DEBS:-${DIR}/extra}"
DEBS="${P1_DEBS:-${REPO_ROOT}/out/packages}"
vm "rm -rf /tmp/debs; mkdir /tmp/debs"
for deb in "${BASE_DEBS}"/*/*.deb "${EXTRA_DEBS}"/*.deb "${DEBS}"/*/*.deb; do
    [[ "${deb}" == *dbgsym* ]] && continue
    vm "cat > /tmp/debs/$(basename "${deb}" | sed 's/%3a/:/')" < "${deb}"
done
vm "sudo dpkg -i --force-confnew /tmp/debs/*.deb" > "${LOG}/dpkg.txt" 2>&1 || true
vm "sudo apt-get -y -f install" >> "${LOG}/dpkg.txt" 2>&1 || true
vm "systemctl --user daemon-reload; sudo systemctl daemon-reload" || true
vm "mkdir -p /tmp/ui-test && cat > /tmp/ui-test/press.py" < "${PRESS}"
vm "cat > /tmp/ui-test/names.py" < "${NAMES}"
session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" || true
vm "dpkg-query -W -f='\${Package} \${Version}\n' '${DISTRO_ID}-*'" > "${LOG}/versions.txt"
session "systemctl --user restart ${DISTRO_ID}-shell"
sleep 25
check shell-up vm "pgrep -u ${ISOTEST_USER} -x ${DISTRO_ID}-shell"

# Item 1: the macOS scheme swaps only Left Alt and Left Ctrl.
session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_shortcuts"
sleep 12
shot shortcuts
# A real click on the macOS radio button (the window opens centered): the
# accessibility press action checks the button without the handler.
check mac-press bash -c "'${DEVVM}' pointer 1395 215 && sleep 1 && '${DEVVM}' click"
sleep 3
vm "cat ~/.config/${DISTRO_ID}rc; echo ---; journalctl --user -b --no-pager -n 60 | grep -i 'settings\|kxkb\|scheme' | tail -20" > "${LOG}/mac-debug.txt" 2>&1 || true
session "python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/shortcuts-names.txt" 2>&1 || true
shot shortcuts-after
vm "cat ~/.config/kxkbrc" > "${LOG}/kxkbrc-mac.txt" 2>&1 || true
check mac-option grep -q '^Options=.*ctrl:swap_lalt_lctl\(,\|$\)' "${LOG}/kxkbrc-mac.txt"
check mac-no-super bash -c "! grep -q swap_lalt_lctl_lwin '${LOG}/kxkbrc-mac.txt'"
"${DEVVM}" pointer 1395 306 && sleep 1 && "${DEVVM}" click
sleep 3
vm "cat ~/.config/kxkbrc" > "${LOG}/kxkbrc-linux.txt" 2>&1 || true
check linux-option bash -c "! grep -q swap_lalt '${LOG}/kxkbrc-linux.txt'"
session "pkill -f ${DISTRO_ID}-settings" || true

# Item 2: the login and lock screen picture.
RC="~/.config/${DISTRO_ID}rc"
conf() { vm "cat /usr/share/sddm/themes/${DISTRO_ID}/theme.conf.user 2>/dev/null || cat /usr/share/sddm/themes/${DISTRO_ID}/theme.conf"; }
lock() { vm "kreadconfig6 --file kscreenlockerrc --group Greeter --group LnF --group General --key Background"; }
conf > "${LOG}/sddm-default.txt"; lock > "${LOG}/lock-default.txt"
check default-sddm grep -q "${DISTRO_ID}-rings/contents/greeter_dark/1920x1080.jpg" "${LOG}/sddm-default.txt"
check default-lock grep -q "${DISTRO_ID}-rings/contents/greeter_dark/1920x1080.jpg" "${LOG}/lock-default.txt"
check default-files vm "test -s /usr/share/wallpapers/${DISTRO_ID}-rings/contents/greeter_dark/1920x1080.jpg && test -s /usr/share/wallpapers/${DISTRO_ID}-rings/contents/greeter/1920x1080.jpg"

setchoice() {
    vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Wallpaper --key LoginBackground '$1'"
    # The shell watches the file over D-Bus.
    session "dbus-send --session /KConfigWatcher org.kde.kconfig.notify.ConfigChanged 'dict:string:array:string:Wallpaper' 2>/dev/null" || true
    session "systemctl --user restart ${DISTRO_ID}-shell"
    sleep 25
}
setchoice "/usr/share/wallpapers/${DISTRO_ID}-aurora"
conf > "${LOG}/sddm-aurora.txt"; lock > "${LOG}/lock-aurora.txt"
check shipped-sddm grep -q "${DISTRO_ID}-aurora/contents/greeter_dark/1920x1080.jpg" "${LOG}/sddm-aurora.txt"
check shipped-lock grep -q "${DISTRO_ID}-aurora/contents/greeter_dark/1920x1080.jpg" "${LOG}/lock-aurora.txt"
setchoice desktop
conf > "${LOG}/sddm-desktop.txt"; lock > "${LOG}/lock-desktop.txt"
vm "ls -l /var/lib/${DISTRO_ID}/greeter/; file /var/lib/${DISTRO_ID}/greeter/background.jpg 2>/dev/null || python3 -c \"print(open('/var/lib/${DISTRO_ID}/greeter/background.jpg','rb').read(3).hex())\"" > "${LOG}/greeter-file.txt" 2>&1 || true
check desktop-sddm grep -q "${DISTRO_ID}-rings/contents/greeter\(_dark\)\?/1920x1080.jpg\|/var/lib/${DISTRO_ID}/greeter/background.jpg" "${LOG}/sddm-desktop.txt"
check desktop-lock grep -q "greeter" "${LOG}/lock-desktop.txt"
# A photo as the desktop picture: made 1920x1080 in the cache and copied
# by the helper.
vm "cp /usr/share/wallpapers/${DISTRO_ID}-aurora/contents/images/3840x2160.jpg ~/photo.jpg && kwriteconfig6 --file ${DISTRO_ID}rc --group Wallpaper --key Image /home/${ISOTEST_USER}/photo.jpg"
setchoice desktop
sleep 10
conf > "${LOG}/sddm-photo.txt"; lock > "${LOG}/lock-photo.txt"
vm "ls -l /var/lib/${DISTRO_ID}/greeter/; python3 -c \"print(open('/var/lib/${DISTRO_ID}/greeter/background.jpg','rb').read(3).hex())\"; ls -l ~/.cache/*/login-backdrop.jpg" > "${LOG}/greeter-file.txt" 2>&1 || true
check photo-sddm grep -q "/var/lib/${DISTRO_ID}/greeter/background.jpg" "${LOG}/sddm-photo.txt"
check photo-file grep -q "ffd8ff" "${LOG}/greeter-file.txt"
vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Wallpaper --key Image --delete" || true
setchoice ""
vm "kwriteconfig6 --file ${DISTRO_ID}rc --group Wallpaper --key LoginBackground --delete" || true
session "systemctl --user restart ${DISTRO_ID}-shell"
sleep 20
conf > "${LOG}/sddm-reset.txt"
check reset-sddm grep -q "${DISTRO_ID}-rings/contents/greeter_dark/1920x1080.jpg" "${LOG}/sddm-reset.txt"
check reset-no-user vm "test ! -e /usr/share/sddm/themes/${DISTRO_ID}/theme.conf.user"
# The page itself.
session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_wallpaper"
sleep 12
session "NAMES_ALL=1 python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/wallpaper-names.txt" 2>&1 || true
shot wallpaper-page
check login-group grep -q "Login and lock screen" "${LOG}/wallpaper-names.txt"
session "pkill -f ${DISTRO_ID}-settings" || true

# Item 3: the wallet after an automatic login.
vm "busctl --user call org.kde.kwalletd6 /modules/kwalletd6 org.kde.KWallet isOpen s kdewallet" > "${LOG}/wallet-isopen.txt" 2>&1 || true
session "systemctl --user start ${DISTRO_ID}-password-store.service"
sleep 12
vm "ls -l \$XDG_RUNTIME_DIR/${DISTRO_ID}/ 2>/dev/null; ls -l /run/user/\$(id -u)/${DISTRO_ID}/" > "${LOG}/marker.txt" 2>&1 || true
check wallet-marker vm "test -e /run/user/\$(id -u)/${DISTRO_ID}/wallet-locked"
check chromium-flag vm "XDG_RUNTIME_DIR=/run/user/\$(id -u) sh -c '. /etc/chromium.d/${DISTRO_ID}-password-store; echo \$CHROMIUM_FLAGS' | grep -q -- --password-store=basic"
vm "systemctl --user status ${DISTRO_ID}-password-store.service --no-pager" > "${LOG}/password-store-unit.txt" 2>&1 || true

# Item 4: Settings > Software Update exposes its sentences, and the channel.
session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
sleep 15
session "NAMES_ALL=1 python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/updates-names.txt" 2>&1 || true
shot updates-page
check updates-text grep -qi "up to date\|ready to install\|Looking for updates\|Checking for updates" "${LOG}/updates-names.txt"
session "pkill -f ${DISTRO_ID}-settings" || true
vm "ls -l /etc/apt/sources.list.d/" > "${LOG}/sources-before.txt" 2>&1 || true
vm "sudo selvara-nightly enable >/dev/null; sudo sed -i 's#^URIs: .*#URIs: http://10.0.2.2:9/#' /etc/apt/sources.list.d/${DISTRO_ID}-nightly.sources; grep -q '^Enabled' /etc/apt/sources.list.d/${DISTRO_ID}.sources || echo 'Enabled: no' | sudo tee -a /etc/apt/sources.list.d/${DISTRO_ID}.sources >/dev/null; ls -l /etc/apt/sources.list.d/; grep -H '^URIs\\|^Suites\\|^Enabled' /etc/apt/sources.list.d/${DISTRO_ID}*.sources" > "${LOG}/nightly-enable.txt" 2>&1 || true
vm "/usr/libexec/${DISTRO_ID}/channel list" > "${LOG}/channel-list.txt" 2>&1 || true
session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${DISTRO_ID}_updates"
sleep 15
session "NAMES_ALL=1 python3 -I /tmp/ui-test/names.py '*'" > "${LOG}/channel-names.txt" 2>&1 || true
shot channel-page
check channel-nightly grep -q "^label.Nightly$" "${LOG}/channel-names.txt"
vm "sudo selvara-nightly disable" > /dev/null 2>&1 || true

# Item 6: the initramfs compression.
vm "sudo update-initramfs -u 2>&1 | tail -5" > "${LOG}/initramfs.txt" 2>&1 || true
check no-zstd-warning bash -c "! grep -q 'No zstd' '${LOG}/initramfs.txt'"

finish
