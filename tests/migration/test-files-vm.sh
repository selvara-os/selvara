#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Migration Assistant, the file import, end to end in a VM: a fake Ubuntu
# (tests/migration/fake_system.py with FAKE_FILES=1, attached as an extra disk) is
# imported with REAL mouse clicks on the tick boxes (the older test drives the
# tree through the accessibility interface, which never touched the box itself).
#
# Checks: nothing is chosen at first; one mouse click on a box chooses the folder and
# the summary under the list says so (and says "Nothing is chosen" again after
# Clear, with the box unticked again); a chosen folder with one folder unticked and one
# file of another folder arrive byte for byte (sha256 against the source) and what was
# not chosen does not; the summary before the start counts the same two things; a file and
# a folder that cannot be read are named in the result, not skipped silently; a full
# disk in the middle of a copy stops it and the result says so in plain words; a disk that
# is already too full for the choice says so before anything is copied.
#
# Usage (one VM slot):
#   MF_DIR=/scratch MF_BASE=/base build/scripts/vm-slot.sh tests/migration/test-files-vm.sh
# MF_BASE holds disk.qcow2 and efivars.fd; MF_DEBS (optional) a folder with the selvara-migration .deb to
# install first (without it the installed version is tested); MF_SHOTS (optional) a folder for pictures.
# Result: MF_DIR/log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2015,SC2317
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${MF_DIR:?MF_DIR: the scratch folder}"
BASE_DIR="${MF_BASE:?MF_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${MF_DEBS:-}"
LOG="${DIR}/log"
SHOTS="${MF_SHOTS:-${LOG}/shots}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${DIR}/disks" "${LOG}" "${SHOTS}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
FAKE_FILES=1 python3 -I "${HERE}/fake_system.py" "${DIR}/disks" > "${LOG}/fake-system.log" 2>&1 || die "fake systems not built, see ${LOG}/fake-system.log"
export DEVVM_EXTRA_DISKS="${DIR}/disks/ubuntu.img ${DIR}/disks/fedora.img"
START="$(date +%s)"

vm() { timeout "${VM_TIMEOUT:-900}" "${DEVVM}" ssh "$@"; }
session() { vm "export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus; $*"; }
gui() { session "python3 -W ignore /tmp/guest.py $*"; }
shot() { sleep 1; "${DEVVM}" screenshot "${SHOTS}/$1.png" >/dev/null 2>&1 || true; }

