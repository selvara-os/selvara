#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Frame-time harness (Nightly 3 Block 2 item 8): KWin's frame times during a
# scripted sequence of shell and window animations, per animation p50, p99,
# longest interval and dropped frames (an interval between page flips over
# 1.5 times the display frame budget), as JSON and a Markdown table.
#
# Frame times come from KWin itself (KWIN_LOG_PERFORMANCE_DATA=1: target and
# real page flip, render time and refresh duration of every frame of every
# output), so shell surfaces and KWin effects are measured the same way. The
# shell's perf probe (shell.perf logging category) adds the time from a real
# input event to the shell's next frame and the shell's main thread stalls.
#
# Usage:
#   On the build host, a copy of an installed system in a VM:
#     DEVVM_GPU=software|virgl build/scripts/vm-slot.sh tests/perf/frames.sh vm VMDIR OUTDIR
#       VMDIR holds disk.qcow2 and efivars.fd (a copy: the run changes it).
#       Steps under PERF_STEPS (default: all). PERF_HOOK_LOAD and
#       PERF_HOOK_AFTER name programs run before and after the steps (see
#       tests/perf/stress-4gb); PERF_JOURNAL_SINCE (default -20min) is how
#       far back the shell's journal is read.
#   On real hardware running SelvaraOS (installed or live), from a copy of
#   this folder made with "frames.sh bundle FILE" on the build host:
#     ./frames.sh setup      turn KWin's frame log on; then log out and in
#     ./frames.sh run OUTDIR run the sequence (it asks for one pointer sweep
#                            along the dock) and write OUTDIR/frames.{json,md}
#     ./frames.sh cleanup    turn the frame log off again; log out and in
#   frames.sh bundle FILE    pack the harness into FILE (.tar.gz)
# Steps: window panorama spotlight island desktop show-desktop lock dock
# taskbar control theme (see sequence.sh), and in the VM only quicklook:
# Files on a folder of sample files (PERF_QL_ASSETS on the host), the space
# bar opens Quick Look, the right arrow moves to the next file, the space
# bar closes it; not in the default list. Numbers compare runs on the same machine
# with the host otherwise idle only.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ALL_STEPS="window panorama spotlight island desktop show-desktop lock dock taskbar control theme"
ENV_FILE='.config/plasma-workspace/env/perf-harness.sh'
SHELL_APP="${PERF_SHELL_APP:-selvara-shell}"
CSV_GLOB='kwin perf statistics *.csv'

guest_py() {
    local candidate
    for candidate in "${HERE}/guest.py" "${HERE}/../smoke/guest.py"; do
        [[ -r "${candidate}" ]] && { printf '%s\n' "${candidate}"; return 0; }
    done
    return 1
}

# --- real hardware -----------------------------------------------------------

local_setup() {
    mkdir -p "${HOME}/.config/plasma-workspace/env"
    echo 'export KWIN_LOG_PERFORMANCE_DATA=1' >"${HOME}/${ENV_FILE}"
    echo "KWin's frame log is on from the next login: log out and in, then run: $0 run OUTDIR"
}

local_cleanup() {
    rm -f "${HOME}/${ENV_FILE}"
    systemctl --user unset-environment QT_LOGGING_RULES 2>/dev/null || true
    echo "KWin's frame log is off from the next login. Frame logs left in ${HOME}: none removed by this command."
}

local_run() {
    local out="${1:?usage: frames.sh run OUTDIR}" guest marks csv=()
    [[ -r "${HOME}/${ENV_FILE}" ]] || { echo "run '$0 setup' first, then log out and in" >&2; exit 1; }
    compgen -G "${HOME}/${CSV_GLOB}" >/dev/null || { echo "KWin writes no frame log: log out and in after setup" >&2; exit 1; }
    mkdir -p "${out}"
    out="$(cd "${out}" && pwd)"
    marks="${out}/marks.txt"
    : >"${marks}"
    if guest="$(guest_py)"; then
        [[ "${guest}" == "${HERE}/guest.py" ]] || cp "${guest}" "${HERE}/guest.py"
    fi
    # The shell's probe: input to frame and main thread stalls (ADR-0172).
    systemctl --user set-environment QT_LOGGING_RULES='shell.perf.debug=true'
    systemctl --user restart "${SHELL_APP}.service"
    systemctl --user unset-environment QT_LOGGING_RULES
    echo "Waiting 20 seconds for the desktop to settle. Do not touch the mouse or keyboard except when asked."
    sleep 20
    # shellcheck disable=SC2086
    "${HERE}/sequence.sh" "${marks}" ${PERF_STEPS:-${ALL_STEPS}}
    journalctl --user -b -u "${SHELL_APP}" -o short-monotonic --no-pager --since=-15min >"${out}/shell-journal.txt" 2>&1 || true
    while IFS= read -r -d '' file; do
        cp "${file}" "${out}/"
        csv+=(--csv "${out}/$(basename "${file}")")
    done < <(find "${HOME}" -maxdepth 1 -name "${CSV_GLOB}" -print0)
    describe_system >"${out}/system.txt"
    python3 -I "${HERE}/frames.py" --marks "${marks}" "${csv[@]}" --journal "${out}/shell-journal.txt" \
        --label "$(hostname) $(gpu_name)" --json "${out}/frames.json" --table "${out}/frames.md"
    echo "Results in ${out}: frames.md, frames.json, system.txt"
}

