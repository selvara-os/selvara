#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Idle memory of the desktop on a copy of the installed system (UEFI, Secure
# Boot), for the memory budget: after login and RAM_IDLE seconds idle, then
# 30 s after opening and closing Settings, Files and the Store. Each snapshot
# keeps /proc/meminfo, zram, every process's PSS (smaps_rollup), the memory
# of each systemd unit, the running units and the shell's largest mappings.
# Environment:
#   RAM_OUT          results folder (default out/ram/<label>)
#   RAM_LABEL        name of the run (default <memory>m)
#   RAM_DEBS         .deb files to install first, then restart (optional)
#   RAM_IDLE         seconds idle before the first snapshot (default 180)
#   DEVVM_VM_DIR     folder holding the VM copy (default out/ram/vm); made
#                    from the golden disk with a reflink copy when empty
#   DEVVM_MEMORY_MB  guest memory (default from build/config.env)
# Usage: build/scripts/vm-slot.sh tests/vm/measure-ram.sh
set -euo pipefail

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

export DEVVM_INSTANCE=uefi ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_VM_DIR="${DEVVM_VM_DIR:-${OUT_DIR}/ram/vm}"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
GOLDEN="${MAIN_ROOT}/out/iso-test/uefi/vm"
LABEL="${RAM_LABEL:-${DEVVM_MEMORY_MB}m}"
RES="${RAM_OUT:-${OUT_DIR}/ram/${LABEL}}"
IDLE="${RAM_IDLE:-180}"
install -d "${RES}" "${DEVVM_VM_DIR}"

vm() { timeout 300 "${DEVVM}" ssh "$@"; }
session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"
}
wait_ssh() {
    local waited=0
    until timeout 20 "${DEVVM}" ssh true >/dev/null 2>&1; do
        sleep 5
        waited=$((waited + 5))
        (( waited < 600 )) || die "the VM did not answer on SSH"
    done
}
wait_session() {
    local waited=0
    until session "systemctl --user is-active --quiet ${DISTRO_ID}-shell.service" >/dev/null 2>&1; do
        sleep 5
        waited=$((waited + 5))
        (( waited < 300 )) || die "no desktop session in 300 s"
    done
}

# One snapshot of the guest's memory into ${RES}/<name>-*.txt.
snapshot() {
    local name="$1"
    log "snapshot ${name}"
    vm "cat /proc/meminfo" > "${RES}/${name}-meminfo.txt"
    vm "cat /sys/block/zram0/disksize /sys/block/zram0/mm_stat 2>/dev/null; swapon --show 2>/dev/null; free -m; grep -E '^Node|^ +(min|low|high|managed) ' /proc/zoneinfo; cat /proc/sys/vm/watermark_scale_factor /proc/sys/vm/min_free_kbytes" > "${RES}/${name}-swap.txt" || true
    vm "sudo bash -c 'for p in /proc/[0-9]*; do r=\$p/smaps_rollup; [ -r \$r ] || continue; read -r pss rss swap < <(awk \"/^Pss:/{p=\\\$2} /^Rss:/{r=\\\$2} /^SwapPss:/{s=\\\$2} END{print p+0, r+0, s+0}\" \$r 2>/dev/null) || continue; [ \"\$rss\" -gt 0 ] || continue; cg=\$(sed -n \"s|^0::||p\" \$p/cgroup 2>/dev/null); printf \"%8d %8d %8d %7s %-24s %s\n\" \$pss \$rss \$swap \${p#/proc/} \"\$(cat \$p/comm)\" \"\${cg##*/}\"; done | sort -rn'" > "${RES}/${name}-pss.txt"
    local total
    total="$(awk '{p+=$1; s+=$3} END {printf "total PSS %d MiB, SwapPss %d MiB, %d processes", p/1024, s/1024, NR}' "${RES}/${name}-pss.txt")"
    echo "${total}" >> "${RES}/${name}-pss.txt"
    vm "sudo bash -c 'cd /sys/fs/cgroup && for f in \$(find . -name memory.current); do d=\${f%/memory.current}; printf \"%10d %10d %s\n\" \$((\$(cat \$f)/1024)) \$((\$(cat \$d/memory.swap.current 2>/dev/null || echo 0)/1024)) \"\${d#./}\"; done | sort -rn | head -n 80'" > "${RES}/${name}-cgroups.txt" || true
    vm "systemctl list-units --type=service --state=running --no-legend --no-pager; echo ---; systemctl --user list-units --type=service,scope --state=running --no-legend --no-pager" > "${RES}/${name}-units.txt" || true
    vm "pid=\$(pgrep -xo ${DISTRO_ID}-shell); sudo awk '/^[0-9a-f]+-[0-9a-f]+ /{name=\$6} /^Pss:/{pss[name]+=\$2} END{for (n in pss) printf \"%8d %s\n\", pss[n], n}' /proc/\$pid/smaps | sort -rn | head -n 40" > "${RES}/${name}-shell-maps.txt" || true
}

