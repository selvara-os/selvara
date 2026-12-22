#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Migration Assistant, end to end in the test VM: the fake systems of
# fake_system.py are attached as extra disks (DEVVM_EXTRA_DISKS) to a VM that
# runs the installed packages, and the app is driven through AT-SPI.
#
# Usage: test-vm.sh [happy|broken]
# Needs the VM running (DEVVM_SLOT, DEVVM_INSTANCE, DEVVM_VM_DIR set as for
# build/devvm/devvm.sh) and tests/migration/guest.py. The VM gets a polkit
# rule that lets the test user mount the extra disks, read the Wi-Fi folder
# and install apps without typing a password (the password prompt itself is
# the system's).
#   happy   everything ticked: every check must pass
#   broken  LibreWolf is open (its profile is locked): the import must say
#           so and write nothing there, so the checks that expect the
#           passwords in LibreWolf's profile FAIL: that is the point.
# The commands for the VM are single-quoted on purpose; the pass or fail lines are not if-then-else.
# shellcheck disable=SC2016,SC2015
set -uo pipefail
case_name="${1:-happy}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
devvm="${here}/../../build/devvm/devvm.sh"
failures=0

vm() { "${devvm}" ssh "$@"; }
gui() { vm "export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus; python3 /tmp/guest.py $*"; }
# Pictures for the grid: SHOTS=DIR saves one per call, dark and light.
shot() { [[ -n "${SHOTS:-}" ]] || return 0; mkdir -p "${SHOTS}"; sleep 1; "${devvm}" screenshot "${SHOTS}/$1.png" >/dev/null 2>&1; }
scheme() { vm "export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus; plasma-apply-colorscheme SelvaraOS$1 >/dev/null 2>&1"; sleep 3; }
shot_both() { shot "$1-dark"; scheme Light; shot "$1-light"; scheme Dark; }
check() { # check DESCRIPTION COMMAND... (run in the VM)
    local description="$1"; shift
    if vm "$@" >/dev/null 2>&1; then
        echo "PASS  ${description}"
    else
        echo "FAIL  ${description}"
        failures=$((failures + 1))
    fi
}

vm 'cat > /tmp/guest.py' < "${here}/guest.py"
vm 'sudo tee /etc/polkit-1/rules.d/49-test-migration.rules >/dev/null' <<'RULES'
polkit.addRule(function(action, subject) {
    if (subject.user == "tester" && (action.id.indexOf("org.freedesktop.udisks2.filesystem-mount") == 0
        || action.id == "org.selvara.migration.read-wifi"
        || action.id == "org.freedesktop.packagekit.package-install")) {
        return polkit.Result.YES;
    }
});
RULES
vm 'sudo systemctl restart polkit'