gpu_name() {
    local renderer
    renderer="$(grep -m1 -i 'OpenGL renderer' "${HOME}/.local/share/kwin/support-info.txt" 2>/dev/null | cut -d: -f2- || true)"
    if [[ -z "${renderer}" ]]; then
        renderer="$(qdbus6 org.kde.KWin /KWin org.kde.KWin.supportInformation 2>/dev/null | grep -m1 'OpenGL renderer string' | cut -d: -f2- || true)"
    fi
    printf '%s' "${renderer:-unknown GPU}" | sed 's/^ *//'
}

describe_system() {
    grep -E '^(PRETTY_NAME|VERSION)=' /etc/os-release || true
    dpkg-query -W -f '${Package} ${Version}\n' "${SHELL_APP}" kwin-wayland 2>/dev/null || true
    lscpu | grep -E 'Model name|^CPU\(s\)' || true
    free -m | sed -n 2p
    qdbus6 org.kde.KWin /KWin org.kde.KWin.supportInformation 2>/dev/null |
        grep -E 'OpenGL (vendor|renderer|version) string|Compositing Type|Refresh Rate|Geometry|Scale' || true
}

bundle() {
    local file="${1:?usage: frames.sh bundle FILE}" stage guest
    stage="$(mktemp -d)"
    mkdir "${stage}/perf"
    cp "${HERE}/frames.sh" "${HERE}/sequence.sh" "${HERE}/frames.py" "${stage}/perf/"
    guest="$(guest_py)" && cp "${guest}" "${stage}/perf/guest.py"
    tar -C "${stage}" -czf "${file}" perf
    rm -rf "${stage}"
    echo "${file}: extract it on the machine and run perf/frames.sh setup"
}

# --- VM ----------------------------------------------------------------------

