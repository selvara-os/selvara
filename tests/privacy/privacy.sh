#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Privacy test on the dev VM: records every packet on the VM's network card
# from a reboot through login and an idle period, then lists each outbound
# connection the guest started and fails on any that is not in the
# allow-list. With --apps it then opens each application that may reach the
# network on its own and reports what it contacts once opened (report only:
# opening an application is the user's request). The SSH connections of this
# script reach the guest through a host forward; they are inbound and are
# not reported.
# After the idle period it lists every socket listening on the network and
# fails on any not in the ports allow-list (ADR-0171: no service listens on
# the network by default; listeners on loopback are reported only).
# Usage: tests/privacy/privacy.sh [--apps] [IDLE_SECONDS] (default 300)
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
# The dev VM, or with DEVVM_INSTANCE a system installed by make test-install.
if [[ -n "${DEVVM_INSTANCE:-}" ]]; then
    # A copy of the installed system (DEVVM_VM_DIR, as devvm.sh) has its own
    # QMP socket and its own report folder.
    QMP_SOCK="${DEVVM_VM_DIR:-${REPO_ROOT}/out/iso-test/${DEVVM_INSTANCE}/vm}/qmp.sock"
else
    QMP_SOCK="${REPO_ROOT}/out/devvm/qmp.sock"
fi
OUT="${PRIVACY_OUT:-${REPO_ROOT}/out/privacy${DEVVM_INSTANCE:+-${DEVVM_INSTANCE}}}"
ALLOWLIST="${REPO_ROOT}/tests/privacy/allowlist-devvm.txt"
PORTS_ALLOWLIST="${REPO_ROOT}/tests/privacy/ports-allowed-devvm.txt"
GUEST_IP="10.0.2.15"
FILTER_ID="privacy-dump"
APPS=0
IDLE=300
# Applications opened in the --apps phase: name and command.
APP_COMMANDS=(
    "store:${DISTRO_ID}-store"
    "firefox:flatpak run org.mozilla.firefox"
    "settings:${DISTRO_ID}-settings"
    "dolphin:dolphin"
)

qmp() {
    python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${QMP_SOCK}" "$@"
}

stop_capture() {
    qmp object-del "{\"id\": \"${FILTER_ID}\"}" >/dev/null 2>&1 || true
}

start_capture() {
    stop_capture
    qmp object-add "{\"qom-type\": \"filter-dump\", \"id\": \"${FILTER_ID}\", \"netdev\": \"net0\", \"file\": \"$1\"}" >/dev/null
}

boot_id() {
    "${DEVVM}" ssh "cat /proc/sys/kernel/random/boot_id" 2>/dev/null || true
}

# Waits for a new boot (the boot id changes) and then for the shell.
wait_for_session() {
    local old_boot="$1" deadline=$((SECONDS + 600))
    until [[ "$(boot_id)" =~ ^[0-9a-f-]+$ && "$(boot_id)" != "${old_boot}" ]]; do
        (( SECONDS < deadline )) || die "the dev VM did not reboot within 10 minutes"
        sleep 5
    done
    until "${DEVVM}" ssh "XDG_RUNTIME_DIR=/run/user/\$(id -u) systemctl --user is-active --quiet ${DISTRO_ID}-shell.service" 2>/dev/null; do
        (( SECONDS < deadline )) || die "the ${DISTRO_ID} session did not start within 10 minutes"
        sleep 5
    done
}

report() {
    local name="$1"
    log "report: ${OUT}/report-${name}.txt"
    python3 -I "${REPO_ROOT}/tests/privacy/analyze.py" "${OUT}/capture-${name}.pcap" "${ALLOWLIST}" "${GUEST_IP}" \
        | tee "${OUT}/report-${name}.txt"
}

phase_idle() {
    local old_boot
    old_boot="$(boot_id)"
    start_capture "${OUT}/capture-idle.pcap"
    log "capturing; rebooting the dev VM"
    "${DEVVM}" ssh "sudo systemctl reboot" || true
    wait_for_session "${old_boot}"
    log "session up; idle for ${IDLE} s"
    sleep "${IDLE}"
    stop_capture
    report idle
}

phase_ports() {
    log "listening sockets: ${OUT}/report-ports.txt"
    "${DEVVM}" ssh "sudo ss -H -l -n -t -u -p" >"${OUT}/listening.txt"
    python3 -I - "${OUT}/listening.txt" "${PORTS_ALLOWLIST}" <<'PY' | tee "${OUT}/report-ports.txt"
import re
import sys

listening, allowlist = sys.argv[1:]
allowed = set()
for line in open(allowlist):
    line = line.split("#", 1)[0].split()
    if line:
        allowed.add((line[0], line[1], line[2]))
failures = 0
for line in open(listening):
    fields = line.split()
    if len(fields) < 5:
        continue
    proto, local = fields[0], fields[4]
    address, _, port = local.rpartition(":")
    programs = re.findall(r'\("([^"]+)"', line) or ["?"]
    loopback = address.startswith(("127.", "[::1]")) or "%lo" in address
    for program in sorted(set(programs)):
        if loopback:
            verdict = "loopback"
        elif (proto, port, program) in allowed:
            verdict = "allowed"
        else:
            verdict = "FAIL"
            failures += 1
        print(f"{verdict:8} {proto} {local} {program}")
print(f"{failures} listening on the network without being allowed")
sys.exit(1 if failures else 0)
PY
}

phase_apps() {
    local entry name command
    for entry in "${APP_COMMANDS[@]}"; do
        name="${entry%%:*}"
        command="${entry#*:}"
        start_capture "${OUT}/capture-app-${name}.pcap"
        log "opening ${name} for 90 s"
        "${DEVVM}" ssh "XDG_RUNTIME_DIR=/run/user/\$(id -u) systemd-run --user --quiet --collect --unit=privacy-${name} ${command}"
        sleep 90
        "${DEVVM}" ssh "XDG_RUNTIME_DIR=/run/user/\$(id -u) systemctl --user stop privacy-${name}.service" || true
        sleep 5
        stop_capture
        report "app-${name}" || true
    done
}

main() {
    while (( $# > 0 )); do
        case "$1" in
            --apps) APPS=1 ;;
            *) IDLE="$1" ;;
        esac
        shift
    done
    "${DEVVM}" status >/dev/null 2>&1 || die "the dev VM is not running: make vm-start"
    mkdir -p "${OUT}"
    rm -f "${OUT}"/capture-*.pcap "${OUT}"/report-*.txt
    trap stop_capture EXIT
    local status=0
    phase_idle || status=$?
    phase_ports || status=1
    if (( APPS )); then
        phase_apps
    fi
    return "${status}"
}

main "$@"
