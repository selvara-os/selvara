#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
#
# SLEEP TEST (version 2): does the computer come back after a long sleep?
#
# What to do
#   1. Save your work and close what you do not need. Plug in the charger.
#   2. Open a terminal, go to the folder with this file and type:
#
#          sudo bash sleep-check-v2.sh
#
#      and your password. The computer goes to sleep after 15 seconds, the
#      normal way (as when you pick Sleep in the menu), and the screen locks.
#   3. Leave it alone for 45 minutes (longer is fine). Do not close the lid.
#   4. Wake it the way you usually do: press a key or the power button
#      briefly, or move the mouse. Unlock with your password.
#   5. The terminal asks one question ("Did the screen come back by
#      itself?"). Answer y or n and press Enter. It then writes a report,
#      sleep-report-v2-<date>.txt, in your home folder (about a minute).
#      Send that file back.
#
# If the computer does not come back (black screen, nothing reacts)
#   Hold the power button for about 10 seconds until it switches off. Switch
#   it on again, log in, open a terminal in the same folder and type:
#
#          sudo bash sleep-check-v2.sh --collect
#
#   It collects what the computer wrote before it froze into the report
#   file. Send that file back.
#
# A freeze from earlier (not the last start): give its start ID, e.g.
#
#          sudo bash sleep-check-v2.sh --collect 62736122dfc3417585055580bfb98568
#
#   ("journalctl --list-boots" lists the IDs with their dates.)
#
# Options (put them before "bash", e.g. sudo MINUTES=60 CYCLES=2 bash ...):
#   MINUTES=45   the shortest sleep that counts; waking earlier is noted
#   CYCLES=1     sleeps in a row (each one waits for you to wake it)
#   --debug-on   (run without sudo, then log out and in) asks KWin to write
#                the details of every display change (Qt logging category
#                kwin_wayland_drm, KWin 6.3.6); --debug-off removes it
#
# How it sleeps: the same call as the Sleep entry of the menu (logind's
# Suspend, made by the user of the desktop, not by root), with the lock
# screen engaging by itself through logind's PrepareForSleep (the script
# does not lock first). No wake-up alarm: you wake it, by key, mouse,
# power button or lid. It works on any systemd system with KDE Plasma or
# SelvaraOS; SelvaraOS-only checks are skipped elsewhere.
# The bash -c snippets are expanded by the inner shell on purpose.
# shellcheck disable=SC2016
set -euo pipefail

MINUTES="${MINUTES:-45}"
CYCLES="${CYCLES:-1}"
[[ "${MINUTES}" =~ ^[0-9]+$ && "${CYCLES}" =~ ^[1-9][0-9]*$ ]] || { echo "MINUTES and CYCLES must be numbers" >&2; exit 2; }

mode=run
collect_boot=-1
case "${1:-}" in
    --collect)
        mode=collect
        # A start named by its ID (journalctl --list-boots), e.g. one that
        # froze earlier than the last one.
        if [[ -n "${2:-}" ]]; then
            [[ "${2}" =~ ^[0-9a-f]{32}$ ]] || { echo "the start ID has 32 characters 0-9 and a-f (see: journalctl --list-boots)" >&2; exit 2; }
            collect_boot="$2"
        fi
        ;;
    --debug-on|--debug-off) mode="${1#--}" ;;
    "") ;;
    -h|--help) sed -n '4,53p' "$0"; exit 0 ;;
    *) echo "unknown option: $1 (use --collect, --debug-on, --debug-off or nothing)" >&2; exit 2 ;;
esac

# KWin's display details: a Qt logging rule, read when KWin starts.
if [[ "${mode}" == debug-on || "${mode}" == debug-off ]]; then
    [[ "$(id -u)" != 0 ]] || { echo "Run --debug-on and --debug-off without sudo." >&2; exit 1; }
    ini="${XDG_CONFIG_HOME:-${HOME}/.config}/QtProject/qtlogging.ini"
    mkdir -p "$(dirname "${ini}")"
    touch "${ini}"
    sed -i '/^kwin_wayland_drm\.debug=/d' "${ini}"
    if [[ "${mode}" == debug-on ]]; then
        grep -q '^\[Rules\]' "${ini}" || printf '[Rules]\n' >> "${ini}"
        sed -i '/^\[Rules\]/a kwin_wayland_drm.debug=true' "${ini}"
        echo "Display details are on from the next login. Log out, log in, then run: sudo bash $0"
    else
        echo "Display details are off from the next login."
    fi
    exit 0
fi

if [[ "$(id -u)" != 0 ]]; then
    echo "Type it with sudo in front: sudo bash $0${1:+ $1}" >&2
    exit 1
fi
user="${SUDO_USER:-}"
if [[ -z "${user}" || "${user}" == root ]]; then
    echo "Run it with sudo from your own account, in a terminal of your desktop." >&2
    exit 1