# A clean start.
vm 'export XDG_RUNTIME_DIR=/run/user/1000; systemctl --user stop mig-test 2>/dev/null
    rm -rf ~/Documents/Imported* ~/Pictures/Imported* ~/Music/Imported* ~/Desktop/Imported* ~/Downloads/Imported* ~/.var/app/io.gitlab.librewolf-community
    sudo nmcli connection delete "Casa Rossi" "Bar Centrale" >/dev/null 2>&1
    sudo flatpak uninstall --system -y --noninteractive org.gnome.Chess >/dev/null 2>&1
    sudo apt-get remove -y gimp >/dev/null 2>&1
    sudo umount /media/tester/* 2>/dev/null; true'
if [[ "${case_name}" == broken ]]; then
    # LibreWolf's profile with the link a running Firefox keeps.
    vm 'B=~/.var/app/io.gitlab.librewolf-community/.librewolf; mkdir -p $B/open.default
        printf "[Profile0]\nName=default\nIsRelative=1\nPath=open.default\nDefault=1\n" > $B/profiles.ini
        ln -s host:+1234 $B/open.default/lock'
fi

vm 'export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
    systemd-run --user --quiet --unit=mig-test --collect selvara-migration'
gui enable
gui press "'Look for Other Systems'"
gui wait "'Choose a system'" 60 && echo "PASS  both systems were found (Ubuntu on ext4, Fedora on Btrfs subvolumes)" || { echo "FAIL  no systems"; failures=$((failures + 1)); }
gui texts | grep -q "Fedora Linux 41" || { echo "FAIL  the Btrfs system was not listed"; failures=$((failures + 1)); }
gui press "'Choose Ubuntu 24.04.1 LTS'"
gui wait "'What do you want'" 60
# Nothing is chosen by default.
gui wait "'Nothing is chosen'" 20 && echo "PASS  nothing is chosen by default" || { echo "FAIL  files are chosen by default"; failures=$((failures + 1)); }
# Not enough room: the free space is cut to about 20 MB, the whole Documents folder is
# chosen, the message appears and Continue is refused; then the room is given back.
vm 'avail=$(df --output=avail -B1 ~ | tail -1); sudo fallocate -l $((avail - 20000000)) /var/tmp/filler'
gui row "'Documents, folder'"
vm 'stat -f -c "diag: %T bavail=%a bsize=%S" ~ /; df -B1 --output=target,avail ~ /' | sed 's/^/    /'
gui wait "'not enough free space'" 120 && echo "PASS  the message says it does not fit" || { echo "FAIL  no does-not-fit message"; failures=$((failures + 1)); }
[[ "$(gui enabled Continue 2>/dev/null)" == disabled ]] && echo "PASS  Continue is disabled when it does not fit" || { echo "FAIL  Continue stays enabled"; failures=$((failures + 1)); }
gui texts | grep -i -E "chosen|free" | sed 's/^/    diag: /'
shot_both nofit
vm 'sudo rm -f /var/tmp/filler'
gui row "'Documents, folder'"
gui wait "'Nothing is chosen'" 20
# The whole Documents folder (20,000 files in a nested tree, a link loop and a snapshot folder).
gui row "'Documents, folder'"
gui wait "'Chosen:'" 120 && echo "PASS  the chosen size is added up while the window stays usable" || { echo "FAIL  no total"; failures=$((failures + 1)); }
gui press "'Open Documents'"
gui wait "'storico, folder'" 30 && echo "PASS  a folder opens on request" || { echo "FAIL  Documents did not open"; failures=$((failures + 1)); }
# Order by size: the big folder comes before the small one (its size arrives in the
# background), by name it is the other way round.
gui press Size
ordered=0
for _ in $(seq 40); do
    [[ "$(gui index "'storico, folder'")" -lt "$(gui index "'progetti, folder'")" ]] 2>/dev/null && { ordered=1; break; }
    sleep 2
done
(( ordered )) && echo "PASS  ordered by size" || { echo "FAIL  size order"; failures=$((failures + 1)); }
shot_both tree-size-order
gui press Name
sleep 2
[[ "$(gui index "'storico, folder'")" -gt "$(gui index "'progetti, folder'")" ]] && echo "PASS  ordered by name" || { echo "FAIL  name order"; failures=$((failures + 1)); }
gui press "'Open storico'"
gui wait "'d002, folder'" 60
gui row "'d002, folder'"
gui press "'Close storico'"
gui press "'Close Documents'"
gui press "'Open Pictures'"
gui wait "'foto.png, file'" 30
gui row "'foto.png, file'"
gui press "'Close Pictures'"
# A file found by search, in a folder that was never opened.
keys() { for k in "$@"; do "${devvm}" key "$k" >/dev/null 2>&1; sleep 0.3; done; }
gui focus "'Search files and folders'"
keys c a n z o n e
gui wait "'canzone.mp3, file'" 60 && echo "PASS  search finds a file in a folder never opened" || { echo "FAIL  search"; failures=$((failures + 1)); }
gui row "'canzone.mp3, file'"
shot_both search
keys ctrl-a backspace
gui wait "'Desktop, folder'" 20 || { echo "    diag: after clearing the search:"; gui texts | sed 's/^/    diag: /'; }
gui row "'Desktop, folder'"
# One more Wi-Fi, apps and passwords as before (not the big downloads).
gui press Inkscape; gui press "'Google Chrome'"; gui press VLC
gui press Continue
# The start button is refused until the passwords are confirmed.
gui press Start && echo "NOTE  Start pressed without the confirmation" 
gui texts | grep -q "Ready to start" && echo "PASS  Start does nothing until the passwords are confirmed" || { echo "FAIL  Start ran without the confirmation"; failures=$((failures + 1)); }
gui press "'I understand that saved passwords will be copied to this computer.'"
sleep 1
gui press Start
gui wait "'All done'" 600 || { echo "FAIL  the import did not end"; failures=$((failures + 1)); }

echo "--- the result page, as a screen reader sees it"
gui texts | grep -v -E "^(button|frame|heading)" | cut -f2 | sed 's/^/    /'
if [[ "${case_name}" == broken ]]; then
    gui wait "'is open on this computer'" 5 && echo "PASS  the page tells that the browser is open" || { echo "FAIL  the page does not mention the open browser"; failures=$((failures + 1)); }
fi

check "files copied, byte for byte" '[[ "$(python3 -c "print(end=\"Caro Marco,\\n\" * 200)" | sha256sum)" == "$(sha256sum < ~/Documents/Imported*/lettera.txt)" ]]'
check "a file in a sub folder was copied" 'test -s ~/Documents/Imported*/progetti/tesi.odt'
check "the big tree was copied except the folder that was unticked (19,900 files)" '[[ "$(find ~/Documents/Imported*/storico -type f | wc -l)" == 19900 ]] && ! test -e ~/Documents/Imported*/storico/d002'
check "links and the snapshot folder were left out" '! find ~/Documents/Imported* -type l | grep -q . && ! test -e ~/Documents/Imported*/.snapshots'
check "only the ticked file of Pictures was copied" 'test -f ~/Pictures/Imported*/foto.png && ! test -e ~/Pictures/Imported*/vacanze'
check "a file found by search was copied alone" 'test -f ~/Music/Imported*/canzone.mp3 && test -z "$(ls ~/Downloads | grep Imported)"'
check "folder names of the other system (Italian) were followed" 'test -f ~/Desktop/Imported*/nota.txt'
check "Wi-Fi: Casa Rossi has its password" '[[ "$(sudo nmcli -s -g 802-11-wireless-security.psk connection show "Casa Rossi")" == "correct horse battery" ]]'
check "Wi-Fi: the open network was added" 'sudo nmcli connection show "Bar Centrale"'
check "Wi-Fi: the enterprise network was left out" '! sudo nmcli connection show Universita'
check "LibreWolf took the imported profile (installs.ini names it)" 'grep -q import.default-release ~/.var/app/io.gitlab.librewolf-community/.librewolf/installs.ini'
check "passwords file is in LibreWolf's profile" 'test -s ~/.var/app/io.gitlab.librewolf-community/.librewolf/import.default-release/logins.json'
check "passwords file is private to the user" '[[ "$(stat -c %a ~/.var/app/io.gitlab.librewolf-community/.librewolf/import.default-release/key4.db)" == 600 ]]'
check "the extension was copied" 'test -s ~/.var/app/io.gitlab.librewolf-community/.librewolf/import.default-release/extensions/uBlock0@raymondhill.net.xpi'
check "bookmarks of Firefox and Chrome in one file" 'grep -q Debian ~/Documents/Imported*/Bookmarks.html && grep -q Wikipedia ~/Documents/Imported*/Bookmarks.html'
check "the Flathub app was installed" 'flatpak list --app --system | grep -q org.gnome.Chess'
check "the Debian app was installed through PackageKit" 'dpkg -l gimp | grep -q "^ii"'
check "the other disks were opened read-only" '! findmnt -n -o OPTIONS /media/tester/ubuntu-root | grep -qw rw'
check "nothing is left in the private staging folder" '! ls /run/user/1000 | grep -q migration-'
vm 'export XDG_RUNTIME_DIR=/run/user/1000; systemctl --user stop mig-test; sudo umount /media/tester/* 2>/dev/null; true'
echo "failures: ${failures}"
(( failures == 0 ))
