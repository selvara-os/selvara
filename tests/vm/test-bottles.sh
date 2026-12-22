#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Nightly 3 Block 1 item 10: "Get Bottles" in the Windows App dialog installs
# Bottles from Flathub, stays open with progress, and offers "Open with
# Bottles" when it is installed.
#
# A reflink copy of a Nightly 2.2.1 system (the base is never written) gets
# the built selvara-shell (it holds selvara-windows-app). There is no
# internet in the VM, so the test makes its own "Flathub": a Flatpak
# repository with an app com.usebottles.bottles (60 MB of data and a
# `bottles` command that records its arguments), served over HTTP at about
# 4 MB/s on 127.0.0.1:8099 and set as the "flathub" remote of the Flatpak
# installation that has the runtime. The dialog itself is the real one, run
# on a .exe file (in a unit that, like the scope an app gets from its launcher,
# does not kill what the program started), and driven through AT-SPI; its state comes from the
# journal ("bottles: state ...", "bottles: progress ...").
#
# Checks:
#   missing       a clean system: the dialog reports state "missing"
#   install       "Get Bottles" installs it: progress lines, state "installed",
#                 the Flatpak is there; the button is then "Open with Bottles",
#                 pressing it starts Bottles with the file and closes the dialog
#   detect        with Bottles installed the dialog says "installed" at once
#                 and never "installing"
#   cancel        Cancel during the download: state "missing" again, nothing
#                 installed, no folder left
#   escape        the Escape key does the same
#   failure       the server is down: state "failed" with the message, "Try
#                 Again" after the server is back installs it
#   polkit        the install goes through polkit: the default answer is
#                 printed; with a password required the dialog keeps
#                 "installing" (no failure) and Cancel ends it cleanly
#   italian       the Italian button is found by its Italian name
# Screenshots (software GPU) of the installed, failed and Italian states.
#
# Usage (one VM slot, VM_SIZE=small):
#   BT_DIR=/scratch BT_BASE=/base BT_DEBS=/debs VM_SIZE=small build/scripts/vm-slot.sh tests/vm/test-bottles.sh
# BT_DEBS holds the built <id>-shell_*.deb. Result: log/result.txt, exit 1 on a FAIL.
# shellcheck disable=SC2016,SC2317,SC2094
set -uo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="${BT_DIR:?BT_DIR: the scratch folder}"
BASE_DIR="${BT_BASE:?BT_BASE: folder with disk.qcow2 and efivars.fd}"
DEBS="${BT_DEBS:?BT_DEBS: a folder with the built shell package}"
LOG="${DIR}/log"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${DIR}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
APP=com.usebottles.bottles
# the app's own data folder: the Flatpak sandbox has a private /tmp
ARGS="\$HOME/.var/app/${APP}/data/bottles-args"
compgen -G "${DEBS}/${OWN}-shell_*.deb" >/dev/null || die "BT_DEBS: no ${OWN}-shell_*.deb in ${DEBS}"
[[ -r "${BASE_DIR}/disk.qcow2" && -r "${BASE_DIR}/efivars.fd" ]] || die "no base in ${BASE_DIR}"
rm -rf "${DIR}/vm" "${LOG}"
install -d "${DIR}/vm" "${LOG}"
cp --reflink=auto "${BASE_DIR}/disk.qcow2" "${BASE_DIR}/efivars.fd" "${DIR}/vm/"
[[ ! -r "${BASE_DIR}/known_hosts" ]] || cp "${BASE_DIR}/known_hosts" "${DIR}/vm/"
chmod 644 "${DIR}"/vm/*
START="$(date +%s)"

vm() { timeout "${VM_TIMEOUT:-900}" "${DEVVM}" ssh "$@"; }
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
    vm "sudo systemctl poweroff" >/dev/null 2>&1
    for _ in $(seq 40); do "${DEVVM}" status 2>/dev/null | grep -qi running || break; sleep 3; done
    "${DEVVM}" stop >/dev/null 2>&1
    rm -f "${DIR}/vm/disk.qcow2"
    echo "elapsed $(($(date +%s) - START)) s; results in ${LOG}/result.txt"
    [[ "${results[*]}" != *FAIL* ]]
    exit $?
}
trap '"${DEVVM}" stop >/dev/null 2>&1' EXIT

wait_ssh() { for _ in $(seq 90); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_session() {
    for _ in $(seq 60); do
        vm "pgrep -u ${ISOTEST_USER} -x ${OWN}-shell" >/dev/null 2>&1 && return 0
        sleep 3
    done
    return 1
}
# wait_for SECONDS COMMAND...: the command (run in the guest) succeeds
wait_for() {
    local seconds="$1" _
    shift
    for _ in $(seq $((seconds / 2))); do
        vm "$*" >/dev/null 2>&1 && return 0
        sleep 2
    done
    return 1
}

if timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; then
    die "another VM answers on the SSH port of slot ${DEVVM_SLOT:-1}"
fi
"${DEVVM}" start || die "the VM did not start"
check boot wait_ssh
check session-start wait_session
[[ "${results[*]}" != *FAIL* ]] || finish
sleep 15

# --- the guest: the built dialog, a Flathub of its own ---------------------------
cat > "${LOG}/hub.py" <<'PY'
import http.server, socketserver, sys, time
ROOT, PORT, RATE = sys.argv[1], int(sys.argv[2]), 4 * 1024 * 1024
class Handler(http.server.SimpleHTTPRequestHandler):
    def __init__(self, *a, **k):
        super().__init__(*a, directory=ROOT, **k)
    def copyfile(self, source, outputfile):
        while True:
            chunk = source.read(65536)
            if not chunk:
                break
            outputfile.write(chunk)
            time.sleep(65536 / RATE)
    def log_message(self, *a):
        pass
class Server(socketserver.ThreadingMixIn, http.server.HTTPServer):
    daemon_threads = True
    allow_reuse_address = True
Server(("127.0.0.1", PORT), Handler).serve_forever()
PY
cat > "${LOG}/mkrepo.sh" <<'SH'
#!/usr/bin/env bash
# A Flatpak repository with an app com.usebottles.bottles built by hand.
set -euo pipefail
rm -rf /tmp/fakeapp /tmp/fakerepo /tmp/fakegpg /tmp/fake.gpg
# A system installation pulls only from a signed remote, as Flathub is.
install -d -m 700 /tmp/fakegpg
gpg --homedir /tmp/fakegpg --batch --passphrase '' --quick-generate-key fake@example.invalid default default never
gpg --homedir /tmp/fakegpg --export fake@example.invalid > /tmp/fake.gpg
chmod 644 /tmp/fake.gpg
SIGN=(--gpg-sign=fake@example.invalid --gpg-homedir=/tmp/fakegpg)
mkdir -p /tmp/fakeapp/files/bin /tmp/fakeapp/files/share /tmp/fakeapp/export/share/applications
printf '#!/bin/sh\necho "args: $*" >> "${XDG_DATA_HOME}/bottles-args"\n' > /tmp/fakeapp/files/bin/bottles
chmod 755 /tmp/fakeapp/files/bin/bottles
head -c 60000000 /dev/urandom > /tmp/fakeapp/files/share/data.bin
runtime="$1"
printf '[Application]\nname=com.usebottles.bottles\nruntime=%s\nsdk=%s\ncommand=bottles\n' "${runtime}" "${runtime/Platform/Sdk}" > /tmp/fakeapp/metadata
printf '[Desktop Entry]\nType=Application\nName=Bottles\nExec=bottles %%U\nIcon=com.usebottles.bottles\n' > /tmp/fakeapp/export/share/applications/com.usebottles.bottles.desktop
flatpak build-export "${SIGN[@]}" --no-update-summary /tmp/fakerepo /tmp/fakeapp stable
# The runtime the app needs is on the disk already. Its commit goes into the
# fake repository too (as on Flathub), so that the runtime is known to the
# remote, nothing of it is downloaded and it is not updated.
# argv 2: the installation (system or user), argv 3: the remote it came from.
if [[ "$2" == user ]]; then src="${HOME}/.local/share/flatpak/repo"; else src=/var/lib/flatpak/repo; fi
flatpak build-commit-from "${SIGN[@]}" --no-update-summary --src-repo="${src}" --src-ref="$3:runtime/${runtime}" /tmp/fakerepo "runtime/${runtime}"
flatpak build-update-repo "${SIGN[@]}" /tmp/fakerepo
SH
"${DEVVM}" ssh "cat > /tmp/atspi-press.py" < "${HERE}/atspi-press.py"
"${DEVVM}" ssh "cat > /tmp/hub.py" < "${LOG}/hub.py"
"${DEVVM}" ssh "cat > /tmp/mkrepo.sh" < "${LOG}/mkrepo.sh"
press() { # the dialog's tree can lag behind its first frame: try for a while
    local _
    for _ in 1 2 3 4 5 6; do
        session "python3 -I /tmp/atspi-press.py ${OWN}-windows-app '$1'" && return 0
        sleep 3
    done
    session "python3 -I /tmp/atspi-press.py ${OWN}-windows-app --dump" | tail -n 25
    return 1
}
# The dialog on a Windows program, with a unit name per run: its journal is the log.
RUN=0
open_dialog() { # open_dialog [LANGUAGE]
    RUN=$((RUN + 1))
    UNIT="bdlg$RUN"
    local lang="${1:-en}" locale=en_US.UTF-8
    [[ "${lang}" == it ]] && locale=it_IT.UTF-8
    session "printf 'MZ' > /tmp/test.exe; systemd-run --user --quiet --collect --property=KillMode=process --unit=${UNIT} --setenv=LANGUAGE=${lang} --setenv=LANG=${locale} --setenv=LC_MESSAGES=${locale} --setenv=QT_QPA_PLATFORM=wayland ${OWN}-windows-app /tmp/test.exe" || return 1
    # The first start on a cold disk is slow: wait for the first state line.
    wait_for 90 "journalctl --user -u ${UNIT} --no-pager -o cat | grep -q 'bottles: state'" || { echo "the dialog did not report a state"; vm "journalctl --user -u ${UNIT} --no-pager -o cat | tail -n 15"; return 1; }
    sleep 3
}
dlog() { vm "journalctl --user -u ${UNIT} --no-pager -o cat | grep 'bottles:'"; }
close_dialog() { vm "systemctl --user stop ${UNIT} 2>/dev/null; true"; }
hub_start() { session "systemd-run --user --quiet --collect --unit=fakehub python3 /tmp/hub.py /tmp/fakerepo 8099"; sleep 2; }
hub_stop() { vm "systemctl --user stop fakehub; true"; }
installed() { vm "flatpak list --app --columns=application | grep -qx ${APP}"; }
uninstall() { vm "flatpak uninstall -y --noninteractive ${APP} >/dev/null 2>&1; sudo flatpak uninstall -y --noninteractive --system ${APP} >/dev/null 2>&1; true"; }

setup() {
    local deb
    for deb in "${DEBS}/${OWN}-shell_"*.deb; do
        "${DEVVM}" ssh "cat > /tmp/$(basename "${deb}")" < "${deb}"
    done
    # Only the dialog is needed: the package goes in without the session restarting.
    vm "sudo dpkg -i --force-depends /tmp/${OWN}-shell_*.deb" > "${LOG}/install-shell.txt" 2>&1 || { tail -n 8 "${LOG}/install-shell.txt"; return 1; }
    vm "ls -la /usr/bin/${OWN}-windows-app; flatpak --version; flatpak list --columns=installation,ref | head -12"
    vm "sudo busctl --system set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b true" >/dev/null 2>&1
    # Which Flatpak installation has the runtime the fake app needs?
    local runtime installation
    runtime="$(vm "flatpak list --runtime --columns=installation,ref | grep 'org.freedesktop.Platform/x86_64/' | head -n 1")"
    echo "runtime: ${runtime}"
    [[ -n "${runtime}" ]] || { echo "no freedesktop Platform runtime on the disk"; return 1; }
    installation="$(awk '{print $1}' <<< "${runtime}")"
    runtime="$(awk '{print $2}' <<< "${runtime}")"
    vm "$([[ ${installation} == user ]] || echo sudo) bash /tmp/mkrepo.sh ${runtime} ${installation} flathub" > "${LOG}/mkrepo.txt" 2>&1 || { tail -n 8 "${LOG}/mkrepo.txt"; return 1; }
    # The only "flathub" is ours, in the installation that has the runtime.
    # (the remote keeps its name and its refs; only its address changes)
    if [[ "${installation}" == user ]]; then
        vm "flatpak remote-modify --user --gpg-import=/tmp/fake.gpg --gpg-verify --url=http://127.0.0.1:8099 flathub"
    else
        vm "sudo flatpak remote-modify --system --gpg-import=/tmp/fake.gpg --gpg-verify --url=http://127.0.0.1:8099 flathub"
    fi
    echo "installation: ${installation}"
    hub_start
    vm "flatpak remote-ls flathub --columns=application 2>&1 | head -5" | tee "${LOG}/remote-ls.txt"
    grep -q "${APP}" "${LOG}/remote-ls.txt"
}

missing() {
    open_dialog || return 1
    dlog | tee "${LOG}/dlog-missing.txt"
    grep -q "state missing" "${LOG}/dlog-missing.txt" && ! grep -q "state installed" "${LOG}/dlog-missing.txt"
}

install_it() {
    press "Get Bottles, made for Windows apps" || return 1
    wait_for 40 "journalctl --user -u ${UNIT} --no-pager -o cat | grep -q 'bottles: progress'" || { echo "no progress"; dlog; return 1; }
    shot "bottles-progress"
    wait_for 240 "journalctl --user -u ${UNIT} --no-pager -o cat | grep -q 'bottles: state installed'" || { echo "not installed"; dlog; return 1; }
    dlog | tee "${LOG}/dlog-install.txt"
    grep -q "bottles: state installing" "${LOG}/dlog-install.txt" || { echo "no installing state"; return 1; }
    [[ "$(grep -c 'bottles: progress' "${LOG}/dlog-install.txt")" -ge 3 ]] || { echo "fewer than three progress lines"; return 1; }
    installed || { echo "the Flatpak is not installed"; return 1; }
    sleep 3
    shot "bottles-installed"
    vm "rm -f ${ARGS}"
    press "Open with Bottles" || { echo "no Open with Bottles button"; return 1; }
    wait_for 40 "test -s ${ARGS}" || { echo "Bottles was not started"; return 1; }
    vm "cat ${ARGS}" | tee "${LOG}/bottles-args.txt"
    grep -q -- "args: -e /tmp/test.exe" "${LOG}/bottles-args.txt" || { echo "wrong arguments"; return 1; }
    wait_for 20 "! systemctl --user is-active ${UNIT}" || { echo "the dialog is still open"; return 1; }
}

detect() {
    open_dialog || return 1
    dlog | tee "${LOG}/dlog-detect.txt"
    grep -q "state installed" "${LOG}/dlog-detect.txt" && ! grep -q "state installing\|state missing" "${LOG}/dlog-detect.txt"
}

cancel_it() {
    close_dialog
    uninstall
    installed && { echo "could not remove it"; return 1; }
    open_dialog || return 1
    press "Get Bottles, made for Windows apps" || return 1
    wait_for 60 "journalctl --user -u ${UNIT} --no-pager -o cat | grep -q 'bottles: progress [1-9]'" || { echo "no progress"; dlog; return 1; }
    press "Cancel" || return 1
    wait_for 40 "journalctl --user -u ${UNIT} --no-pager -o cat | tail -n 3 | grep -q 'bottles: state missing'" || { echo "not back to missing"; dlog; return 1; }
    dlog | tee "${LOG}/dlog-cancel.txt"
    sleep 5
    installed && { echo "installed after Cancel"; return 1; }
    vm "ls -d /var/lib/flatpak/app/${APP} ~/.local/share/flatpak/app/${APP} 2>&1" | tee "${LOG}/cancel-dirs.txt"
    ! grep -q "^/" <(grep -v "No such file" "${LOG}/cancel-dirs.txt")
}

escape_it() {
    # The dialog is open and idle after the Cancel: start again and press Escape.
    press "Get Bottles, made for Windows apps" || return 1
    wait_for 60 "journalctl --user -u ${UNIT} --no-pager -o cat | tail -n 5 | grep -q 'bottles: progress [1-9]'" || { echo "no progress"; dlog; return 1; }
    "${DEVVM}" key esc >/dev/null 2>&1
    wait_for 40 "journalctl --user -u ${UNIT} --no-pager -o cat | tail -n 3 | grep -q 'bottles: state missing'" || { echo "Escape did not cancel"; dlog; return 1; }
    sleep 3
    ! installed
}

failure_it() {
    hub_stop
    press "Get Bottles, made for Windows apps" || return 1
    wait_for 120 "journalctl --user -u ${UNIT} --no-pager -o cat | grep -q 'bottles: state failed'" || { echo "no failure"; dlog; return 1; }
    dlog | tee "${LOG}/dlog-failure.txt"
    grep -q "state failed.*error: " "${LOG}/dlog-failure.txt" || { echo "no message"; return 1; }
    sleep 2
    shot "bottles-failed"
    hub_start
    press "Try Again" || { echo "no Try Again button"; return 1; }
    wait_for 240 "journalctl --user -u ${UNIT} --no-pager -o cat | tail -n 3 | grep -q 'bottles: state installed'" || { echo "Try Again did not install"; dlog; return 1; }
    installed
}

italian() {
    close_dialog
    uninstall
    open_dialog it || return 1
    sleep 2
    shot "bottles-it"
    press "Ottieni Bottles, fatto per le app Windows" || { echo "no Italian button"; return 1; }
    wait_for 40 "journalctl --user -u ${UNIT} --no-pager -o cat | grep -q 'bottles: progress'" || { echo "no progress"; dlog; return 1; }
    press "Annulla" || { echo "no Italian Cancel"; return 1; }
    sleep 4
    ! installed
}

# The install runs through the system helper (polkit): what the session is
# asked, and that the password dialog of the session's agent shows when the
# policy wants a password (forced here with a rule, since an active session
# may be allowed without one).
polkit_path() {
    close_dialog
    uninstall
    open_dialog || return 1
    local pid action rc
    pid="$(vm "pgrep -u ${ISOTEST_USER} -o -f '^(/usr/bin/)?${OWN}-windows-app( |\$)'")"
    [[ -n "${pid}" ]] || { echo "the dialog is not running"; return 1; }
    for action in org.freedesktop.Flatpak.app-install org.freedesktop.Flatpak.runtime-install; do
        vm "pkcheck --action-id ${action} --process ${pid}; echo rc=\$?" | sed "s/^/${action}: default /" | tee -a "${LOG}/polkit.txt"
    done
    vm "sudo tee /etc/polkit-1/rules.d/49-bt-test.rules >/dev/null" <<RULES
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.freedesktop.Flatpak.") == 0 && subject.user == "${ISOTEST_USER}") {
        return polkit.Result.AUTH_ADMIN;
    }
});
RULES
    vm "sudo systemctl restart polkit"
    sleep 3
    vm "timeout 10 pkcheck --allow-user-interaction --action-id org.freedesktop.Flatpak.app-install --process ${pid}; echo rc=\$?" | sed 's/^/with a password required: /' | tee -a "${LOG}/polkit.txt"
    rc="$(sed -n 's/^with a password required: rc=//p' "${LOG}/polkit.txt")"
    [[ "${rc}" == 124 ]] || { echo "polkit does not wait for a password (exit ${rc})"; return 1; }
    # The dialog itself: the installation starts and waits for the password.
    press "Get Bottles, made for Windows apps" || return 1
    wait_for 40 "journalctl --user -u ${UNIT} --no-pager -o cat | grep -q 'bottles: state installing'" || { echo "not installing"; dlog; return 1; }
    sleep 8
    shot "bottles-password"
    dlog | tee "${LOG}/dlog-polkit.txt"
    ! grep -q "state failed" "${LOG}/dlog-polkit.txt" || { echo "failed instead of waiting for the password"; return 1; }
    press "Cancel" || return 1
    wait_for 40 "journalctl --user -u ${UNIT} --no-pager -o cat | tail -n 3 | grep -q 'bottles: state missing'" || { echo "Cancel did not return to the question"; dlog; return 1; }
    sleep 3
    ! installed
}
polkit_cleanup() { vm "sudo rm -f /etc/polkit-1/rules.d/49-bt-test.rules; sudo systemctl restart polkit; true"; }

check setup setup
[[ "${results[*]}" != *"FAIL setup"* ]] || finish
check missing missing
check install install_it
check detect detect
check cancel cancel_it
check escape escape_it
check failure failure_it
check italian italian
check polkit polkit_path
polkit_cleanup
close_dialog
finish
