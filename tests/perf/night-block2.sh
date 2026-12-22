#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The unattended measurement queue of Nightly 3 Block 2 (items 1 to 6 and 8),
# for a night with an idle host. One run after the other, each in the VM slot
# it needs (vm-slot.sh), each on its own reflink copy of a disk that is
# deleted as soon as the run ends:
#   prepare  the Nightly 3 disk: the 2.2.1 system plus the built packages
#   ram      idle memory of the desktop (tests/vm/measure-ram.sh), N3, 4 GB, virgl and software
#   pressure the memory pressure policy end to end (tests/vm/test-memory-pressure.sh), N3, 2 GB, software
#   boot     boot numbers (tests/perf/boot-times.sh), 2.2.1 and N3, 2 GB, software
#   full     15 minutes with memory nearly full (tests/vm/test-memory-full.sh), N3, 2 GB, software
#   stress   tests/perf/stress-4gb on virgl: 2.2.1 and N3 at 4 GB, then N3 and 2.2.1 at 2 GB
#   frames   tests/perf/frames.sh on virgl and software: 2.2.1 and N3, then the
#            theme step twice with the stall stacks (PERF_WATCHDOG_MS=40)
# Before every measured run the host must be idle: no other QEMU, no package
# build, load average under 1.5. The script waits up to IDLE_WAIT_S for that;
# a run that starts on a busy host is still made and its folder gets a file
# NOT-COMPARABLE with the host's state.
#
# Usage (build host, from the worktree):
#   NIGHT_DEBS=out/packages NIGHT_OUT=out/n3b/block2/night tests/perf/night-block2.sh [STEP...]
#   Steps default to: prepare pressure full ram (stress and frames only when named).
#   As an unattended unit:
#     systemd-run --user --collect --unit=n3b-block2-night --working-directory="$PWD" \
#       -E PATH="$PATH" tests/perf/night-block2.sh
#   Results: NIGHT_OUT/<run>/ and NIGHT_OUT/summary.md; progress in NIGHT_OUT/night.log.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "${HERE}/../.." && pwd)"
# shellcheck source=../../build/scripts/lib.sh
. "${ROOT}/build/scripts/lib.sh"
# The slot wrapper: NIGHT_SLOT names another one (the lead's five-slot layout).
SLOT="${NIGHT_SLOT:-${ROOT}/build/scripts/vm-slot.sh}"
# The size of the idle RAM VM: big (4 GB) or small (2 GB).
RAM_SIZE="${NIGHT_RAM_SIZE:-big}"
BASE221="${NIGHT_BASE221:-${MAIN_ROOT}/../selvara-worktrees/n221/out/n221/s-ui/vm}"
DEBS="$(realpath -m "${NIGHT_DEBS:-${ROOT}/out/packages}")"
OUT="$(realpath -m "${NIGHT_OUT:-${ROOT}/out/n3b/block2/night}")"
WORK="${OUT}/work"
N3="${WORK}/n3-base"
IDLE_WAIT_S="${IDLE_WAIT_S:-3600}"
mkdir -p "${OUT}" "${WORK}"
LOGF="${OUT}/night.log"

say() { printf '%s %s\n' "$(date '+%F %T')" "$*" | tee -a "${LOGF}"; }

host_state() {
    echo "time $(date '+%F %T')"
    echo "load $(cut -d' ' -f1-3 /proc/loadavg)"
    echo "qemu $(pgrep -c qemu-system || true)"
    pgrep -a qemu-system | sed 's/ -.*//' || true
    local slot
    for slot in 1 2; do
        if flock -n "${MAIN_ROOT}/out/.heavy-slot-${slot}.lock" true; then
            echo "heavy slot ${slot} free"
        else
            echo "heavy slot ${slot} busy"
        fi
    done
    free -m | sed -n 2p
    df -h /home | tail -n 1
}

idle_now() {
    (($(pgrep -c qemu-system || true) == 0)) || return 1
    local slot
    for slot in 1 2; do
        flock -n "${MAIN_ROOT}/out/.heavy-slot-${slot}.lock" true || return 1
    done
    awk '{exit !($1 < 1.5)}' /proc/loadavg
}

# wait_idle RUNDIR: waits for an idle host; marks the run when it is not.
wait_idle() {
    local dir="$1" t=0
    mkdir -p "${dir}"
    while ! idle_now && ((t < IDLE_WAIT_S)); do
        sleep 30
        t=$((t + 30))
    done
    if idle_now; then
        host_state >"${dir}/host-before.txt"
        rm -f "${dir}/NOT-COMPARABLE"
    else
        host_state | tee "${dir}/host-before.txt" >"${dir}/NOT-COMPARABLE"
        say "host not idle after ${IDLE_WAIT_S} s: ${dir} marked NOT-COMPARABLE"
    fi
}

disk_ok() {
    local free_kb
    free_kb="$(df --output=avail -k /home | tail -n 1)"
    ((free_kb > 6 * 1024 * 1024)) || { say "less than 6 GB free on /home: stopping"; exit 1; }
}