if [[ ! -f "${DEVVM_VM_DIR}/disk.qcow2" ]]; then
    log "copy of the golden disk into ${DEVVM_VM_DIR}"
    cp --reflink=auto "${GOLDEN}/disk.qcow2" "${GOLDEN}/efivars.fd" "${DEVVM_VM_DIR}/"
    chmod 644 "${DEVVM_VM_DIR}/disk.qcow2" "${DEVVM_VM_DIR}/efivars.fd"
fi

"${DEVVM}" status 2>/dev/null | grep -qi "^state: *running" || "${DEVVM}" start
wait_ssh
if [[ -n "${RAM_DEBS:-}" ]]; then
    log "install the packages"
    # shellcheck disable=SC2086
    "${DEVVM}" install ${RAM_DEBS} > "${RES}/install.log" 2>&1 || die "install failed, see ${RES}/install.log"
    (timeout 30 "${DEVVM}" ssh "sudo systemctl reboot" >/dev/null 2>&1 &)
    sleep 20
    wait_ssh
fi
wait_session
session "kwriteconfig6 --file ${DISTRO_ID}rc --group Welcome --key Finished true; pkill -x ${DISTRO_ID}-welcome || true" > /dev/null 2>&1 || true
session "kwriteconfig6 --file kscreenlockerrc --group Daemon --key Autolock false" > /dev/null 2>&1 || true
vm "uname -r; cat /etc/os-release | grep VERSION=; dpkg-query -W ${DISTRO_ID}-shell ${DISTRO_ID}-base" > "${RES}/versions.txt" || true

log "idle ${IDLE} s"
sleep "${IDLE}"
"${DEVVM}" screenshot "${RES}/idle.png" || true
snapshot idle

log "open Settings, Files and the Store"
# Files is the Dolphin fork, whose program keeps its upstream name.
for app in "${DISTRO_ID}-settings" dolphin "${DISTRO_ID}-store"; do
    session "setsid -f ${app} >/dev/null 2>&1 < /dev/null" || true
    sleep 15
done
"${DEVVM}" screenshot "${RES}/apps.png" || true
snapshot apps-open
session "pkill -x ${DISTRO_ID}-settings; pkill -x ${DISTRO_ID}-store; pkill -x dolphin; true"
sleep 30
snapshot apps-closed

for name in idle apps-open apps-closed; do
    awk -v n="${name}" '/^MemTotal:/{t=$2} /^MemAvailable:/{a=$2} END{printf "%-12s used (MemTotal-MemAvailable) %d MiB of %d MiB\n", n, (t-a)/1024, t/1024}' "${RES}/${name}-meminfo.txt"
done | tee "${RES}/summary.txt"
[[ "${RAM_KEEP:-0}" == 1 ]] || "${DEVVM}" stop || true