fi
uid="$(id -u "${user}")"
home="$(getent passwd "${user}" | cut -d: -f6)"
runtime="/run/user/${uid}"
state="${home}/.cache/sleep-check-v2.state"

report="${home}/sleep-report-v2-$(date +%Y%m%d-%H%M%S).txt"
: > "${report}"
chown "${user}:" "${report}"
trap 'chown "${user}:" "${report}" 2>/dev/null || true' EXIT

out() { printf '%s\n' "$*" >> "${report}"; }
say() { printf '%s\n' "$*"; out "$*"; }
have() { command -v "$1" >/dev/null 2>&1; }
mark() { logger -t sleep-check-v2 -- "$*" 2>/dev/null || true; }

section() {
    local title="$1"
    shift
    {
        printf '\n===== %s =====\n' "${title}"
        printf '$ %s\n' "$*"
        timeout 180 "$@" 2>&1 || printf '(exit %s)\n' "$?"
    } >> "${report}"
    sync "${report}" 2>/dev/null || sync
}

as_user() {
    runuser -u "${user}" -- env XDG_RUNTIME_DIR="${runtime}" \
        DBUS_SESSION_BUS_ADDRESS="unix:path=${runtime}/bus" "$@"
}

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

counter() { cat "/sys/power/suspend_stats/$1" 2>/dev/null || echo 0; }

# Seconds until a check passes, or "not within LIMIT s".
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
        sleep 0.5
    done
}

kwin_answers() { as_user timeout 3 busctl --user --timeout=2 call org.kde.KWin /KWin org.kde.KWin activeOutputName; }
shell_answers() {
    as_user systemctl --user is-active --quiet selvara-shell.service || return 1
    as_user timeout 3 busctl --user --timeout=2 call org.kde.plasmashell /org/kde/osdService org.freedesktop.DBus.Introspectable Introspect
}
# By its command line: the process name is cut to 15 characters.
greeter_up() { pgrep -u "${user}" -f 'kscreenlocker_greet( |$)' >/dev/null; }
network_up() { nmcli -t -f STATE general 2>/dev/null | grep -q '^connected'; }

setup_sections() {
    section "date and versions" bash -c 'date -R; uname -a; cat /etc/os-release; cat /proc/cmdline'
    section "hardware" bash -c 'lspci -nnk 2>/dev/null | grep -A4 -E "VGA|3D|Display"; free -m; swapon --show; cat /sys/class/dmi/id/sys_vendor /sys/class/dmi/id/product_name /sys/class/dmi/id/product_version /sys/class/dmi/id/bios_version /sys/class/dmi/id/bios_date 2>/dev/null; ls /sys/class/power_supply/ 2>/dev/null'
    section "sleep modes and counters" bash -c 'echo "mem_sleep: $(cat /sys/power/mem_sleep)"; grep -r . /sys/power/suspend_stats/ 2>/dev/null'
    section "sleep and lid settings" bash -c 'systemd-analyze cat-config systemd/sleep.conf 2>/dev/null | grep -v "^#" | grep -v "^$"; systemd-analyze cat-config systemd/logind.conf 2>/dev/null | grep -v "^#" | grep -v "^$"; ls -l /usr/lib/systemd/system-sleep/ /etc/systemd/system-sleep/ 2>/dev/null; systemctl cat systemd-suspend.service 2>/dev/null | grep -v "^#"'
    section "what can block or delay sleep" systemd-inhibit --list --no-pager
    section "lock screen and power settings" bash -c "cat /etc/xdg/kscreenlockerrc '${home}/.config/kscreenlockerrc' '${home}/.config/powerdevilrc' '${home}/.config/QtProject/qtlogging.ini' 2>/dev/null"
    section "where NVIDIA saves video memory" bash -c 'findmnt -T /tmp -o TARGET,FSTYPE,SIZE,AVAIL; findmnt -T /var/tmp -o TARGET,FSTYPE,SIZE,AVAIL'
    if [[ -e /proc/driver/nvidia/version ]]; then
        section "NVIDIA driver" bash -c 'cat /proc/driver/nvidia/version; grep -E "PreserveVideo|TemporaryFile|DynamicPower|S0ix|EnableGpuFirmware" /proc/driver/nvidia/params; for f in /proc/driver/nvidia/gpus/*/power; do echo "$f:"; cat "$f"; done; grep -rH -E "nvidia|NVreg" /etc/modprobe.d /usr/lib/modprobe.d 2>/dev/null | grep -v "^/etc/nvidia"; for u in nvidia-suspend nvidia-resume nvidia-hibernate; do printf "%s: %s\n" "$u" "$(systemctl is-enabled $u.service 2>&1)"; done'
    fi
    section "displays" runuser -u "${user}" -- env XDG_RUNTIME_DIR="${runtime}" DBUS_SESSION_BUS_ADDRESS="unix:path=${runtime}/bus" WAYLAND_DISPLAY="${WAYLAND_DISPLAY:-wayland-0}" bash -c 'kscreen-doctor -o 2>/dev/null | sed "s/\x1b\[[0-9;]*m//g" | grep -E "^Output|enabled|disabled|connected|Geometry|Modes:|Vrr|HDR" | cut -c1-200'
    section "sessions" bash -c 'for s in $(loginctl list-sessions --no-legend | awk "{print \$1}"); do loginctl show-session "$s" -p Id -p Name -p Type -p Remote -p State -p LockedHint -p VTNr 2>/dev/null | paste -sd" "; done'
}