# copy_disk FROM TO: a reflink copy of an installed system.
copy_disk() {
    rm -rf "$2"
    mkdir -p "$2"
    cp --reflink=always "$1/disk.qcow2" "$1/efivars.fd" "$2/"
    [[ ! -r "$1/known_hosts" ]] || cp "$1/known_hosts" "$2/"
    chmod 644 "$2"/*
}

drop_disk() { rm -f "$1/disk.qcow2"; }

step_prepare() {
    disk_ok
    local flat="${WORK}/debs"
    rm -rf "${flat}"
    mkdir -p "${flat}"
    find "${DEBS}" -name '*.deb' ! -name '*-dbgsym_*' -exec cp --reflink=auto {} "${flat}/" \;
    ls "${flat}" >"${OUT}/n3-debs.txt"
    say "prepare: N3 disk from 2.2.1 plus $(wc -l <"${OUT}/n3-debs.txt") packages"
    copy_disk "${BASE221}" "${N3}"
    VM_SIZE=small DEVVM_GPU=software "${SLOT}" "${HERE}/install-debs.sh" "${N3}" "${flat}" >"${OUT}/prepare.log" 2>&1 ||
        { say "prepare FAILED (prepare.log)"; exit 1; }
    say "prepare: done"
}

step_ram() {
    local gpu run
    for gpu in virgl software; do
        disk_ok
        run="${OUT}/ram-n3-${RAM_SIZE}-${gpu}"
        wait_idle "${run}"
        copy_disk "${N3}" "${WORK}/vm-ram"
        say "ram: N3 ${RAM_SIZE} ${gpu}"
        VM_SIZE="${RAM_SIZE}" DEVVM_GPU="${gpu}" DEVVM_VM_DIR="${WORK}/vm-ram" RAM_OUT="${run}" RAM_LABEL="n3-${RAM_SIZE}-${gpu}" RAM_IDLE=120 \
            "${SLOT}" "${ROOT}/tests/vm/measure-ram.sh" >"${run}/run.log" 2>&1 || say "ram ${gpu}: exit $?"
        drop_disk "${WORK}/vm-ram"
    done
}

step_full() {
    disk_ok
    local run="${OUT}/full-n3-2g"
    mkdir -p "${run}"
    say "full: N3 2 GB software, memory nearly full for 15 minutes"
    MF_DIR="${run}" MF_BASE="${N3}" DEVVM_GPU=software VM_SIZE=small "${SLOT}" "${ROOT}/tests/vm/test-memory-full.sh" >"${run}/run.log" 2>&1 ||
        say "full: FAILED checks (${run}/log/result.txt)"
}

# Boot numbers of 2.2.1 and N3 on 2 GB, from a cold start of each disk copy.
step_boot() {
    local name base run
    for name in 221 n3; do
        disk_ok
        base="${BASE221}"
        [[ "${name}" == n3 ]] && base="${N3}"
        run="${OUT}/boot-${name}-2g"
        mkdir -p "${run}"
        say "boot: ${name} 2 GB software"
        PROBE_DIR="${run}" PROBE_BASE="${base}" PROBE_SCRIPT="${HERE}/boot-times.sh" DEVVM_GPU=software VM_SIZE=small \
            "${SLOT}" "${ROOT}/tests/vm/vm-probe.sh" >"${run}/run.log" 2>&1 || say "boot ${name}: exit $?"
    done
}

step_pressure() {
    disk_ok
    local run="${OUT}/pressure-n3-2g"
    mkdir -p "${run}"
    say "pressure: N3 2 GB software"
    MP_DIR="${run}" MP_BASE="${N3}" DEVVM_GPU=software VM_SIZE=small "${SLOT}" "${ROOT}/tests/vm/test-memory-pressure.sh" >"${run}/run.log" 2>&1 ||
        say "pressure: FAILED checks (${run}/log/result.txt)"
}

# stress NAME BASE SIZE
stress_one() {
    local name="$1" base="$2" size="$3" run="${OUT}/stress-$1"
    disk_ok
    wait_idle "${run}"
    copy_disk "${base}" "${WORK}/vm-stress"
    say "stress: ${name} (${size}, virgl)"
    VM_SIZE="${size}" DEVVM_GPU=virgl "${SLOT}" "${HERE}/stress-4gb" vm "${WORK}/vm-stress" "${run}" >"${run}/run.log" 2>&1 ||
        say "stress ${name}: exit $?"
    drop_disk "${WORK}/vm-stress"
    host_state >"${run}/host-after.txt"
}

step_stress() {
    stress_one 221-4g "${BASE221}" big
    stress_one n3-4g "${N3}" big
    stress_one n3-2g "${N3}" small
    stress_one 221-2g "${BASE221}" small
}

# frames NAME BASE GPU [ENV...]
frames_one() {
    local name="$1" base="$2" gpu="$3" run="${OUT}/frames-$1"
    shift 3
    disk_ok
    wait_idle "${run}"
    copy_disk "${base}" "${WORK}/vm-frames"
    say "frames: ${name} (${gpu}) $*"
    env "$@" VM_SIZE=big DEVVM_GPU="${gpu}" "${SLOT}" "${HERE}/frames.sh" vm "${WORK}/vm-frames" "${run}" >"${run}/run.log" 2>&1 ||
        say "frames ${name}: exit $?"
    drop_disk "${WORK}/vm-frames"
    host_state >"${run}/host-after.txt"
}

step_frames() {
    frames_one 221-virgl "${BASE221}" virgl
    frames_one n3-virgl "${N3}" virgl
    frames_one 221-software "${BASE221}" software
    frames_one n3-software "${N3}" software
    frames_one n3-virgl-theme1 "${N3}" virgl PERF_STEPS=theme PERF_WATCHDOG_MS=40
    frames_one n3-virgl-theme2 "${N3}" virgl PERF_STEPS=theme PERF_WATCHDOG_MS=40
    frames_one n3-virgl-diag "${N3}" virgl PERF_WATCHDOG_MS=40
    # A/B: closed popups keep their graphics context (shellsurface.cpp).
    frames_one n3-virgl-keepgfx "${N3}" virgl "PERF_SHELL_ENV=selvara_POPUP_KEEP_GRAPHICS=1"
    frames_one n3-software-keepgfx "${N3}" software "PERF_SHELL_ENV=selvara_POPUP_KEEP_GRAPHICS=1"
}

summary() {
    {
        echo "# Block 2 night runs"
        echo
        local d
        for d in "${OUT}"/*/; do
            d="${d%/}"
            [[ "$(basename "${d}")" == work ]] && continue
            printf -- '- %s%s\n' "$(basename "${d}")" "$([[ -e "${d}/NOT-COMPARABLE" ]] && echo ' (NOT COMPARABLE: host busy)')"
        done
        if [[ -r "${OUT}/frames-221-virgl/frames.json" && -r "${OUT}/frames-n3-virgl/frames.json" ]]; then
            echo
            echo "## frames, virgl: 2.2.1 against N3"
            python3 -I "${HERE}/compare.py" "2.2.1=${OUT}/frames-221-virgl/frames.json" "N3=${OUT}/frames-n3-virgl/frames.json" 2>&1 || true
        fi
        if [[ -r "${OUT}/frames-221-software/frames.json" && -r "${OUT}/frames-n3-software/frames.json" ]]; then
            echo
            echo "## frames, software: 2.2.1 against N3"
            python3 -I "${HERE}/compare.py" "2.2.1=${OUT}/frames-221-software/frames.json" "N3=${OUT}/frames-n3-software/frames.json" 2>&1 || true
        fi
        local g
        for g in virgl software; do
            if [[ -r "${OUT}/frames-n3-${g}/frames.json" && -r "${OUT}/frames-n3-${g}-keepgfx/frames.json" ]]; then
                echo
                echo "## frames, ${g}: N3 against N3 with popup graphics kept"
                python3 -I "${HERE}/compare.py" "N3=${OUT}/frames-n3-${g}/frames.json" "keep=${OUT}/frames-n3-${g}-keepgfx/frames.json" 2>&1 || true
            fi
        done
        for d in "${OUT}"/stress-*/; do
            [[ -r "${d}stress.md" ]] || continue
            echo
            echo "## $(basename "${d}")"
            sed -n '1,60p' "${d}stress.md"
        done
        for d in "${OUT}"/boot-*/; do
            [[ -r "${d}log/probe.txt" ]] || continue
            echo
            echo "## $(basename "${d}")"
            grep -A2 -E '^== (systemd-analyze|desktop shown)' "${d}log/probe.txt"
        done
        if [[ -r "${OUT}/full-n3-2g/log/result.txt" ]]; then
            echo
            echo "## 15 minutes nearly full, 2 GB"
            cat "${OUT}/full-n3-2g/log/result.txt"
        fi
        if [[ -r "${OUT}/pressure-n3-2g/log/result.txt" ]]; then
            echo
            echo "## pressure policy, 2 GB"
            cat "${OUT}/pressure-n3-2g/log/result.txt"
        fi
    } >"${OUT}/summary.md"
}

steps=("$@")
all=no
((${#steps[@]})) || { steps=(prepare pressure full boot ram); all=yes; }
say "night queue: ${steps[*]}"
for s in "${steps[@]}"; do
    case "${s}" in
        prepare | ram | pressure | full | boot | stress | frames) "step_${s}" ;;
        *) say "unknown step ${s}"; exit 2 ;;
    esac
    summary
done
# The N3 disk stays for single steps run later; the whole queue removes it.
[[ "${all}" == no ]] || drop_disk "${N3}"
say "night queue done; summary in ${OUT}/summary.md"
