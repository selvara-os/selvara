#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Memory, CPU and wakeups of a shell binary in a throw-away session on this
# computer: its own virtual KWin, D-Bus session and XDG folders, with invented
# settings. Nothing of the session of whoever runs this is read or changed,
# and nothing is installed.
#
# Usage: shell-isolated.sh OUT [SHELL_BINARY]
# Environment: SETTLE (s before the sample, 60), PERIOD (s of the idle sample,
# 30), QML (extra QML import path, e.g. an unpacked design package), STEP (a
# command run inside the session after the first sample, followed by a second
# sample), RC (extra lines appended to the shell's settings file),
# SOFTWARE=1 (Mesa software rendering), SHELL_ENV (NAME=VALUE words),
# KWIN_PERF=1 (KWin writes its per-frame statistics, CSV, into OUT),
# WORK (a session directory of an earlier run: its caches stay warm),
# PREFIX (words put before the shell, for example "heaptrack -o FILE").
set -euo pipefail

OUT="${1:?usage: $0 OUT [SHELL_BINARY]}"
BIN="${2:-/usr/bin/selvara-shell}"
mkdir -p "${OUT}"
OUT="$(cd "${OUT}" && pwd)"

if [[ -z "${SHELL_ISOLATED_INNER:-}" ]]; then
    work="${WORK:-$(mktemp -d "${TMPDIR:-/tmp}/shiso.XXXXXX")}"
    mkdir -p "${work}/config" "${work}/cache" "${work}/data" "${work}/state" "${work}/home/Desktop"
    run="$(mktemp -d "${work}/run.XXXXXX")"
    printf 'An invented note.\n' > "${work}/home/Desktop/notes.txt"
    cp /usr/share/color-schemes/SelvaraOSDark.colors "${work}/config/kdeglobals"
    {
        printf '[Appearance]\nAnimationLevel=Full\n\n[Dock]\nStyle=taskbar\nTaskbarLayout=true\nIconSize=76\n\n[Island]\nEnabled=true\nAlwaysShow=true\n'
        printf '%s\n' "${RC:-}"
    } > "${work}/config/selvararc"
    mesa=()
    if [[ -n "${SOFTWARE:-}" ]]; then
        mesa=(__EGL_VENDOR_LIBRARY_FILENAMES=/usr/share/glvnd/egl_vendor.d/50_mesa.json LIBGL_ALWAYS_SOFTWARE=1
            MESA_LOADER_DRIVER_OVERRIDE=kms_swrast GBM_ALWAYS_SOFTWARE=1 GBM_BACKENDS_PATH="${work}/gbm")
        # Only Mesa's buffer backend, also on a computer whose card brings
        # its own.
        mkdir -p "${work}/gbm"
        ln -sf "/usr/lib/$(uname -m)-linux-gnu/gbm/dri_gbm.so" "${work}/gbm/dri_gbm.so"
    fi
    # A bus that can start nothing: no service folders, so no portal, no
    # daemon of the desktop is ever started by a test.
    printf '<busconfig><type>session</type><listen>unix:dir=/tmp</listen><policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>\n' > "${work}/bus.conf"
    status=0
    setsid --wait env -i PATH="${PATH}" LANG=C.UTF-8 HOME="${work}/home" \
        XDG_CONFIG_HOME="${work}/config" XDG_CACHE_HOME="${work}/cache" XDG_DATA_HOME="${work}/data" \
        XDG_STATE_HOME="${work}/state" XDG_RUNTIME_DIR="${run}" XDG_CURRENT_DESKTOP=KDE \
        XDG_SESSION_TYPE=wayland DESKTOP_SESSION=selvara XDG_MENU_PREFIX=plasma- KDE_FULL_SESSION=true KDE_SESSION_VERSION=6 \
        SHELL_ISOLATED_INNER="${work}" SETTLE="${SETTLE:-60}" PERIOD="${PERIOD:-30}" QML="${QML:-}" \
        STEP="${STEP:-}" KWIN_PERF="${KWIN_PERF:-}" PREFIX="${PREFIX:-}" SHELL_ENV="${SHELL_ENV:-}" "${mesa[@]}" \
        dbus-run-session --config-file="${work}/bus.conf" -- "$(realpath "${BASH_SOURCE[0]}")" "${OUT}" "${BIN}" || status=$?
    echo "session files: ${work}"
    exit "${status}"
fi

