#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# How the desktop draws on a real computer (Dell M6800 graphics, Nightly 2):
# which graphics card and driver KWin renders with, the screen's mode and
# scale, the graphics settings that reach KWin, the relevant journal lines
# and, when it was turned on, KWin's own frame timing. Run it as the user,
# inside the session, from a terminal; nothing is sent anywhere.
#   graphics-report.sh            write ~/selvara-graphics-report.txt
#   graphics-report.sh timing-on  KWin logs every frame from the next login
#   graphics-report.sh timing-off stop that and delete the logs
# Frame timing: KWin 6.3 writes "kwin perf statistics <output>.csv" in its
# working directory (the home folder) when KWIN_LOG_PERFORMANCE_DATA=1
# (src/core/renderloop.cpp): per frame the target and real page flip time,
# the render start and end, the refresh duration (all nanoseconds).
set -euo pipefail

conf="${XDG_CONFIG_HOME:-${HOME}/.config}/environment.d/90-kwin-frame-timing.conf"
case "${1:-report}" in
    timing-on)
        mkdir -p "$(dirname "${conf}")"
        printf 'KWIN_LOG_PERFORMANCE_DATA=1\n' > "${conf}"
        echo "Frame timing is on from the next start: restart the computer, log in, use the desktop for a minute where it lags, then run: $0"
        exit 0 ;;
    timing-off)
        rm -f "${conf}" "${HOME}"/kwin\ perf\ statistics\ *.csv
        echo "Frame timing is off from the next start; its logs are deleted."
        exit 0 ;;
    report) ;;
    *) echo "usage: $0 [report|timing-on|timing-off]" >&2; exit 2 ;;
esac

out="${HOME}/selvara-graphics-report.txt"
echo "writing ${out}"
exec > "${out}" 2>&1

section() { printf '\n== %s ==\n' "$1"; }

section "graphics cards (boot_vga 1 = the card that drives the built-in screen)"
for card in /sys/class/drm/card[0-9]; do
    dev="${card}/device"
    driver="none"
    [[ -e "${dev}/driver" ]] && driver="$(basename "$(readlink -f "${dev}/driver")")"
    printf '%s vendor=%s device=%s boot_vga=%s driver=%s\n' "$(basename "${card}")" \
        "$(cat "${dev}/vendor" 2>/dev/null)" "$(cat "${dev}/device" 2>/dev/null)" \
        "$(cat "${dev}/boot_vga" 2>/dev/null || echo -)" "${driver}"
done
lspci -nnk 2>/dev/null | grep -A3 -E 'VGA|3D controller|Display controller' || true

section "KWin"
info="$(qdbus6 org.kde.KWin /KWin supportInformation 2>/dev/null || true)"
printf '%s\n' "${info}" | grep -E '^(Operation Mode|Compositing Type|OpenGL (vendor|renderer|version) string|OpenGL platform interface|Driver|GPU class|Mesa version|Linux kernel version|Name|Enabled|Geometry|Scale|Refresh Rate|Adaptive Sync):' || echo "no answer from KWin"
printf 'blur effect loaded: %s\n' "$(printf '%s\n' "${info}" | grep -qx 'blur' && echo yes || echo no)"
printf '%s\n' "${info}" | sed -n '/^blur:/,/^$/p'

section "screens"
kscreen-doctor -o 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' || true

section "Mesa"
dpkg-query -W -f='${Package} ${Version}\n' libgl1-mesa-dri mesa-libgallium libegl-mesa0 libgbm1 2>/dev/null || true
ls -l /usr/lib/x86_64-linux-gnu/dri/crocus_dri.so /usr/lib/x86_64-linux-gnu/dri/iris_dri.so 2>&1 || true
ls /usr/share/glvnd/egl_vendor.d/ 2>/dev/null || true

section "graphics settings in the session (KWIN_EFFECTS_FORCE_ANIMATIONS is ours, anything else is unexpected)"
# KWin runs with extra privileges, so its own environment cannot be read:
# it gets the session manager's.
systemctl --user show-environment 2>/dev/null \
    | grep -E '^(KWIN_|MESA_|LIBGL_|GALLIUM_|DRI_PRIME|__GLX|__EGL|EGL_|QT_QUICK|QSG_)' || echo "(none)"
sed -n '/^\[Appearance\]/,/^$/p;/^\[Graphics\]/,/^$/p' "${XDG_CONFIG_HOME:-${HOME}/.config}/selvararc" 2>/dev/null || true

section "drivers log"
tail -n 20 /var/log/selvara-drivers.log 2>/dev/null || true

section "KWin journal (this start)"
journalctl --user -b -u plasma-kwin_wayland.service -o short-monotonic --no-pager 2>/dev/null \
    | grep -i -E 'llvmpipe|software|renderer|egl|gbm|drm|atomic|pageflip|main thread|hang|fail|error' | tail -n 60 || true

section "kernel graphics messages (this start)"
journalctl -k -b -o short-monotonic --no-pager 2>/dev/null | grep -i -E 'i915|nouveau|drm|gpu hang' | tail -n 60 || true

section "frame timing"
shopt -s nullglob
logs=("${HOME}"/kwin\ perf\ statistics\ *.csv)
if (( ${#logs[@]} == 0 )); then
    echo "not recorded (run: $0 timing-on, then restart)"
fi
for log in "${logs[@]}"; do
    echo "${log}"
    # Frames over the last 60 seconds of the log. Late: shown more than half
    # a refresh after the time KWin aimed for (a dropped frame). Render:
    # from the start of the frame on the processor to the end on the
    # graphics card.
    python3 -I - "${log}" <<'PY'
import csv, sys
rows = []
with open(sys.argv[1]) as f:
    for row in csv.DictReader(f):
        try:
            rows.append({k: int(v) for k, v in row.items()})
        except (TypeError, ValueError):
            pass
rows = [r for r in rows if r["pageflip timestamp"] > 0]
if not rows:
    print("no frames")
    sys.exit()
end = rows[-1]["pageflip timestamp"]
rows = [r for r in rows if r["pageflip timestamp"] >= end - 60e9]
render = sorted((r["render end"] - r["render start"]) / 1e6 for r in rows)
late = sum(1 for r in rows if r["pageflip timestamp"] - r["target pageflip timestamp"] > r["refresh duration"] / 2)
pick = lambda q: render[min(len(render) - 1, int(len(render) * q))]
print(f"frames {len(rows)} in the last minute, refresh {1e9 / rows[-1]['refresh duration']:.1f} Hz")
print(f"render time ms: median {pick(0.5):.2f}, p95 {pick(0.95):.2f}, max {render[-1]:.2f}")
print(f"late frames: {late} ({100 * late / len(rows):.1f} %)")
PY
done

echo
echo "written to ${out}"
