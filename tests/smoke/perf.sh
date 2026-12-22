# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# shellcheck shell=bash
# Performance checks of make smoke (ADR-0158), sourced by smoke.sh, which
# provides vm, session, guest, key, check and OUT. The dev VM is the
# reference profile: 4 GB of RAM and 2 cores (build/config.env). Every
# metric is compared with its budget in perf-budgets.env; one over budget
# fails its check. The measurements go to ${OUT}/perf.txt.

PERF_DIR="$(dirname "${BASH_SOURCE[0]}")"
# shellcheck source=perf-budgets.env
. "${PERF_DIR}/perf-budgets.env"

# Seconds since the guest booted, the clock of the journal's
# short-monotonic output.
guest_uptime() {
    vm "cut -d' ' -f1 /proc/uptime"
}

# Waits for the shell's "desktop shown" line logged after a given guest
# uptime and prints its uptime.
wait_desktop_shown() {
    local since="$1" deadline=$((SECONDS + 180)) shown
    while (( SECONDS < deadline )); do
        # The system journal of this boot, read as root: a user outside the
        # adm group (the installed test system's) sees only part of its own
        # journal, and an older line gave a negative start-up time.
        shown="$(vm "sudo journalctl -b SYSLOG_IDENTIFIER=${SHELL_APP} -o short-monotonic --no-pager -n 200 2>/dev/null | grep 'desktop shown' | sed -E 's/^\\[ *([0-9.]+)\\].*/\\1/' | awk -v t=${since} '\$1 + 0 > t + 0' | tail -n1")"
        if [[ -n "${shown}" ]]; then
            printf '%s\n' "${shown}"
            return 0
        fi
        sleep 1
    done
    return 1
}

record_metric() {
    local name="$1" value="$2" budget="$3" unit="$4"
    printf '%-28s %8s %-3s budget %s\n' "${name}" "${value}" "${unit}" "${budget}" | tee -a "${OUT}/perf.txt"
    python3 -c "import sys; sys.exit(0 if float(sys.argv[1]) <= float(sys.argv[2]) else 1)" "${value}" "${budget}"
}

# From the login manager's start to every shell surface on screen, with
# automatic login: what a user waits for after the boot menu.
check_perf_startup() {
    local t0 shown startup
    # The old session must be gone first: a new one that starts while its
    # KWin is still stopping is refused by systemd ("transaction is
    # destructive"), which is a property of this test, not of start-up.
    vm "sudo systemctl stop sddm" || return 1
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u); for _ in \$(seq 60); do systemctl --user is-active --quiet plasma-kwin_wayland.service ${SHELL_APP}.service || exit 0; sleep 0.5; done; exit 1" \
        || { echo "the previous session did not end within 30 s"; return 1; }
    t0="$(guest_uptime)"
    vm "sudo systemctl start sddm" || return 1
    shown="$(wait_desktop_shown "${t0}")" || { echo "no 'desktop shown' line"; return 1; }
    startup="$(python3 -c "import sys; print(round(float(sys.argv[2]) - float(sys.argv[1]), 1))" "${t0}" "${shown}")"
    # Let the session settle before the next checks use it.
    sleep 20
    guest enable >/dev/null 2>&1
    record_metric "session start-up" "${startup}" "${PERF_BUDGET_STARTUP_S}" s
}

# Memory in use and the shell's share of it, one minute after start-up.
check_perf_idle_memory() {
    local used shell
    sleep 40
    used="$(vm "awk '/MemTotal/ {t=\$2} /MemAvailable/ {a=\$2} END {print int((t-a)/1024)}' /proc/meminfo")"
    shell="$(vm "awk '/^Pss:/ {print int(\$2/1024)}' /proc/\$(pgrep -o -x ${SHELL_APP})/smaps_rollup")"
    record_metric "idle memory in use" "${used}" "${PERF_BUDGET_IDLE_MEM_MB}" MB &&
        record_metric "shell memory (PSS)" "${shell}" "${PERF_BUDGET_SHELL_PSS_MB}" MB
}

# The shell's CPU use over 30 idle seconds, in percent of one core.
check_perf_idle_cpu() {
    local ticks cpu
    ticks="$(vm "pid=\$(pgrep -o -x ${SHELL_APP}); a=\$(awk '{print \$14+\$15}' /proc/\$pid/stat); sleep 30; b=\$(awk '{print \$14+\$15}' /proc/\$pid/stat); echo \$a \$b \$(getconf CLK_TCK)")"
    # "start end ticks-per-second", split into words on purpose.
    cpu="$(python3 -c "import sys; a, b, hz = map(int, sys.argv[1].split()); print(round((b - a) * 100 / (hz * 30), 1))" "${ticks}")"
    record_metric "shell idle CPU" "${cpu}" "${PERF_BUDGET_SHELL_IDLE_CPU_PCT}" %
}