sample() {
    local name="$1" pid="$2" t
    cat "/proc/${pid}/smaps_rollup" > "${OUT}/${name}.rollup"
    awk '/^[0-9a-f]+-/{n=$6==""?"[anon]":$6} /^Pss:/{p[n]+=$2} END{for(n in p) print p[n], n}' "/proc/${pid}/smaps" | sort -rn > "${OUT}/${name}.maps"
    : > "${OUT}/${name}.t0"
    : > "${OUT}/${name}.t1"
    for t in /proc/"${pid}"/task/*; do
        printf '%s|%s|%s\n' "${t##*/}" "$(cat "${t}/comm")" "$(awk '/ctxt_switches/{n+=$2}END{print n}' "${t}/status")" >> "${OUT}/${name}.t0"
    done
    local c0 c1 f0 f1
    c0="$(awk '{print $14+$15}' "/proc/${pid}/stat")"
    f0="$(grep -c 'frame rendered' "${OUT}/shell.log" || true)"
    sleep "${PERIOD}"
    c1="$(awk '{print $14+$15}' "/proc/${pid}/stat")"
    f1="$(grep -c 'frame rendered' "${OUT}/shell.log" || true)"
    for t in /proc/"${pid}"/task/*; do
        printf '%s|%s|%s\n' "${t##*/}" "$(cat "${t}/comm")" "$(awk '/ctxt_switches/{n+=$2}END{print n}' "${t}/status")" >> "${OUT}/${name}.t1"
    done
    awk -F'|' -v s="${PERIOD}" 'NR==FNR{a[$1]=$3;next} ($1 in a) && $3>a[$1]{printf "%.1f %s %s\n",($3-a[$1])/s,$1,$2}' \
        "${OUT}/${name}.t0" "${OUT}/${name}.t1" | sort -rn > "${OUT}/${name}.wakeups"
    {
        awk '/^(Pss|Private_Dirty|Pss_Anon):/{printf "%s %.1f MB  ",$1,$2/1024}' "${OUT}/${name}.rollup"
        awk -v a="${c0}" -v b="${c1}" -v s="${PERIOD}" -v hz="$(getconf CLK_TCK)" 'BEGIN{printf "CPU %.2f %%  ",(b-a)/hz/s*100}'
        awk '{n+=$1}END{printf "wakeups %.1f/s  ",n}' "${OUT}/${name}.wakeups"
        printf 'threads %s  frames %s\n' "$(awk '/^Threads/{print $2}' "/proc/${pid}/status")" "$((f1 - f0))"
    } | tee "${OUT}/${name}.summary"
}

export WAYLAND_DISPLAY=selvara-test-iso
(
    cd "${OUT}"
    exec env ${KWIN_PERF:+KWIN_LOG_PERFORMANCE_DATA=1} KWIN_WAYLAND_NO_PERMISSION_CHECKS=1 KWIN_SCREENSHOT_NO_PERMISSION_CHECKS=1 \
        kwin_wayland --virtual --width 1920 --height 1080 --socket "${WAYLAND_DISPLAY}" --no-lockscreen > kwin.log 2>&1
) &
kwin=$!
for _ in $(seq 50); do
    [[ -S "${XDG_RUNTIME_DIR}/${WAYLAND_DISPLAY}" ]] && break
    sleep 0.2
done
extra=()
read -r -a extra <<< "${SHELL_ENV}" || true
prefix=()
read -r -a prefix <<< "${PREFIX}" || true
env QT_QPA_PLATFORM=wayland MALLOC_ARENA_MAX=2 QT_QUICK_CONTROLS_STYLE=org.selvara.controls \
    QT_LOGGING_RULES='qt.scenegraph.time.renderloop=true' ${QML:+QML_IMPORT_PATH="${QML}"} "${extra[@]}" \
    "${prefix[@]}" "${BIN}" > "${OUT}/shell.log" 2>&1 &
started=$!
shell="${started}"
sleep "${SETTLE}"
# Behind a prefix the shell is a child of what was started.
if [[ -n "${PREFIX}" ]]; then
    shell="$(pgrep -g 0 -x "$(basename "${BIN}")" | head -n 1)" || shell="${started}"
fi
sample idle "${shell}"
if [[ -n "${STEP}" ]]; then
    SHELL_PID="${shell}" OUT_DIR_STEP="${OUT}" bash -c "${STEP}" > "${OUT}/step.log" 2>&1 || echo "step failed"
    sample after "${shell}"
fi
kill "${shell}" "${kwin}" 2>/dev/null || true
sleep 1
# Whatever the private bus started goes with it.
trap '' TERM
kill -TERM 0 2>/dev/null || true
