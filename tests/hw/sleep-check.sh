#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Sleep and wake check on real hardware (Nightly 3, Block 1 item 5).
#
# ONE COMMAND, from the desktop session of the computer under test:
#
#     sudo bash sleep-check.sh
#
#   Needs:     sudo (the alarm clock that wakes the computer and the kernel
#              log need root), the computer plugged in, nothing else.
#   Takes:     about 25 minutes with the default 10 cycles (sleep of 30 s to
#              5 min each, plus about 30 s of checks after every wake-up).
#   Do not:    touch the mouse or keyboard while the computer sleeps (that
#              wakes it early and the cycle no longer tests the alarm path),
#              close the lid, unplug it or start other work. Save open work
#              first. The screen locks before every sleep: that is part of
#              the test. You do not have to unlock it; the script unlocks it
#              itself after checking that the lock screen came up.
#   Result:    ~/sleep-report-<date>-<time>.txt in the home folder of the
#              user who ran sudo: everything in one file (system and driver
#              setup, the journal of this start and of the previous one,
#              kernel log, KWin and shell logs, every cycle with timings,
#              nvidia-bug-report when present).
#
#   If the computer freezes and needs to be switched off: switch it on
#   again, log in and run the same command with --collect. It only collects
#   (the frozen start is then "the previous start", journal -b -1) and adds
#   it to a new report.
#
# Options (environment):
#   CYCLES=N        number of sleep cycles (default 10)
#   SLEEPS="30 60"  seconds of sleep per cycle, used in turn (default
#                   "30 60 30 120 60 30 300 60 30 180")
#   MEDIA=0         do not play a quiet tone during every other cycle
#   LOCK=0          do not lock the screen before each sleep (the system
#                   may still lock it by itself)
#   UNLOCK=0        leave the lock screen up after each wake-up
#   NO_BUG_REPORT=1 skip nvidia-bug-report.sh (it takes about a minute)
#   NVIDIA_NO_VT=1  experiment, until the next restart: NVIDIA's sleep
#                   service skips its switch to console 63 (nvidia-sleep.sh
#                   does it for the X server; on Wayland it takes the
#                   display away from KWin, "atomic commit failed"). Written
#                   as drop-ins in /run and removed at the end.
#   REFRESH=60      run the cycles with every display at the refresh rate
#                   closest to this (same size); the old modes come back at
#                   the end
#
# It sleeps through the same path as the Sleep button: systemd (logind),
# so the lock screen, the NVIDIA suspend and resume services and every
# sleep hook run. rtcwake only sets the wake-up alarm (rtcwake -m no); it
# never writes to /sys/power/state itself, which would skip all of that.
# It runs on any systemd distribution with KDE Plasma or SelvaraOS (Debian
# or Arch packages are listed); SelvaraOS-only checks are skipped elsewhere.
# The bash -c snippets are expanded by the inner shell on purpose.
# shellcheck disable=SC2016
set -euo pipefail

collect_only=0
case "${1:-}" in
    --collect) collect_only=1 ;;
    "") ;;
    -h|--help) sed -n '4,57p' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (use --collect or nothing)" >&2; exit 2 ;;
esac

if [[ "$(id -u)" != 0 ]]; then
    echo "Run it with sudo: sudo bash $0${1:+ $1}" >&2
    exit 1
fi
user="${SUDO_USER:-}"
if [[ -z "${user}" || "${user}" == root ]]; then
    echo "Run it with sudo from your own user (not from a root login), so the" >&2
    echo "script can find your desktop session." >&2
    exit 1
fi
uid="$(id -u "${user}")"
home="$(getent passwd "${user}" | cut -d: -f6)"
runtime="/run/user/${uid}"

CYCLES="${CYCLES:-10}"
read -r -a sleeps <<< "${SLEEPS:-30 60 30 120 60 30 300 60 30 180}"
MEDIA="${MEDIA:-1}"
UNLOCK="${UNLOCK:-1}"
LOCK="${LOCK:-1}"
[[ "${CYCLES}" =~ ^[0-9]+$ ]] || { echo "CYCLES must be a number" >&2; exit 2; }