# Clicks the centre of a shell control with the real pointer, so the click
# travels the whole input path (needed for the input latency probe; an
# accessibility "press" bypasses it).
click_control() {
    local x y
    read -r x y <<<"$(control_center "$1")" || return 1
    [[ -n "${y}" ]] || return 1
    "${DEVVM}" pointer "${x}" "${y}"
    # A measured click waits for the hover animation under the pointer to
    # come to rest, so the recording sees only what the click starts.
    if [[ -n "${2:-}" ]]; then
        sleep 1.2
        seen_mark "$2"
    else
        sleep 0.3
    fi
    "${DEVVM}" click
}

# The host time of an input for the screen recording (seen.py): written
# just before the input command is sent.
seen_mark() {
    printf '%s %s\n' "$1" "$(date +%s.%N)" >>"${OUT}/seen-marks.txt"
}

# Prints the screen position of the centre of a shell control (x y). The
# accessibility extents are in window coordinates; the top bar and the
# popups start at the top left of the screen, the dock is a surface along
# the bottom edge as wide as the screen.
control_center() {
    local extents x y w h window_h
    extents="$(guest extents "$1")" || return 1
    read -r x y w h <<<"$(printf '%s\n' "${extents}" | tr '\t' ' ' | awk '{print $(NF-3), $(NF-2), $(NF-1), $NF}')"
    if [[ "$1" == Dock/* ]]; then
        window_h="$(guest extents Dock | tr '\t' ' ' | awk '{print $NF}')" || return 1
        y=$((y + ${DEVVM_RESOLUTION#*x} - window_h))
    fi
    echo "$((x + w / 2)) $((y + h / 2))"
}

# The animations of the shell, one phase each, with the shell's frame
# timing log (qt.scenegraph.time.renderloop) and our probe (shell.perf,
# ADR-0172) on for this check only:
#   - frame pacing: per phase, the intervals between frames of the busiest
#     window, the one animating, inside its bursts of frames;
#   - main thread blocked: the longest time the main thread could not run
#     its event loop outside the animations (no frame started then), so
#     waiting on disk, network or D-Bus shows and the render thread's
#     backpressure during an animation does not;
#   - main thread work per frame: polish (layout, delegates) plus running
#     the animations, the main thread's own share of each frame;
#   - input latency: from a real click or key press to the first frame
#     synchronised after it.
PERF_PHASES=(idle launcher dock control-center spotlight notification island clipboard)
check_perf_frames() {
    local t0 shown phase
    local -A start
    # The dock sweeps with magnification on, its most demanding animation
    # (a wave that follows the pointer); off by default, so the hover lift
    # alone would leave the dock with little to draw (ADR-0416).
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Dock --key Magnification 1.6" || return 1
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u); systemctl --user set-environment QT_LOGGING_RULES='qt.scenegraph.time.renderloop=true;shell.perf.debug=true'" || return 1
    t0="$(guest_uptime)"
    session "systemctl --user restart ${SHELL_APP}.service"
    shown="$(wait_desktop_shown "${t0}")"
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u); systemctl --user unset-environment QT_LOGGING_RULES"
    [[ -n "${shown}" ]] || { echo "the shell did not start"; return 1; }
    sleep 10
    guest enable >/dev/null 2>&1
    "${DEVVM}" pointer "$(( ${DEVVM_RESOLUTION%x*} / 2 ))" "$(( ${DEVVM_RESOLUTION#*x} / 2 ))"

    start[idle]="$(guest_uptime)"
    sleep 8

    # The screen as the user sees it, for the times to the first visible
    # frame and to rest (ADR-0416).
    : >"${OUT}/seen-marks.txt"
    "${DEVVM}" record "${OUT}/screen" 120 2>"${OUT}/screen.log" &
    local recorder=$!
    sleep 1

    start[launcher]="$(guest_uptime)"
    click_control "Dock/Applications" launcher
    sleep 2
    seen_mark launcher-close
    key esc
    sleep 2

    # Along the dock and back, at a hand's pace, from its first item to
    # the Trash.
    local first last
    first="$(control_center "Dock/Applications")" && last="$(control_center "Dock/Trash")" || return 1
    start[dock]="$(guest_uptime)"
    seen_mark dock
    "${DEVVM}" pointer ${first}
    "${DEVVM}" pointer-sweep ${first} ${last} 1.5
    "${DEVVM}" pointer-sweep ${last} ${first} 1.5
    seen_mark dock-leave
    "${DEVVM}" pointer "$(( ${DEVVM_RESOLUTION%x*} / 2 ))" "$(( ${DEVVM_RESOLUTION#*x} / 2 ))"
    sleep 1
    seen_mark other

    start[control-center]="$(guest_uptime)"
    click_control "Top Bar/Control Center"
    sleep 2
    key esc
    sleep 2

    start[spotlight]="$(guest_uptime)"
    key alt-spc
    sleep 2
    key s
    sleep 0.6
    key e
    sleep 0.6
    key t
    sleep 2
    key esc
    sleep 2

    start[notification]="$(guest_uptime)"
    session "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify smoke 0 dialog-information 'Frame pacing' 'A notification slides in.' '[]' '{}' 5000" >/dev/null
    sleep 4

    start[island]="$(guest_uptime)"
    session "busctl --user call org.kde.plasmashell /org/kde/osdService org.kde.osdService volumeChanged i 40" >/dev/null
    sleep 4

    start[clipboard]="$(guest_uptime)"
    click_control "Top Bar/Clipboard" clipboard
    sleep 2
    seen_mark clipboard-close
    key esc
    sleep 2
    seen_mark end
    start[end]="$(guest_uptime)"
    kill -INT "${recorder}" 2>/dev/null
    wait "${recorder}"

    vm "journalctl --user -b -u ${SHELL_APP} -o short-monotonic --no-pager --since=-5min | grep -E 'syncAndRender: (start|frame rendered)|Frame prepared|main thread blocked|input latency|animations (started|stopped)'" >"${OUT}/frames.log"
    # Back to a shell without the timing log, magnification as before.
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Dock --key Magnification --delete"
    vm "sed -i '/^Magnification\\[\\\$d\\]\$/d' ~/.config/${DISTRO_ID}rc"
    session "systemctl --user restart ${SHELL_APP}.service"

    local bounds=()
    for phase in "${PERF_PHASES[@]}" end; do
        bounds+=("${phase}=${start[${phase}]}")
    done
    # The phases' start times next to the log, for a closer look later.
    printf '%s\n' "${bounds[@]}" >"${OUT}/phases.txt"
    python3 - "${OUT}/frames.log" "${bounds[@]}" >"${OUT}/frames.txt" <<'PY'
import bisect
import re
import sys
from collections import defaultdict

path, *bounds = sys.argv[1:]
marks = [(name, float(value)) for name, value in (b.split("=") for b in bounds)]
phases = [(marks[i][0], marks[i][1], marks[i + 1][1]) for i in range(len(marks) - 1)]

def phase_of(when):
    for name, start, end in phases:
        if start <= when < end:
            return name
    return None

frame_re = re.compile(r"^\[\s*([0-9.]+)\].*\[window (0x[0-9a-f]+)\].*elapsed since last call: (\d+) ms")
prepared_re = re.compile(r"^\[\s*([0-9.]+)\].*Frame prepared, polish=(\d+) ms, lock=\d+ ms, blockedForSync=\d+ ms, animations=(\d+) ms")
stall_re = re.compile(r"^\[\s*([0-9.]+)\].*main thread blocked (\d+) ms")
anim_re = re.compile(r"^\[\s*([0-9.]+)\].*animations (started|stopped)")
input_re = re.compile(r"^\[\s*([0-9.]+)\].*input latency (press|key) ([0-9.]+) ms")
frames = defaultdict(lambda: defaultdict(list))
# Animation periods of the shell (start, end), from its animation driver.
periods = []
frame_times = []
work = defaultdict(list)
stalls = []
inputs = defaultdict(list)
for line in open(path):
    if m := frame_re.match(line):
        when = float(m.group(1))
        frame_times.append(when)
        if (name := phase_of(when)):
            frames[name][m.group(2)].append((when, int(m.group(3))))
    elif m := prepared_re.match(line):
        if (name := phase_of(float(m.group(1)))):
            # The main thread's own work for a frame: item polish (layout,
            # delegate creation) and running the animations.
            work[name].append(int(m.group(2)) + int(m.group(3)))
    elif m := anim_re.match(line):
        when = float(m.group(1))
        if m.group(2) == "started":
            periods.append([when, None])
        elif periods and periods[-1][1] is None:
            periods[-1][1] = when
    elif m := stall_re.match(line):
        stalls.append((float(m.group(1)), int(m.group(2))))
    elif m := input_re.match(line):
        if (name := phase_of(float(m.group(1)))):
            inputs[name].append(float(m.group(3)))

# Frame pacing counts the frames of animations only: an interval counts
# when the frame before it started while an animation of the shell ran
# (from its animation driver, ADR-0416) and the frame after it came while
# it ran or right after its end. A frame drawn when nothing moves
# (a blinking text cursor, a clock) follows an idle gap that is not a
# stutter; the gap after an animation's last frame does not count either.
for period in periods:
    if period[1] is None:
        period[1] = float("inf")

# The frame that ends an interval belongs to the same animation when it
# comes within FINAL_FRAME_S of the animation's end (the frame that shows
# its last value); a later one is the next idle frame.
FINAL_FRAME_S = 0.1

def animating(window_frames):
    return [interval for (previous, _), (when, interval) in zip(window_frames, window_frames[1:])
            if any(start <= previous <= end and when <= end + FINAL_FRAME_S for start, end in periods)]

# While a window animates, the main thread also waits for the render
# thread to take each frame (backpressure, part of the frame pacing): a
# block counts as a stall only outside the animations, when no frame was
# started within the block or the 50 ms after it.
frame_times.sort()
def outside_animation(end, blocked):
    start = end - blocked / 1000
    i = bisect.bisect_left(frame_times, start)
    return i >= len(frame_times) or frame_times[i] > end + 0.05

outside = defaultdict(list)
for end, blocked in stalls:
    if (name := phase_of(end)) and outside_animation(end, blocked):
        outside[name].append(blocked)

# name frames p95 longest stall work input(max, or -1)
for name, _, _ in phases:
    windows = frames[name]
    intervals = sorted(animating(max(windows.values(), key=lambda v: len(animating(v))))) if windows else []
    p95 = intervals[min(len(intervals) - 1, int(len(intervals) * 0.95))] if intervals else 0
    longest = intervals[-1] if intervals else 0
    stall = max(outside[name], default=0)
    busiest = max(work[name], default=0)
    latency = max(inputs[name], default=-1)
    print(f"{name} {len(intervals)} {p95} {longest} {stall} {busiest} {latency}")
PY
    cat "${OUT}/frames.txt"
    local count p95 longest stall work latency ok=0 upper budget
    while read -r phase count p95 longest stall work latency; do
        upper="${phase^^}"
        upper="${upper//-/_}"
        if [[ "${phase}" != idle ]] && (( count == 0 )); then
            # No animation frames (or a shell without the probe's
            # animation periods): the pacing fails, the rest is measured.
            echo "${phase}: no animation frames recorded"
            ok=1
        elif [[ "${phase}" != idle ]]; then
            budget="PERF_BUDGET_${upper}_P95_MS"
            record_metric "${phase} frame interval p95" "${p95}" "${!budget}" ms || ok=1
            budget="PERF_BUDGET_${upper}_MAX_MS"
            if [[ -n "${!budget:-}" ]]; then
                record_metric "${phase} longest frame gap" "${longest}" "${!budget}" ms || ok=1
            fi
        fi
        budget="PERF_BUDGET_${upper}_STALL_MS"
        record_metric "${phase} main thread blocked" "${stall}" "${!budget:-${PERF_BUDGET_STALL_MS}}" ms || ok=1
        budget="PERF_BUDGET_${upper}_WORK_MS"
        record_metric "${phase} main thread work per frame" "${work}" "${!budget:-${PERF_BUDGET_FRAME_WORK_MS}}" ms || ok=1
        if [[ "${latency}" != -1 ]]; then
            budget="PERF_BUDGET_${upper}_INPUT_MS"
            record_metric "${phase} input to frame" "${latency}" "${!budget:-${PERF_BUDGET_INPUT_MS}}" ms || ok=1
        fi
    done <"${OUT}/frames.txt"

    # What the user sees (ADR-0416): from the input to the first visibly
    # changed frame and to the animation at rest, and the pacing of the
    # dock's magnification as seen, from the screen recording.
    local name first settled seen_p95 seen_frames
    python3 -I "${PERF_DIR}/seen.py" "${OUT}/screen" "${OUT}/seen-marks.txt" >"${OUT}/seen.txt" || { echo "no screen recording"; return 1; }
    cat "${OUT}/seen.txt"
    while read -r name first settled seen_p95 seen_frames; do
        case "${name}" in
            recorder)
                record_metric "screen recording longest gap" "${first}" "${PERF_BUDGET_SEEN_RECORDER_GAP_MS}" ms || ok=1
                ;;
            launcher | clipboard)
                upper="${name^^}"
                budget="PERF_BUDGET_SEEN_${upper}_FIRST_MS"
                record_metric "${name} first frame seen" "${first}" "${!budget}" ms || ok=1
                budget="PERF_BUDGET_SEEN_${upper}_SETTLED_MS"
                record_metric "${name} at rest" "${settled}" "${!budget}" ms || ok=1
                ;;
            launcher-close | clipboard-close)
                upper="${name^^}"
                upper="${upper//-/_}"
                budget="PERF_BUDGET_SEEN_${upper}_SETTLED_MS"
                record_metric "${name} at rest" "${settled}" "${!budget}" ms || ok=1
                ;;
            dock)
                record_metric "dock pacing seen p95" "${seen_p95}" "${PERF_BUDGET_SEEN_DOCK_P95_MS}" ms || ok=1
                ;;
        esac
        # Nothing visible changed at all: the input did not reach the shell.
        if [[ "${name}" != recorder && "${name}" != other && "${first}" == -1 ]]; then
            echo "${name}: nothing changed on screen"
            ok=1
        fi
    done <"${OUT}/seen.txt"
    return "${ok}"
}

# The memory settings for 4 GB machines are in place (ADR-0173, ADR-0418):
# swap in compressed RAM of the size of the memory first and, on an
# installed system, a swap file below it; reclaim tuned for it; the
# working-set protection of the multi-generational LRU; systemd-oomd
# relieving swap only under user.slice and the session's memory pressure
# at 75% for 30 s; the desktop's own units omitted and kept out of swap.
check_memory_setup() {
    local out
    out="$(session "awk 'NR > 1 {print \$1, \$2, \$3 * 1024, \$5}' /proc/swaps | tr '\\n' ';'; echo; \
        cat /sys/block/zram0/comp_algorithm /proc/sys/vm/swappiness /proc/sys/vm/page-cluster /sys/kernel/mm/lru_gen/min_ttl_ms; \
        awk '/MemTotal/ {print \$2 * 1024}' /proc/meminfo; \
        systemctl is-active systemd-oomd.service; \
        systemctl show -P ManagedOOMSwap -- -.slice; \
        systemctl show -P ManagedOOMSwap user.slice; \
        systemctl show -P ManagedOOMMemoryPressureLimit user@\$(id -u).service; \
        systemctl show -P ManagedOOMMemoryPressureDurationUSec user@\$(id -u).service; \
        systemctl --user show -P ManagedOOMPreference ${SHELL_APP}.service plasma-kwin_wayland.service plasma-ksmserver.service; \
        systemctl --user show -P MemorySwapMax ${SHELL_APP}.service plasma-kwin_wayland.service plasma-ksmserver.service")" || return 1
    printf '%s\n' "${out}"
    python3 - "${out}" <<'PY'
import sys
lines = [line for line in sys.argv[1].splitlines() if line.strip()]
swaps, algos, swappiness, cluster, ttl, mem, oomd, rootswap, userswap, limit, duration, *rest = lines
prefs, swapmax = rest[:3], rest[3:]
problems = []
devices = [s.split() for s in swaps.split(";") if s.strip()]
zram = [d for d in devices if d[0] == "/dev/zram0"]
if not zram or zram[0][1] != "partition":
    problems.append(f"no zram0 swap in {swaps}")
else:
    name, kind, size, priority = zram[0]
    if abs(int(size) - int(mem)) > int(mem) * 0.02:
        problems.append(f"zram0 is {size} bytes, memory {mem}")
    if priority != "100":
        problems.append(f"zram0 has priority {priority}, not 100")
# The swap file of an installed system (the live session has none).
for name, kind, size, priority in (d for d in devices if d[0] != "/dev/zram0"):
    if name != "/swap/swapfile" or priority != "10":
        problems.append(f"swap {name} with priority {priority}, not /swap/swapfile at 10")
if "[zstd]" not in algos:
    problems.append(f"zram0 compresses with {algos}")
for label, value, want in (("swappiness", swappiness, "180"), ("page-cluster", cluster, "0"),
                           ("lru_gen min_ttl_ms", ttl, "1000"), ("systemd-oomd", oomd, "active"),
                           ("-.slice ManagedOOMSwap", rootswap, "auto"),
                           ("user.slice ManagedOOMSwap", userswap, "kill"),
                           ("user@ ManagedOOMMemoryPressureLimit", limit, "75%"),
                           ("user@ ManagedOOMMemoryPressureDurationUSec", duration, "30s")):
    value = value.strip()
    # systemctl show prints a pressure limit as a fraction of 2^32.
    if want.endswith("%") and value.isdigit():
        value = f"{round(int(value) * 100 / 2**32)}%"
    if value != want:
        problems.append(f"{label} is {value}, not {want}")
if prefs != ["omit"] * 3:
    problems.append(f"ManagedOOMPreference of the desktop units: {prefs}")
if swapmax != [str(192 * 1024 * 1024)] * 3:
    problems.append(f"MemorySwapMax of the desktop units: {swapmax}")
print("\n".join(problems) or "memory setup as in ADR-0173 and ADR-0418")
sys.exit(1 if problems else 0)
PY
}

# Memory runs out (ADR-0173): with Files, Settings and a terminal open, an
# application keeps allocating until something ends it. The desktop must
# keep answering within budget while that happens, systemd-oomd (or, last,
# the kernel) must end that application and nothing of the desktop, and
# the shell must answer at once again afterwards.
check_perf_memory_pressure() {
    local shell_before kwin_before shell_after kwin_after result t0 app
    vm "cat > ${GUEST_DIR}/memtest.py" <"${PERF_DIR}/memtest.py" || return 1
    shell_before="$(session "systemctl --user show -P MainPID ${SHELL_APP}.service")"
    kwin_before="$(session "systemctl --user show -P MainPID plasma-kwin_wayland.service")"
    for app in org.kde.dolphin "${DISTRO_ID}-settings" org.kde.konsole; do
        session "systemd-run --user --quiet --collect --slice=app.slice --unit=app-smoke-open-${app} gtk-launch ${app}.desktop" >/dev/null 2>&1 \
            || session "systemd-run --user --quiet --collect --slice=app.slice --unit=app-smoke-open-${app} kioclient exec /usr/share/applications/${app}.desktop" >/dev/null 2>&1
    done
    sleep 15
    t0="$(vm "date '+%Y-%m-%d %H:%M:%S'")"
    result="$(timeout 400 "${DEVVM}" ssh "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0; python3 -I ${GUEST_DIR}/memtest.py ${PERF_MEMORY_TIMEOUT_S}")" || { echo "memtest did not finish"; return 1; }
    printf '%s\n' "${result}" | tee "${OUT}/memory.json"
    vm "sudo journalctl --no-pager -o short-monotonic --since='${t0}' | grep -E 'systemd-oomd|Out of memory|oom-kill|Killed process'" | tee "${OUT}/memory-kills.log" || true
    shell_after="$(session "systemctl --user show -P MainPID ${SHELL_APP}.service")"
    kwin_after="$(session "systemctl --user show -P MainPID plasma-kwin_wayland.service")"
    # Close what the test opened.
    session "for u in \$(systemctl --user list-units --plain --no-legend 'app-smoke-*' | awk '{print \$1}'); do systemctl --user stop \"\$u\"; done; pkill -x dolphin; pkill -x konsole; pkill -x ${DISTRO_ID}-settings" >/dev/null 2>&1 || true

    local ok=0 ended p95 max recovery
    [[ "${shell_before}" == "${shell_after}" ]] || { echo "the shell was restarted (${shell_before} -> ${shell_after})"; ok=1; }
    [[ "${kwin_before}" == "${kwin_after}" ]] || { echo "KWin was restarted (${kwin_before} -> ${kwin_after})"; ok=1; }
    read -r ended p95 max recovery < <(python3 -c 'import json, sys; r = json.loads(sys.argv[1]); print(r["ended_after_s"] if r["ended_after_s"] is not None else -1, r["p95_ms"], r["max_ms"], r["recovery_max_ms"])' "${result}")
    if [[ "${ended}" == -1 ]]; then
        echo "nothing ended the application within ${PERF_MEMORY_TIMEOUT_S} s"
        ok=1
    fi
    grep -q 'systemd-oomd' "${OUT}/memory-kills.log" || echo "note: systemd-oomd did not act; see memory-kills.log"
    record_metric "low memory: answer p95" "${p95}" "${PERF_BUDGET_MEMORY_P95_MS}" ms || ok=1
    record_metric "low memory: longest answer" "${max}" "${PERF_BUDGET_MEMORY_MAX_MS}" ms || ok=1
    record_metric "low memory: answer afterwards" "${recovery}" "${PERF_BUDGET_MEMORY_RECOVERY_MS}" ms || ok=1
    return "${ok}"
}

# Start time of our own apps (ADR-0172): from the start command to the
# first frame the app begins to draw (Qt's render-loop log), cold (with
# the file cache dropped, as after a boot) and warm (started again right
# after closing).
OWN_APPS=(settings welcome)
check_perf_app_launch() {
    local app binary kind unit t0 first ms ok=0 upper budget run
    # Unit names unique to this run: the journal of the boot keeps earlier
    # runs under the same names.
    run="$(date +%s)"
    for app in "${OWN_APPS[@]}"; do
        binary="${DISTRO_ID}-${app}"
        upper="${app^^}"
        for kind in cold warm; do
            unit="app-smoke-launch-${app}-${kind}-${run}"
            session "pkill -x ${binary}; systemctl --user stop app-smoke-launch-${app}-cold-${run}.service" >/dev/null 2>&1 || true
            sleep 2
            if [[ "${kind}" == cold ]]; then
                vm "sync; echo 3 | sudo tee /proc/sys/vm/drop_caches >/dev/null" || return 1
            fi
            t0="$(guest_uptime)"
            session "systemd-run --user --quiet --collect --unit=${unit} --slice=app.slice \
                --setenv=QT_LOGGING_RULES=qt.scenegraph.time.renderloop=true \
                --setenv=WAYLAND_DISPLAY=wayland-0 /usr/bin/${binary}" || { echo "${binary} did not start"; ok=1; continue; }
            first=""
            for _ in $(seq 60); do
                first="$(vm "journalctl --user -b -u ${unit} -o short-monotonic --no-pager 2>/dev/null | grep -m1 'syncAndRender: start' | sed -E 's/^\\[ *([0-9.]+)\\].*/\\1/'")"
                [[ -n "${first}" ]] && break
                sleep 0.5
            done
            [[ -n "${first}" ]] || { echo "${binary}: no frame within 30 s"; ok=1; continue; }
            ms="$(python3 -c "import sys; print(round((float(sys.argv[2]) - float(sys.argv[1])) * 1000))" "${t0}" "${first}")"
            budget="PERF_BUDGET_${upper}_${kind^^}_MS"
            record_metric "${app} start (${kind})" "${ms}" "${!budget}" ms || ok=1
            sleep 6
            # Welcome opens with its animated greeting: the frame pacing of
            # its first seconds, on the warm start.
            if [[ "${app}" == welcome && "${kind}" == warm ]]; then
                local p95
                p95="$(vm "journalctl --user -b -u ${unit} -o short-monotonic --no-pager" \
                    | python3 -c '
import re, sys
from collections import defaultdict
w = defaultdict(list)
for line in sys.stdin:
    m = re.search(r"\[window (0x[0-9a-f]+)\].*elapsed since last call: (\d+) ms", line)
    if m:
        w[m.group(1)].append(int(m.group(2)))
v = sorted(max(w.values(), key=len)[1:]) if w else [0]
print(v[min(len(v) - 1, int(len(v) * 0.95))])')"
                record_metric "welcome frame interval p95" "${p95}" "${PERF_BUDGET_WELCOME_P95_MS}" ms || ok=1
            fi
        done
        session "systemctl --user stop app-smoke-launch-${app}-warm-${run}.service; pkill -x ${binary}" >/dev/null 2>&1 || true
    done
    return "${ok}"
}

# Restarts the graphical session (autologin) and waits for the shell.
restart_session() {
    vm "sudo systemctl stop sddm" || return 1
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u); for _ in \$(seq 60); do systemctl --user is-active --quiet plasma-kwin_wayland.service ${SHELL_APP}.service || exit 0; sleep 0.5; done; exit 1" || return 1
    local t0
    t0="$(guest_uptime)"
    vm "sudo systemctl start sddm" || return 1
    wait_desktop_shown "${t0}" >/dev/null || return 1
    sleep 10
}

# KWin's own animations (ADR-0172): a window opening and closing, the
# minimize genie and the switch to another desktop, measured from KWin's
# frame log (KWIN_LOG_PERFORMANCE_DATA: target and real page flip and the
# refresh duration of every frame of every output). KWin animates only with
# graphics acceleration; PERF_FORCE_KWIN_ANIMATIONS=1 forces its effects on
# with software rendering too, to measure what they would cost there.
# Per phase: the 95th percentile and the longest interval between page
# flips, and the frames that missed their refresh.
check_perf_kwin_effects() {
    local env="export KWIN_LOG_PERFORMANCE_DATA=1" marks ok=0
    [[ -n "${PERF_FORCE_KWIN_ANIMATIONS:-}" ]] && env+=" KWIN_EFFECTS_FORCE_ANIMATIONS=1"
    # startplasma sources these scripts into the session's environment.
    vm "mkdir -p ~/.config/plasma-workspace/env && echo '${env}' > ~/.config/plasma-workspace/env/smoke-kwin-perf.sh" || return 1
    vm "rm -f \"\$HOME/kwin perf statistics \"*.csv"
    restart_session || { echo "the session did not come back"; return 1; }
    local now="python3 -c 'import time; print(time.monotonic())'"
    marks="$(session "
        ${now}
        systemd-run --user --quiet --collect --unit=app-smoke-kwin-a konsole; sleep 4
        ${now}
        busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s 'Window Close'; sleep 3
        ${now}
        systemd-run --user --quiet --collect --unit=app-smoke-kwin-b konsole; sleep 4
        ${now}
        busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s 'Window Minimize'; sleep 3
        ${now}
        busctl --user call org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager createDesktop us 1 Smoke; sleep 1
        ${now}
        busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s 'Switch to Desktop 2'; sleep 2
        busctl --user call org.kde.kglobalaccel /component/kwin org.kde.kglobalaccel.Component invokeShortcut s 'Switch to Desktop 1'; sleep 2
        ${now}
        systemctl --user stop app-smoke-kwin-b.service
        id=\$(busctl --user get-property org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager desktops | grep -o '\"[0-9a-f-]\{36\}\"' | tail -n1 | tr -d '\"')
        [ -n \"\$id\" ] && busctl --user call org.kde.KWin /VirtualDesktopManager org.kde.KWin.VirtualDesktopManager removeDesktop s \"\$id\"
        true")" || ok=1
    vm "cat \"\$HOME/kwin perf statistics \"*.csv" >"${OUT}/kwin-frames.csv" || ok=1
    vm "rm -f ~/.config/plasma-workspace/env/smoke-kwin-perf.sh"
    session "systemctl --user unset-environment KWIN_LOG_PERFORMANCE_DATA KWIN_EFFECTS_FORCE_ANIMATIONS"
    restart_session || { echo "the session did not come back"; ok=1; }
    vm "rm -f \"\$HOME/kwin perf statistics \"*.csv"
    printf '%s\n' "${marks}" >"${OUT}/kwin-marks.txt"

    # Marks: start of open, close, (second window), minimize, (new desktop),
    # desktop switch, end.
    python3 - "${OUT}/kwin-frames.csv" "${OUT}/kwin-marks.txt" >"${OUT}/kwin-effects.txt" <<'PY'
import csv
import sys

frames_path, marks_path = sys.argv[1:]
marks = [float(line) for line in open(marks_path) if line.strip().replace(".", "", 1).isdigit()]
start_open, start_close, _, start_minimize, _, start_desktop, end = marks
phases = {
    "open": (start_open, start_close),
    "close": (start_close, start_close + 3),
    "minimize": (start_minimize, start_minimize + 3),
    "desktop": (start_desktop, end),
}
flips = []
refresh = []
for row in csv.reader(open(frames_path)):
    if len(row) < 6 or not row[0].isdigit():
        continue
    flips.append(int(row[1]) / 1e9)
    refresh.append(int(row[5]) / 1e6)
interval = sorted(refresh)[len(refresh) // 2] if refresh else 16.7
for name, (start, stop) in phases.items():
    times = [t for t in flips if start <= t < stop]
    gaps = sorted((b - a) * 1000 for a, b in zip(times, times[1:]) if (b - a) * 1000 < 500)
    if not gaps:
        print(f"{name} 0 0 0 0 {interval:.1f}")
        continue
    p95 = gaps[min(len(gaps) - 1, int(len(gaps) * 0.95))]
    missed = sum(1 for g in gaps if g > interval * 1.5)
    print(f"{name} {len(gaps)} {p95:.1f} {gaps[-1]:.1f} {missed} {interval:.1f}")
PY
    cat "${OUT}/kwin-effects.txt"
    [[ -s "${OUT}/kwin-effects.txt" ]] || { echo "no KWin frame data"; return 1; }
    local phase count p95 longest missed interval budget upper
    while read -r phase count p95 longest missed interval; do
        upper="${phase^^}"
        (( count > 0 )) || { echo "${phase}: KWin drew no animation frames"; ok=1; continue; }
        budget="PERF_BUDGET_KWIN_${upper}_P95_MS"
        record_metric "KWin ${phase} frame interval p95" "${p95}" "${!budget}" ms || ok=1
        echo "KWin ${phase}: ${count} intervals, longest ${longest} ms, ${missed} missed refreshes of ${interval} ms"
    done <"${OUT}/kwin-effects.txt"
    return "${ok}"
}