# Everything from START to now (or to the end of the previous start).
journal_sections() {
    local boot="$1" since="$2" label="$3"
    section "${label}: kernel log" journalctl -k -b "${boot}" --no-pager -o short-precise --since "${since}"
    section "${label}: sleep, wake, display, lock screen, shell, sound, network" bash -c "journalctl -b '${boot}' --no-pager -o short-precise --since '${since}' | grep -i -E 'PM: |suspend|resume|sleep|wake|nvidia|NVRM|Xid|drm|kwin|kscreenlocker|selvara|plasmashell|powerdevil|pipewire|wireplumber|pulseaudio|NetworkManager|logind|lid|power key|gpu|hung|blocked for more|segfault|dumped core|commit failed|output config' | grep -v -E '^.{30,60}kernel:  ' | tail -n 6000"
    section "${label}: warnings and errors" bash -c "journalctl -b '${boot}' --no-pager -o short-precise -p warning --since '${since}' | grep -v -E 'kernel:  |kernel: (RIP|RSP|RAX|RDX|RBP|R10|R13|CS|CR2|Code|Modules linked|Hardware name|PKRU|Call Trace|<TASK>|</TASK>|---\[ end)' | tail -n 4000"
    section "${label}: the last 400 lines" journalctl -b "${boot}" --no-pager -o short-precise -n 400
}

finish() {
    section "crashes" bash -c 'coredumpctl list --no-pager --since "-1d" 2>/dev/null || echo "no coredumpctl"'
    chown "${user}:" "${report}"
    sync
    say ""
    say "Done. Please send this file: ${report} ($(du -h "${report}" | cut -f1))"
}

out "Sleep report v2, $(date -R), host $(hostname), user ${user}, mode ${mode}"
out "script: $(realpath "$0") ($(sha256sum "$0" | cut -c1-16))"

if [[ "${mode}" == collect ]]; then
    say "Collecting what the computer wrote before it was switched off..."
    setup_sections
    since="2000-01-01 00:00:00"
    if [[ "${collect_boot}" == -1 && -r "${state}" ]]; then
        out "previous run: $(cat "${state}")"
        since="$(sed -n 's/^started=//p' "${state}")"
    fi
    section "starts kept in the journal" journalctl --list-boots --no-pager
    if journalctl -b "${collect_boot}" -n 1 --no-pager >/dev/null 2>&1; then
        journal_sections "${collect_boot}" "${since}" "start ${collect_boot} (the one that froze)"
        section "start ${collect_boot}: the whole journal" journalctl -b "${collect_boot}" --no-pager -o short-precise
    else
        out "the journal of start ${collect_boot} is not kept on this computer"
        say "The journal of that start is not on this computer (see the list of starts in the report)."
    fi
    finish
    exit 0
fi

session="$(graphical_session || true)"
if [[ -z "${session}" ]]; then
    say "No desktop session of ${user} found: run it from a terminal in your desktop."
    exit 1
fi
lock_on_resume="$(as_user kreadconfig6 --file kscreenlockerrc --group Daemon --key LockOnResume --default true 2>/dev/null || echo unknown)"
out "lock on sleep (LockOnResume): ${lock_on_resume}"

say "Collecting the setup..."
setup_sections
started="$(date '+%Y-%m-%d %H:%M:%S')"
printf 'started=%s\ncycles=%s\nminutes=%s\n' "${started}" "${CYCLES}" "${MINUTES}" > "${state}"
chown "${user}:" "${state}"