report="${home}/sleep-report-$(date +%Y%m%d-%H%M%S).txt"
: > "${report}"
chown "${user}:" "${report}"
work="$(mktemp -d)"
tone_pid=""
restore_modes=""
cleanup() {
    [[ -z "${tone_pid}" ]] || kill "${tone_pid}" 2>/dev/null || true
    if [[ -n "${restore_modes}" ]]; then
        # shellcheck disable=SC2086
        kscreen ${restore_modes} >/dev/null 2>&1 || true
    fi
    if [[ -d /run/systemd/system/nvidia-suspend.service.d ]]; then
        rm -f /run/systemd/system/nvidia-suspend.service.d/sleep-check-no-vt.conf \
            /run/systemd/system/nvidia-hibernate.service.d/sleep-check-no-vt.conf
        systemctl daemon-reload || true
    fi
    rm -rf "${work}"
    rtcwake -m disable >/dev/null 2>&1 || true
    chown "${user}:" "${report}" 2>/dev/null || true
}
trap cleanup EXIT

kscreen() {
    runuser -u "${user}" -- env XDG_RUNTIME_DIR="${runtime}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=${runtime}/bus" \
        WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" QT_QPA_PLATFORM=wayland timeout 15 kscreen-doctor "$@"
}

# "output.NAME.mode.ID" for every enabled display: its current mode, or
# with an argument the mode of the same size closest to that refresh rate.
display_modes() {
    kscreen -j 2>/dev/null | python3 -I -c '
import json, sys
want = float(sys.argv[1]) if len(sys.argv) > 1 else None
for o in json.load(sys.stdin).get("outputs", []):
    if not o.get("enabled"):
        continue
    current = next((m for m in o["modes"] if m["id"] == o.get("currentModeId")), None)
    if current is None:
        continue
    if want is not None:
        same = [m for m in o["modes"] if m["size"] == current["size"]]
        current = min(same, key=lambda m: abs(m["refreshRate"] - want))
    print("output.%s.mode.%s" % (o["name"], current["id"]))
' "$@"
}

# --- writing the report -------------------------------------------------------

out() {
    printf '%s\n' "$*" >> "${report}"
}

say() {
    printf '%s\n' "$*"
    out "$*"
}

# Each section is written and flushed to disk at once: if the computer
# freezes, everything up to the freeze is in the file.
section() {
    local title="$1"
    shift
    {
        printf '\n===== %s =====\n' "${title}"
        printf '$ %s\n' "$*"
        timeout 120 "$@" 2>&1 || printf '(exit %s)\n' "$?"
    } >> "${report}"
    sync "${report}" 2>/dev/null || sync
}

as_user() {
    runuser -u "${user}" -- env XDG_RUNTIME_DIR="${runtime}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=${runtime}/bus" \
        WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" "$@"
}

mark() {
    logger -t sleep-check -- "$*" 2>/dev/null || true
}

have() {
    command -v "$1" >/dev/null 2>&1
}

# --- what is set up -------------------------------------------------------------

# The user's graphical session on a seat (not SSH, not the sudo session).
graphical_session() {
    local s
    for s in $(loginctl list-sessions --no-legend 2>/dev/null | awk -v u="${user}" '$3 == u { print $1 }'); do
        case "$(loginctl show-session "${s}" -p Type --value 2>/dev/null)" in
            wayland|x11)
                [[ "$(loginctl show-session "${s}" -p Remote --value 2>/dev/null)" == no ]] && { echo "${s}"; return 0; }
                ;;
        esac
    done
    return 1
}

vram_mib() {
    have nvidia-smi || return 0
    timeout 15 nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | awk '{ s += $1 } END { if (s) print s }'
}