results=()
check() { # check NAME COMMAND...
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
    rm -f "${DIR}/vm/disk.qcow2" "${DIR}"/disks/*.img
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT

# Takes the free room of the VM's home disk down to LEAVE bytes; asks again until the disk really reports it
# (a big fallocate is sometimes not reflected at once).
fill_disk() {
    vm "for i in 1 2 3 4 5; do avail=\$(df --output=avail -B1 ~ | tail -1); sudo fallocate -l \$((avail - $1)) /var/tmp/filler\$i; sync; sleep 2; now=\$(df --output=avail -B1 ~ | tail -1); [ \$now -lt \$(($1 + 20000000)) ] && break; done; echo free now \$now"
}
wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() { for _ in $(seq 60); do vm "pgrep -u ${ISOTEST_USER} -x selvara-shell" >/dev/null 2>&1 && return 0; sleep 5; done; return 1; }
texts_have() { gui texts | grep -q -- "$1"; }
wait_text() { gui wait "'$1'" "${2:-30}" 2>/dev/null; }

# A real click on the tick box of a row: the position comes from the accessibility tree (inside the
# window), the window itself sits in the same place every time (800 x 700 pixels, centred on the
# 1920 x 1080 screen, below the title bar and the top bar).
WIN_X=560
WIN_Y=175
BOX_X=44
click_box() { # click_box ROW_PREFIX
    local x y h
    read -r x y _ h < <(gui where "'$1'" 2>/dev/null) || return 1
    "${DEVVM}" pointer $((WIN_X + x + BOX_X)) $((WIN_Y + y + h / 2)) >/dev/null
    sleep 0.4
    "${DEVVM}" click >/dev/null
    sleep 1.5
}

"${DEVVM}" start
check boot wait_ssh
check session wait_session
sleep 15
if [[ -n "${DEBS}" ]] && compgen -G "${DEBS}/selvara-migration_*.deb" >/dev/null; then
    # shellcheck disable=SC2046
    check install-migration "${DEVVM}" install $(ls "${DEBS}"/selvara-migration_*.deb)
fi
vm "dpkg-query -W selvara-migration" | tee "${LOG}/version.txt"
vm 'cat > /tmp/guest.py' < "${HERE}/guest.py"
vm 'sudo tee /etc/polkit-1/rules.d/49-test-migration.rules >/dev/null' <<'RULES'
polkit.addRule(function(action, subject) {
    if (subject.user == "tester" && (action.id.indexOf("org.freedesktop.udisks2.filesystem-mount") == 0
        || action.id == "org.selvara.migration.read-wifi"
        || action.id == "org.freedesktop.packagekit.package-install")) {
        return polkit.Result.YES;
    }
});
RULES
vm 'sudo systemctl restart polkit; pkill -u tester -f /usr/bin/selvara-settings; rm -rf ~/Documents/Imported* ~/Pictures/Imported*; sudo rm -f /var/tmp/filler*; true'

session 'systemd-run --user --quiet --unit=mig-test --collect selvara-migration'
gui enable
gui press "'Look for Other Systems'"
wait_text 'Choose a system' 60 || echo "no systems"
gui press "'Choose Ubuntu 24.04.1 LTS'"
wait_text 'What do you want' 60
sleep 2
shot 01-options-empty

check nothing-chosen-first wait_text 'Nothing is chosen' 20

# The tick box, by mouse.
click_box 'Documents, folder'
check mouse-click-chooses-folder wait_text 'Chosen:' 60
row_is() { [[ "$(gui state "'Documents, folder'")" == "$1" ]]; }
check row-follows-box row_is checked
shot 02-documents-ticked
gui press Clear
check clear-unticks-the-row row_is unchecked
check clear-says-nothing-chosen wait_text 'Nothing is chosen' 20
shot 03-cleared
click_box 'Documents, folder'
check mouse-click-chooses-again wait_text 'Chosen:' 60

# The detail of the choice: no big tree, not "escludere"; one picture only.
gui press "'Open Documents'"
wait_text 'storico, folder' 30
gui row "'storico, folder'"
gui press "'Open verifica'"
wait_text 'escludere, folder' 30
gui row "'escludere, folder'"
gui press "'Close Documents'"
gui press "'Open Pictures'"
wait_text 'foto.png, file' 30
gui row "'foto.png, file'"
gui wait "'Chosen:'" 60
shot 04-chosen-detail
gui untick-others
gui press Continue
check summary-page wait_text 'Ready to start' 30
check summary-counts-the-choice texts_have 'Copy 2 selected files and folders'

shot 05-summary
start_is_on() { [[ "$(gui enabled Start 2>/dev/null)" == enabled ]]; }
check start-is-enabled start_is_on
gui press Start
sleep 1
shot 06-working
check import-ends wait_text 'All done' 180
shot 07-done
gui texts | cut -f2 | sed 's/^/    /' > "${LOG}/result-page.txt"
S=/media/tester/ubuntu-root/home/anna
same() { # same SOURCE_UNDER_HOME COPY_UNDER_HOME (globs allowed in the second)
    local a b
    a="$(vm "sha256sum < '${S}/$1'" | cut -d' ' -f1)"
    b="$(vm "sha256sum < ${2}" | cut -d' ' -f1)"
    [[ -n "${a}" && "${a}" == "${b}" ]]
}
for f in tenere/dati.bin tenere/sotto/b.bin ticchettio.bin; do
    check "arrives-$(basename "${f}")" same "Documenti/verifica/${f}" "\$HOME/Documents/Imported*/verifica/${f}"
done
check arrives-other-folder same Immagini/foto.png '$HOME/Pictures/Imported*/foto.png'
check unticked-folder-absent vm '! test -e ~/Documents/Imported*/verifica/escludere && ! test -e ~/Documents/Imported*/storico'
check unticked-picture-folder-absent vm '! test -e ~/Pictures/Imported*/vacanze && test -z "$(ls ~/Music | grep Imported)"'
check unreadable-file-named grep -q 'bloccato.bin' "${LOG}/result-page.txt"
check unreadable-folder-named grep -q 'chiusa' "${LOG}/result-page.txt"
check unreadable-in-plain-words grep -q 'could not be read and' "${LOG}/result-page.txt"
check readable-files-still-arrive vm 'test -s ~/Documents/Imported*/lettera.txt && test -s ~/Documents/Imported*/progetti/tesi.odt'

# A disk that fills up in the middle of the copy: all of Documents has a 40 MB file under four names (hard links:
# counted once in the size, written four times), and the disk has room for the size said and not for the copy.
gui press "'Bring More'"
wait_text 'Choose a system' 30
gui press "'Choose Ubuntu 24.04.1 LTS'"
wait_text 'What do you want' 60
sleep 2
fill_disk 125000000
sleep 1
click_box 'Documents, folder'
wait_text 'Chosen:' 60
sleep 2
gui untick-others
gui press Continue
wait_text 'Ready to start' 30
shot 08-summary-big
gui press Start
shot 08b-working-big
check full-disk-import-ends wait_text 'All done' 300
shot 09-done-full
gui texts | cut -f2 | sed 's/^/    /' > "${LOG}/result-full.txt"
check full-disk-says-so grep -q 'became full' "${LOG}/result-full.txt"
check full-disk-says-rest-not-copied grep -q 'rest of your files were not copied' "${LOG}/result-full.txt"
# The disk gives the room back a little after the files are removed.
vm 'sudo rm -f /var/tmp/filler*; sync; sleep 15; df -h ~ | tail -1'

# A disk too full for the choice, found before anything is copied.
gui press "'Bring More'"
wait_text 'Choose a system' 30
gui press "'Choose Ubuntu 24.04.1 LTS'"
wait_text 'What do you want' 60
sleep 2
fill_disk 20000000
sleep 1
click_box 'Documents, folder'
wait_text 'Chosen:' 60
sleep 2
check too-full-says-so wait_text 'not enough free space' 60
continue_is_off() { [[ "$(gui enabled Continue 2>/dev/null)" == disabled ]]; }
check too-full-blocks-continue continue_is_off
shot 10-too-full
vm 'sudo rm -f /var/tmp/filler*; sync; sleep 10; true'

# The same page and the same import in Italian: the sentences under the list, the summary, the result.
if [[ "${MF_ITALIAN:-1}" != 0 ]]; then
    session 'systemctl --user stop mig-test; sudo umount /media/tester/* 2>/dev/null; true'
    sleep 3
    session 'systemd-run --user --quiet --unit=mig-it --collect --setenv=LANGUAGE=it --setenv=LANG=it_IT.UTF-8 selvara-migration'
    gui enable
    gui press "'Cerca altri sistemi'"
    wait_text 'Scegli un sistema' 60
    gui press "'Scegli Ubuntu 24.04.1 LTS'"
    wait_text 'Cosa vuoi portare' 60
    sleep 2
    check it-nothing-chosen wait_text 'Non è scelto nulla' 20
    shot it-01-options
    click_box 'Documenti, '
    check it-mouse-click-chooses wait_text 'Scelti:' 60
    shot it-02-chosen
    sleep 2
    gui untick-others
    gui press Continua
    check it-summary-page wait_text 'Pronto a iniziare' 30
    check it-summary-counts-the-choice texts_have 'Copia 1 '
    shot it-03-summary
    gui press Avvia
    shot it-04-working
    check it-import-ends wait_text 'Fatto' 240
    shot it-05-done
    gui texts | cut -f2 | sed 's/^/    /' > "${LOG}/result-it.txt"
    check it-unreadable-named grep -q 'bloccato.bin' "${LOG}/result-it.txt"
    check it-unreadable-in-italian grep -q 'non si sono potuti leggere' "${LOG}/result-it.txt"
fi
session 'systemctl --user stop mig-test mig-it; sudo umount /media/tester/* 2>/dev/null; true'
finish