all_ok=1
for ((i = 1; i <= CYCLES; i++)); do
    ok_before="$(counter success)"
    fail_before="$(counter fail)"
    out ""
    out "===== sleep ${i} of ${CYCLES} ====="
    say ""
    say "Sleep ${i} of ${CYCLES}: the computer goes to sleep in 15 seconds."
    say "Leave it for at least ${MINUTES} minutes, then wake it with a key, the mouse or the power button."
    sleep 15
    t0="$(date +%s)"
    mark "sleep ${i}: going to sleep through logind as ${user}"
    out "  asleep at $(date --iso-8601=seconds)"
    sync
    # The call of the Sleep entry in the menu (SessionControl::sleep in
    # selvara-shell): logind's Suspend, interactive, from the user.
    if as_user busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager Suspend b true >> "${report}" 2>&1; then
        out "  sleep requested by ${user}, as the menu does"
    else
        # Refused for this terminal (for example a remote login): the same
        # logind call, made by root, so the test still runs.
        out "  the sleep request of ${user} was refused; asking again as root (same logind path)"
        busctl call org.freedesktop.login1 /org/freedesktop/login1 org.freedesktop.login1.Manager Suspend b false >> "${report}" 2>&1 \
            || out "  the sleep request returned an error"
    fi
    while [[ "$(counter success)" == "${ok_before}" && "$(counter fail)" == "${fail_before}" ]]; do
        sleep 1
    done
    t1="$(date +%s)"
    mark "sleep ${i}: running again"
    out "  awake at $(date --iso-8601=seconds), slept about $(( (t1 - t0) / 60 )) minutes"
    if (( t1 - t0 < MINUTES * 60 )); then
        out "  NOTE: woken before ${MINUTES} minutes"
    fi
    if irq="$(cat /sys/power/pm_wakeup_irq 2>/dev/null)" && [[ -n "${irq}" ]]; then
        out "  woken by interrupt ${irq}: $(grep -E "^ *${irq}:" /proc/interrupts | awk '{ print $NF }')"
    fi
    if [[ "$(counter fail)" != "${fail_before}" ]]; then
        all_ok=0
        out "  the kernel reports a FAILED sleep: step $(cat /sys/power/suspend_stats/last_failed_step 2>/dev/null), device $(cat /sys/power/suspend_stats/last_failed_dev 2>/dev/null)"
    fi
    t="$(time_until 60 kwin_answers)" || all_ok=0
    out "  KWin answers after: ${t}"
    if [[ -e /usr/lib/systemd/user/selvara-shell.service ]]; then
        t="$(time_until 60 shell_answers)" || all_ok=0
        out "  shell answers after: ${t}"
    fi
    if [[ "$(loginctl show-session "${session}" -p LockedHint --value 2>/dev/null)" == yes ]]; then
        t="$(time_until 30 greeter_up)" || all_ok=0
        out "  the session is locked; lock screen running after: ${t}"
    else
        out "  the session was NOT locked after the wake-up (lock on sleep: ${lock_on_resume})"
    fi
    have nmcli && { t="$(time_until 90 network_up)" || true; out "  network connected after: ${t} ($(nmcli -t -f STATE,CONNECTIVITY general 2>&1))"; }
    out "  pipewire: $(as_user systemctl --user is-active pipewire.service 2>&1), wireplumber: $(as_user systemctl --user is-active wireplumber.service 2>&1)"
    have wpctl && section "sleep ${i}: sound devices after the wake-up" as_user wpctl status
    if [[ -e /proc/driver/nvidia/version ]] && have nvidia-smi; then
        if timeout 20 nvidia-smi -L >/dev/null 2>&1; then
            out "  nvidia-smi answers"
        else
            out "  nvidia-smi does NOT answer"
            all_ok=0
        fi
    fi
    say "Awake after about $(( (t1 - t0) / 60 )) minutes."
    sync
    if (( i < CYCLES )); then
        say "Unlock, then wait: the next sleep starts by itself."
        sleep 60
    fi
done

answer="(no answer)"
if [[ -t 0 ]]; then
    say ""
    say "Unlock the screen, then answer here."
    read -r -t 1800 -p "Did the screen come back by itself, with nothing strange? (y/n, then Enter) " answer || answer="(no answer within 30 minutes)"
    if [[ "${answer}" =~ ^[nN] ]]; then
        read -r -t 600 -p "What happened? (one line, then Enter) " what || what=""
        out "  person: the screen did NOT come back by itself: ${what}"
    fi
fi
out ""
out "===== summary ====="
out "person's answer: ${answer}"
out "checks: $([[ "${all_ok}" == 1 ]] && echo 'all passed' || echo 'SOME FAILED (see the lines above)')"
say "Collecting the logs..."
journal_sections 0 "${started}" "this start, from the test"
if [[ -e /proc/driver/nvidia/version ]] && have nvidia-bug-report.sh; then
    work="$(mktemp -d)"
    (cd "${work}" && timeout 300 nvidia-bug-report.sh --output-file "${work}/nvidia-bug-report.log" >/dev/null 2>&1) || true
    if [[ -s "${work}/nvidia-bug-report.log.gz" ]]; then
        out ""
        out "===== nvidia-bug-report.sh ====="
        zcat "${work}/nvidia-bug-report.log.gz" >> "${report}" 2>/dev/null || true
    fi
    rm -rf "${work}"
fi
rm -f "${state}"
finish