setup_sections() {
    section "date and versions" bash -c 'date -R; uname -a; cat /etc/os-release; cat /proc/cmdline'
    section "hardware: graphics and memory" bash -c 'lspci -nnk 2>/dev/null | grep -A4 -E "VGA|3D|Display"; free -m; swapon --show; cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name /sys/class/dmi/id/board_name /sys/class/dmi/id/bios_version /sys/class/dmi/id/bios_date 2>/dev/null'
    section "sleep modes" bash -c 'echo "state: $(cat /sys/power/state)"; echo "mem_sleep: $(cat /sys/power/mem_sleep)"; echo "disk: $(cat /sys/power/disk 2>/dev/null)"; grep -r . /sys/power/suspend_stats/ 2>/dev/null'
    section "systemd sleep configuration" bash -c 'systemctl --version | head -n1; systemd-analyze cat-config systemd/sleep.conf 2>/dev/null | grep -v "^#" | grep -v "^$"; systemd-analyze cat-config systemd/logind.conf 2>/dev/null | grep -v "^#" | grep -v "^$"; ls -l /usr/lib/systemd/system-sleep/ /etc/systemd/system-sleep/ 2>/dev/null'
    section "systemd-suspend.service with its drop-ins" systemctl cat systemd-suspend.service
    section "units that run around sleep" bash -c 'systemctl list-dependencies --reverse --no-pager sleep.target 2>/dev/null; systemctl list-dependencies --no-pager systemd-suspend.service 2>/dev/null; for u in nvidia-suspend.service nvidia-resume.service nvidia-hibernate.service nvidia-powerd.service nvidia-persistenced.service; do printf "%s: %s %s\n" "$u" "$(systemctl is-enabled "$u" 2>&1)" "$(systemctl is-active "$u" 2>&1)"; done'
    section "things that can block or delay sleep" systemd-inhibit --list --no-pager
    section "/tmp and /var/tmp (where NVIDIA saves video memory)" bash -c 'findmnt -T /tmp -o TARGET,FSTYPE,SIZE,AVAIL,OPTIONS; findmnt -T /var/tmp -o TARGET,FSTYPE,SIZE,AVAIL,OPTIONS'
    if [[ -e /proc/driver/nvidia/version ]]; then
        section "NVIDIA driver" bash -c 'cat /proc/driver/nvidia/version; echo; cat /proc/driver/nvidia/params; echo; for f in /proc/driver/nvidia/gpus/*/power; do echo "$f:"; cat "$f"; done; echo; cat /sys/module/nvidia_drm/parameters/modeset /sys/module/nvidia_drm/parameters/fbdev 2>/dev/null | paste -sd" " | sed "s/^/nvidia_drm modeset fbdev: /"'
        section "NVIDIA module options" bash -c 'grep -rH -E "nvidia|NVreg" /etc/modprobe.d /usr/lib/modprobe.d /run/modprobe.d /etc/nvidia 2>/dev/null; modinfo -F filename nvidia 2>/dev/null; modinfo -F version nvidia 2>/dev/null'
        local vram
        vram="$(vram_mib || true)"
        out ""
        out "video memory (MiB): ${vram:-unknown}"
        out "free space where the NVIDIA driver saves video memory: see the /tmp line above (TemporaryFilePath empty means /tmp)"
    fi
    section "packages around graphics and sleep" bash -c 'if command -v dpkg-query >/dev/null; then dpkg-query -W -f "\${Package} \${Version}\n" "nvidia-*" "*kwin*" "kscreenlocker" "libnvidia-egl-*" "linux-image-*" "systemd" "powerdevil" "pipewire" "wireplumber" "network-manager" "selvara-*" "mesa-*" "libgl1-mesa-dri" "firmware-*" 2>/dev/null | sort; elif command -v pacman >/dev/null; then pacman -Q | grep -E "nvidia|kwin|kscreenlocker|linux|systemd|powerdevil|pipewire|wireplumber|networkmanager|mesa"; fi'
    section "lock screen settings" bash -c "cat /etc/xdg/kscreenlockerrc '${home}/.config/kscreenlockerrc' 2>/dev/null; cat '${home}/.config/powerdevilrc' 2>/dev/null"
    section "sessions" bash -c 'loginctl list-sessions --no-legend; for s in $(loginctl list-sessions --no-legend | awk "{print \$1}"); do loginctl show-session "$s" -p Id -p Name -p Type -p Remote -p State -p LockedHint -p Desktop 2>/dev/null | paste -sd" "; done'
    section "outputs (displays)" runuser -u "${user}" -- env XDG_RUNTIME_DIR="${runtime}" DBUS_SESSION_BUS_ADDRESS="unix:path=${runtime}/bus" WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" bash -c 'kscreen-doctor -o 2>/dev/null | sed "s/\x1b\[[0-9;]*m//g" | grep -E "^Output|enabled|disabled|connected|Geometry|Modes:" | cut -c1-160'
}

previous_boot_sections() {
    # The start before this one: after a freeze and a forced power-off, it
    # holds the last thing the computer wrote before it stopped.
    if journalctl -b -1 -n 1 --no-pager >/dev/null 2>&1; then
        section "previous start: sleep, wake and graphics lines" bash -c 'journalctl -b -1 --no-pager -o short-precise | grep -i -E "PM: |suspend|resume|sleep|wake|nvidia|NVRM|Xid|drm|kwin|kscreenlocker|selvara-shell|plasmashell|gpu|hung|blocked for more|watchdog|segfault|dumped core|lockup" | tail -n 3000'
        section "previous start: its last 1500 lines" journalctl -b -1 --no-pager -o short-precise -n 1500
    else
        out ""
        out "===== previous start ====="
        out "no journal of a previous start (the journal may not be kept on disk)"
    fi
}

# --- one cycle ----------------------------------------------------------------------

counter() {
    cat "/sys/power/suspend_stats/$1" 2>/dev/null || echo 0
}

tone_start() {
    [[ "${MEDIA}" == 1 ]] || return 0
    have pw-play || have paplay || return 0
    if [[ ! -s "${work}/tone.wav" ]]; then
        # Ten minutes of a quiet 440 Hz tone (5 % of full scale).
        python3 -I - "${work}/tone.wav" <<'PY' || return 0
import math, struct, sys, wave
rate = 22050
frame = b"".join(struct.pack("<h", int(1600 * math.sin(2 * math.pi * 440 * i / rate))) for i in range(rate))
with wave.open(sys.argv[1], "wb") as w:
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(rate)
    for _ in range(600):
        w.writeframes(frame)
PY
        chmod 0644 "${work}/tone.wav"
        chmod 0755 "${work}"
    fi
    if have pw-play; then
        as_user pw-play "${work}/tone.wav" >/dev/null 2>&1 &
    else
        as_user paplay "${work}/tone.wav" >/dev/null 2>&1 &
    fi
    tone_pid=$!
}

tone_stop() {
    [[ -n "${tone_pid}" ]] || return 0
    if kill -0 "${tone_pid}" 2>/dev/null; then
        out "  media: the tone was still playing after the wake-up"
        kill "${tone_pid}" 2>/dev/null || true
    else
        out "  media: the tone player had ended before it was stopped (check the PipeWire lines)"
    fi
    wait "${tone_pid}" 2>/dev/null || true
    tone_pid=""
}

# Seconds (with tenths) until a command succeeds, or "not within LIMIT s".
time_until() {
    local limit="$1" start now
    shift
    start="$(date +%s%N)"
    while :; do
        if "$@" >/dev/null 2>&1; then
            now="$(date +%s%N)"
            awk -v a="${start}" -v b="${now}" 'BEGIN { printf "%.1f s", (b - a) / 1e9 }'
            return 0
        fi
        now="$(date +%s%N)"
        (( (now - start) / 1000000000 < limit )) || { echo "not within ${limit} s"; return 1; }
        sleep 0.2
    done
}

# KWin answers a real method call (its main thread, not only its D-Bus
# connection).
kwin_answers() {
    as_user timeout 3 busctl --user --timeout=2 call org.kde.KWin /KWin org.kde.KWin activeOutputName
}

shell_answers() {
    as_user systemctl --user is-active --quiet selvara-shell.service || return 1
    as_user timeout 3 busctl --user --timeout=2 call org.kde.plasmashell /org/kde/osdService org.freedesktop.DBus.Introspectable Introspect
}

# By its command line: the process name is cut to 15 characters
# ("kscreenlocker_g"), so pgrep -x on the full name never matches.
greeter_up() {
    pgrep -u "${user}" -f 'kscreenlocker_greet( |$)' >/dev/null
}

run_cycle() {
    local n="$1" seconds="$2" session ok_before fail_before start_iso start_epoch result="PASS" waited=0 t
    session="$(graphical_session || true)"
    ok_before="$(counter success)"
    fail_before="$(counter fail)"
    start_iso="$(date --iso-8601=seconds)"
    start_epoch="$(date +%s)"

    out ""
    out "===== cycle ${n} of ${CYCLES}: sleep ${seconds} s, started ${start_iso} ====="
    if (( n % 2 == 1 )); then
        tone_start
        out "  media: a quiet tone plays through the sleep"
    fi
    sync
    # Locked first, as most people leave the computer: the lock screen
    # must come back on its own after the wake-up.
    if [[ "${LOCK}" == 1 && -n "${session}" ]]; then
        loginctl lock-session "${session}" >/dev/null 2>&1 || out "  lock: the lock request failed"
        sleep 4
        out "  locked before sleep: $(loginctl show-session "${session}" -p LockedHint --value 2>/dev/null)"
    fi
    mark "cycle ${n}: sleeping for ${seconds} s"
    say "cycle ${n}/${CYCLES}: sleeping for ${seconds} s (wake-up by the alarm clock, do not touch anything)"

    rtcwake -m no -s "${seconds}" >> "${report}" 2>&1 || { say "  could not set the wake-up alarm; stopping"; return 2; }
    sync
    # The same request as the Sleep button: through logind, so that the
    # lock screen and every sleep service run.
    systemctl suspend >> "${report}" 2>&1 || out "  systemctl suspend returned an error"

    # Back when the kernel counts a finished (or failed) sleep.
    while [[ "$(counter success)" == "${ok_before}" && "$(counter fail)" == "${fail_before}" ]]; do
        sleep 1
        waited=$((waited + 1))
        if (( waited > seconds + 240 )); then
            out "  the computer did not sleep, or this script was not woken, within $((seconds + 240)) s"
            result="FAIL"
            break
        fi
    done
    mark "cycle ${n}: running again"
    out "  back at $(date --iso-8601=seconds), $(( $(date +%s) - start_epoch )) s after the start (sleep was ${seconds} s)"
    if [[ "$(counter fail)" != "${fail_before}" ]]; then
        result="FAIL"
        out "  the kernel reports a FAILED sleep: step $(cat /sys/power/suspend_stats/last_failed_step 2>/dev/null), device $(cat /sys/power/suspend_stats/last_failed_dev 2>/dev/null), errno $(cat /sys/power/suspend_stats/last_failed_errno 2>/dev/null)"
    fi

    t="$(time_until 30 kwin_answers)" || result="FAIL"
    out "  KWin answers after: ${t}"
    if [[ -e /usr/lib/systemd/user/selvara-shell.service ]]; then
        t="$(time_until 30 shell_answers)" || result="FAIL"
        out "  shell answers after: ${t}"
    fi
    if [[ -n "${session}" && "$(loginctl show-session "${session}" -p LockedHint --value 2>/dev/null)" == yes ]]; then
        t="$(time_until 20 greeter_up)" || result="FAIL"
        out "  the lock screen was up after: ${t}"
    else
        out "  the session was not locked after the wake-up (LockedHint no)"
    fi
    if [[ -e /proc/driver/nvidia/version ]] && have nvidia-smi; then
        if timeout 20 nvidia-smi -L >/dev/null 2>&1; then
            out "  nvidia-smi answers"
        else
            out "  nvidia-smi does NOT answer within 20 s"
            result="FAIL"
        fi
    fi
    tone_stop
    out "  pipewire: $(as_user systemctl --user is-active pipewire.service 2>&1), wireplumber: $(as_user systemctl --user is-active wireplumber.service 2>&1)"
    have nmcli && out "  network: $(nmcli -t -f STATE,CONNECTIVITY general 2>&1)"
    out "  kernel sleep counters: success $(counter success), fail $(counter fail)"

    section "cycle ${n}: kernel lines" bash -c "journalctl -k --no-pager -o short-precise --since '${start_iso}' | grep -v -E 'audit:' | tail -n 400"
    section "cycle ${n}: warnings and errors" journalctl --no-pager -o short-precise -p warning --since "${start_iso}"
    section "cycle ${n}: sleep services, KWin, lock screen, shell, sound, network" bash -c "journalctl --no-pager -o short-precise --since '${start_iso}' | grep -i -E 'sleep|suspend|resume|nvidia|kwin|kscreenlocker|selvara|plasmashell|powerdevil|pipewire|wireplumber|NetworkManager|logind' | tail -n 400"

    if [[ "${UNLOCK}" == 1 && -n "${session}" ]]; then
        loginctl unlock-session "${session}" >/dev/null 2>&1 || true
        sleep 3
        if [[ "$(loginctl show-session "${session}" -p LockedHint --value 2>/dev/null)" == yes ]]; then
            out "  unlock: the session is still locked 3 s after the unlock request"
            result="FAIL"
        fi
    fi
    out "  RESULT cycle ${n}: ${result}"
    say "  cycle ${n}: ${result}"
    sync
    [[ "${result}" == PASS ]]
}

# --- main -------------------------------------------------------------------------

out "Sleep and wake report, $(date -R), host $(hostname), user ${user}"
out "script: $(realpath "$0") ($(sha256sum "$0" | cut -c1-16))"
out "mode: $([[ "${collect_only}" == 1 ]] && echo 'collect only (--collect)' || echo "${CYCLES} cycles, sleeps ${sleeps[*]} s, media ${MEDIA}, lock ${LOCK}, unlock ${UNLOCK}, refresh ${REFRESH:-unchanged}, NVIDIA console switch $([[ "${NVIDIA_NO_VT:-0}" == 1 ]] && echo off || echo on)")"

say "Writing ${report}"
say "Collecting the setup..."
setup_sections
previous_boot_sections

if [[ "${collect_only}" == 0 ]]; then
    if [[ -e /sys/class/power_supply/AC/online || -e /sys/class/power_supply/ACAD/online ]]; then
        if grep -qx 0 /sys/class/power_supply/AC*/online 2>/dev/null; then
            say "The computer runs on battery: plug it in and run the script again."
            exit 1
        fi
    fi
    if [[ -z "$(graphical_session || true)" ]]; then
        say "No desktop session of ${user} found: run the script from a terminal in your desktop."
        exit 1
    fi
    if [[ -n "${REFRESH:-}" ]]; then
        restore_modes="$(display_modes | tr '\n' ' ')"
        wanted="$(display_modes "${REFRESH}" | tr '\n' ' ')"
        out "displays: ${restore_modes:-unknown} now; for the test: ${wanted:-unknown}"
        # shellcheck disable=SC2086
        [[ -z "${wanted}" ]] || kscreen ${wanted} >> "${report}" 2>&1 || out "  setting the refresh rate failed"
        sleep 3
        out "displays during the test: $(display_modes | tr '\n' ' ')"
    fi
    if [[ "${NVIDIA_NO_VT:-0}" == 1 && -e /proc/driver/nvidia/suspend ]]; then
        for unit in suspend hibernate; do
            mkdir -p "/run/systemd/system/nvidia-${unit}.service.d"
            printf '[Service]\nExecStart=\nExecStart=/usr/bin/logger -t suspend "nvidia-%s.service without the console switch (sleep-check)"\nExecStart=/bin/sh -c "echo %s > /proc/driver/nvidia/suspend"\n' \
                "${unit}" "${unit}" > "/run/systemd/system/nvidia-${unit}.service.d/sleep-check-no-vt.conf"
        done
        systemctl daemon-reload
        out "experiment: NVIDIA's sleep service without the switch to console 63 (drop-ins in /run, removed at the end)"
        section "nvidia-suspend.service for the test" systemctl cat nvidia-suspend.service
    fi
    say "Starting ${CYCLES} cycles in 10 seconds. Save your work; do not touch the computer until it says Done."
    sleep 10
    passed=0
    failed=0
    for ((i = 1; i <= CYCLES; i++)); do
        seconds="${sleeps[$(( (i - 1) % ${#sleeps[@]} ))]}"
        if run_cycle "${i}" "${seconds}"; then
            passed=$((passed + 1))
        else
            status=$?
            failed=$((failed + 1))
            (( status != 2 )) || break
        fi
        sleep 10
    done
    out ""
    out "===== summary ====="
    say "cycles: ${passed} passed, ${failed} failed, of ${CYCLES}"
fi

section "this start: sleep, wake and graphics lines" bash -c 'journalctl -b --no-pager -o short-precise | grep -i -E "PM: |suspend|resume|sleep|wake|nvidia|NVRM|Xid|drm|kwin|kscreenlocker|selvara-shell|plasmashell|gpu|hung|blocked for more|watchdog|segfault|dumped core|lockup" | tail -n 4000'
section "this start: kernel log" dmesg -T
section "this start: the user's session services" journalctl --no-pager -o short-precise -b "_UID=${uid}" -n 3000
section "crashes in this and the previous start" bash -c 'coredumpctl list --no-pager --since "-2d" 2>/dev/null || echo "no coredumpctl"'
section "Xorg log (only for an X11 session)" bash -c "cat '${home}/.local/share/xorg/Xorg.0.log' /var/log/Xorg.0.log 2>/dev/null | tail -n 400 || true"

if [[ -e /proc/driver/nvidia/version && "${NO_BUG_REPORT:-0}" != 1 ]] && have nvidia-bug-report.sh; then
    say "Running nvidia-bug-report.sh (about a minute)..."
    (cd "${work}" && timeout 300 nvidia-bug-report.sh --output-file "${work}/nvidia-bug-report.log" >/dev/null 2>&1) || true
    if [[ -s "${work}/nvidia-bug-report.log.gz" ]]; then
        out ""
        out "===== nvidia-bug-report.sh ====="
        zcat "${work}/nvidia-bug-report.log.gz" >> "${report}" 2>/dev/null || true
    else
        out "nvidia-bug-report.sh produced no file"
    fi
fi

chown "${user}:" "${report}"
sync
say "Done. Report: ${report} ($(du -h "${report}" | cut -f1))"