vm_run() {
    local vmdir="${1:?usage: frames.sh vm VMDIR OUTDIR}" out="${2:?usage: frames.sh vm VMDIR OUTDIR}"
    # shellcheck source=../../build/scripts/lib.sh
    . "${HERE}/../../build/scripts/lib.sh"
    load_config
    export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${vmdir}" ISOTEST_USER="${ISOTEST_USER:-tester}"
    DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
    local devvm="${DEVVM}" gdir="/tmp/${DISTRO_ID}-perf" gpu="${DEVVM_GPU:-software}"
    [[ -r "${vmdir}/disk.qcow2" ]] || die "no disk in ${vmdir}"
    mkdir -p "${out}"
    out="$(cd "${out}" && pwd)"
    vm() { timeout 300 "${devvm}" ssh "$@"; }
    session() { vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0; $*"; }
    wait_session() {
        local _
        for _ in $(seq 60); do
            vm "pgrep -u ${ISOTEST_USER} -x ${SHELL_APP}" >/dev/null 2>&1 && return 0
            sleep 3
        done
        return 1
    }
    guest_mark() { session "${gdir}/sequence.sh ${gdir}/marks.txt mark $1 $2"; }
    center() { "${devvm}" pointer "$(( ${DEVVM_RESOLUTION%x*} / 2 ))" "$(( ${DEVVM_RESOLUTION#*x} / 2 ))"; }
    # Screen position of the centre of a shell control (as tests/smoke/perf.sh).
    control_center() {
        local extents x y w h window_h
        extents="$(session "SMOKE_SHELL_APP=${SHELL_APP} python3 -W ignore -I ${gdir}/guest.py extents '$1'")" || return 1
        read -r x y w h <<<"$(printf '%s\n' "${extents}" | tr '\t' ' ' | awk '{print $(NF-3), $(NF-2), $(NF-1), $NF}')"
        if [[ "$1" == Dock/* ]]; then
            window_h="$(session "SMOKE_SHELL_APP=${SHELL_APP} python3 -W ignore -I ${gdir}/guest.py extents Dock" | tr '\t' ' ' | awk '{print $NF}')" || return 1
            y=$((y + ${DEVVM_RESOLUTION#*x} - window_h))
        fi
        echo "$((x + w / 2)) $((y + h / 2))"
    }

    trap '"${DEVVM}" stop >/dev/null 2>&1 || true' EXIT
    "${devvm}" start
    local _
    for _ in $(seq 90); do vm true 2>/dev/null && break; sleep 5; done
    wait_session || die "the session did not start"
    vm "mkdir -p ~/.config/plasma-workspace/env"
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Welcome --key Finished true; pkill -x ${DISTRO_ID}-welcome || true" >/dev/null 2>&1
    # KWin's frame log from the next session start, with the shell's probe.
    vm "echo 'export KWIN_LOG_PERFORMANCE_DATA=1' > ~/${ENV_FILE}; rm -f ~/'kwin perf statistics '*.csv"
    # KWin reads the variable at its start: a reboot gives a new session
    # from a clean boot (an SDDM restart did not end the running session).
    # Not before boot-ok has marked this start good (boot_pending=0, about
    # a minute into the session): a restart earlier counts as a failed start
    # and the next one is Safe Graphics, X11 without KWin's frame log.
    for _ in $(seq 40); do
        vm "sudo grub-editenv /boot/efi/EFI/${DISTRO_ID}/grubenv list 2>/dev/null | grep -qx boot_pending=1" || break
        sleep 5
    done
    vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    sleep 20
    for _ in $(seq 90); do vm true 2>/dev/null && break; sleep 5; done
    # The new session's KWin creates the frame log once the automatic
    # login has started it.
    for _ in $(seq 60); do
        vm "ls -1 ~ | grep -qE '^kwin perf statistics .*[.]csv\$'" && break
        sleep 3
    done
    wait_session || die "the session did not come back"
    # /tmp is emptied by the reboot: the harness goes in afterwards.
    vm "rm -rf ${gdir} && mkdir -p ${gdir}"
    local file base
    for file in "${HERE}/sequence.sh" "${HERE}/frames.py" "$(guest_py)"; do
        base="$(basename "${file}")"
        vm "cat > ${gdir}/${base} && chmod +x ${gdir}/${base}" <"${file}"
    done
    sleep 20
    # PERF_WATCHDOG_MS (optional, a diagnostic run): the shell's probe writes
    # the call stack of its main thread whenever it is blocked that long
    # (400 ms by default), so a stall can be traced to its code.
    # PERF_SHELL_ENV (optional): "NAME=VALUE ..." more variables for the
    # shell of this run only, for an A/B measurement of a switch.
    local extra_env="${PERF_SHELL_ENV:-}" extra_names=""
    if [[ -n "${extra_env}" ]]; then
        # shellcheck disable=SC2086 # one NAME=VALUE per word
        extra_names="$(printf '%s\n' ${extra_env} | cut -d= -f1 | tr '\n' ' ')"
    fi
    session "systemctl --user set-environment QT_LOGGING_RULES='shell.perf.debug=true' ${PERF_WATCHDOG_MS:+${DISTRO_ID}_PERF_WATCHDOG_MS=${PERF_WATCHDOG_MS}} ${extra_env}; systemctl --user restart ${SHELL_APP}.service; systemctl --user unset-environment QT_LOGGING_RULES ${PERF_WATCHDOG_MS:+${DISTRO_ID}_PERF_WATCHDOG_MS} ${extra_names}"
    sleep 30
    center
    sleep 2

    local steps="${PERF_STEPS:-${ALL_STEPS}}" step first last
    vm ": > ${gdir}/marks.txt"
    # Optional hooks of a wrapper (tests/perf/stress-4gb): PERF_HOOK_LOAD runs
    # before the steps (a workload on the system, extra marks), PERF_HOOK_AFTER
    # after them. Each is called as "HOOK load|after" on the host with
    # PERF_OUT (results folder), PERF_GDIR (harness folder in the VM, with
    # marks.txt) and PERF_DEVVM (the VM driver) set, and the VM variables of
    # this run exported. A failing hook stops the run.
    export PERF_OUT="${out}" PERF_GDIR="${gdir}" PERF_DEVVM="${devvm}"
    if [[ -n "${PERF_HOOK_LOAD:-}" ]]; then
        "${PERF_HOOK_LOAD}" load || die "the load hook failed"
    fi
    for step in ${steps}; do
        case "${step}" in
            dock)
                # The host moves the pointer: magnification follows a real
                # pointer, at a hand's pace, from the first item to the Trash.
                session "SMOKE_SHELL_APP=${SHELL_APP} python3 -W ignore -I ${gdir}/guest.py enable" >/dev/null 2>&1 || true
                # Magnification is off in a new user's dock (docs/beta1-spec.md
                # 8.5): without it the sweep draws almost nothing and the step
                # measures no animation. PERF_DOCK_MAGNIFICATION (default 1.6,
                # 1 = leave it off) is written to the shell's settings first.
                if [[ "${PERF_DOCK_MAGNIFICATION:-1.6}" != 1 ]]; then
                    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Dock --key Magnification ${PERF_DOCK_MAGNIFICATION:-1.6}" >/dev/null 2>&1 || true
                    sleep 3
                fi
                if ! first="$(control_center "Dock/Applications")" || ! last="$(control_center "Dock/Trash")"; then
                    log "dock: no positions"
                    continue
                fi
                session "busctl --user set-property org.a11y.Bus /org/a11y/bus org.a11y.Status IsEnabled b false"
                sleep 3
                # shellcheck disable=SC2086
                "${devvm}" pointer ${first}
                sleep 1
                guest_mark dock-magnify begin
                # shellcheck disable=SC2086
                "${devvm}" pointer-sweep ${first} ${last} 1.5
                # shellcheck disable=SC2086
                "${devvm}" pointer-sweep ${last} ${first} 1.5
                guest_mark dock-magnify end
                center
                sleep 2
                ;;
            quicklook)
                # Real key presses in Files: Quick Look opens from the
                # selected icon, cross-fades to the next file and closes.
                local assets="${PERF_QL_ASSETS:-${REPO_ROOT}/out/n22/quicklook-assets}" round
                [[ -d "${assets}" ]] || { log "quicklook: no sample files in ${assets}"; continue; }
                vm "rm -rf ~/perf-ql && mkdir ~/perf-ql"
                tar -C "${assets}" -c . | vm "tar -C ~/perf-ql -x"
                local first_file
                first_file="$(find "${assets}" -maxdepth 1 -type f | sort | head -n1)"
                session "systemd-run --user --quiet --collect --unit=perf-harness-files dolphin --select \$HOME/perf-ql/$(basename "${first_file}")" || log "quicklook: Files did not start"
                sleep 15
                for round in 1 2 3; do
                    guest_mark "quicklook-open-${round}" begin
                    "${devvm}" key spc
                    sleep 2.5
                    guest_mark "quicklook-open-${round}" end
                    guest_mark "quicklook-next-${round}" begin
                    "${devvm}" key right
                    sleep 2.5
                    guest_mark "quicklook-next-${round}" end
                    guest_mark "quicklook-close-${round}" begin
                    "${devvm}" key spc
                    sleep 2.5
                    guest_mark "quicklook-close-${round}" end
                done
                session "systemctl --user stop perf-harness-files.service" >/dev/null 2>&1 || true
                ;;
            spotlight)
                # A real key press (Alt+Space), for the shell's input to
                # frame time, then the shortcut-driven pair of sequence.sh.
                guest_mark spotlight-key begin
                "${devvm}" key alt-spc
                sleep 2.5
                guest_mark spotlight-key end
                # Escape goes to Spotlight itself: the shell's probe logs
                # its input to frame time.
                guest_mark spotlight-key-close begin
                "${devvm}" key esc
                sleep 2.5
                guest_mark spotlight-key-close end
                session "${gdir}/sequence.sh ${gdir}/marks.txt spotlight"
                ;;
            *)
                session "${gdir}/sequence.sh ${gdir}/marks.txt ${step}" || log "step ${step} failed"
                ;;
        esac
    done

    if [[ -n "${PERF_HOOK_AFTER:-}" ]]; then
        "${PERF_HOOK_AFTER}" after || die "the after hook failed"
    fi
    vm "cat ${gdir}/marks.txt" >"${out}/marks.txt"
    vm "journalctl --user -b -u ${SHELL_APP} -o short-monotonic --no-pager --since=${PERF_JOURNAL_SINCE:--20min}" >"${out}/shell-journal.txt" 2>&1 || true
    local csv=() name
    while IFS= read -r name; do
        [[ -n "${name}" ]] || continue
        vm "cat ~/'${name}'" >"${out}/${name}"
        csv+=(--csv "${out}/${name}")
    done < <(vm "ls -1 ~ | grep -E '^kwin perf statistics .*[.]csv\$'" || true)
    (( ${#csv[@]} )) || die "KWin wrote no frame log"
    session "$(declare -f describe_system); SHELL_APP=${SHELL_APP}; describe_system" >"${out}/system.txt" 2>&1 || true
    vm "rm -f ~/${ENV_FILE}"
    python3 -I "${HERE}/frames.py" --marks "${out}/marks.txt" "${csv[@]}" --journal "${out}/shell-journal.txt" \
        --label "VM ${gpu}" --json "${out}/frames.json" --table "${out}/frames.md"
    "${devvm}" stop >/dev/null 2>&1 || true
    trap - EXIT
}

case "${1:-}" in
    setup) local_setup ;;
    run) local_run "${2:-}" ;;
    cleanup) local_cleanup ;;
    bundle) bundle "${2:-}" ;;
    vm) vm_run "${2:-}" "${3:-}" ;;
    *) sed -n '/^# Usage:/,/^set -euo/p' "$0" | sed '$d; s/^# \{0,1\}//' >&2; exit 2 ;;
esac
