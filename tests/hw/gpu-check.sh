#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Real-hardware check of graphics, video decoding and power (Nightly 3,
# Block 2 items 9, 10, 11, 13, 21, 25) for the computers a VM cannot stand
# in for: Davide's RTX 3050 desktop (i7-10700F) and the Dell M6800 (Intel
# HD 4600 + NVIDIA Kepler). Run it as the user inside the desktop session,
# from a terminal; nothing is installed and nothing is sent anywhere.
#
#   bash gpu-check.sh [SECONDS]     (default 30 seconds of video decoding)
#
# Writes ~/selvara-gpu-check-<date>.txt with:
#   - the graphics cards, the driver bound to each, the card the desktop
#     runs on (KWin's renderer) and the switcheroo view of hybrid laptops
#   - vainfo per render node (which VA driver answers, which codecs decode)
#   - vulkaninfo --summary
#   - a decoding test: a generated 1080p H.264 sample (and HEVC where the
#     VA driver lists it) played with ffmpeg twice, on the CPU and with
#     VA-API, with the CPU time each run used
#   - with an NVIDIA card in offload mode: the GL renderer with and without
#     the offload variables (__NV_PRIME_RENDER_OFFLOAD, verified in
#     NVIDIA's README chapter "PRIME Render Offload")
#   - the CPU frequency driver, its mode, governor and energy preference
#     per power profile (power-profiles-daemon), and thermald
#   - the suspend backend (mem_sleep: s2idle or deep) and Secure Boot state
#     with the driver key's state
# Tools: ffmpeg, vainfo, vulkaninfo, glxinfo or eglinfo, powerprofilesctl,
# mokutil, switcherooctl; a missing one leaves a note in the file.
set -euo pipefail

seconds="${1:-30}"
[[ "${seconds}" =~ ^[0-9]+$ ]] || { echo "usage: $0 [SECONDS]" >&2; exit 2; }
out="${HOME}/selvara-gpu-check-$(date +%Y%m%d-%H%M%S).txt"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
echo "writing ${out} (takes about $(( seconds * 4 / 60 + 1 )) minutes)"
exec > "${out}" 2>&1

have() { command -v "$1" >/dev/null 2>&1; }
section() { printf '\n== %s ==\n' "$1"; }
note_missing() { printf '(not available: %s)\n' "$1"; }

section "system"
grep -E '^(PRETTY_NAME|VERSION)=' /etc/os-release || true
uname -r
lscpu | grep -E '^(Model name|CPU\(s\)|Thread|Core)' || true
grep -E '^MemTotal' /proc/meminfo

section "graphics cards"
for dev in /sys/bus/pci/devices/*; do
    case "$(cat "${dev}/class")" in 0x03*) ;; *) continue ;; esac
    drv=none
    [[ -e "${dev}/driver" ]] && drv="$(basename "$(readlink -f "${dev}/driver")")"
    printf '%s %s:%s driver=%s boot_vga=%s runtime_pm=%s\n' "${dev##*/}" \
        "$(cut -c3- "${dev}/vendor")" "$(cut -c3- "${dev}/device")" "${drv}" \
        "$(cat "${dev}/boot_vga" 2>/dev/null || echo '?')" \
        "$(cat "${dev}/power/runtime_status" 2>/dev/null || echo '?')"
    lspci -s "${dev##*/}" 2>/dev/null || true
done
[[ -r /proc/driver/nvidia/version ]] && head -n 1 /proc/driver/nvidia/version
if [[ -x /usr/libexec/selvara/gpu-detect ]]; then
    /usr/libexec/selvara/gpu-detect
fi
section "hybrid graphics (switcheroo-control)"
if have switcherooctl; then switcherooctl list || true; else note_missing switcherooctl; fi

section "renderer of the desktop and of offloaded apps"
if have glxinfo; then
    glxinfo -B 2>&1 | grep -E 'OpenGL renderer|OpenGL vendor|OpenGL version' || true
    if lsmod | grep -q '^nvidia '; then
        echo "-- with NVIDIA offload variables:"
        __NV_PRIME_RENDER_OFFLOAD=1 __GLX_VENDOR_LIBRARY_NAME=nvidia glxinfo -B 2>&1 \
            | grep -E 'OpenGL renderer|OpenGL vendor' || true
    fi
elif have eglinfo; then
    eglinfo -B 2>&1 | grep -E 'OpenGL.*renderer|driver' | head -n 8 || true
else
    note_missing "glxinfo / eglinfo"
fi
journalctl --user -b -u plasma-kwin_wayland.service --no-pager -q 2>/dev/null \
    | grep -iE 'renderer|egl|gbm|drm' | head -n 20 || true

section "video decoding drivers (vainfo per render node)"
nodes=(/dev/dri/renderD*)
if have vainfo; then
    for node in "${nodes[@]}"; do
        [[ -e "${node}" ]] || continue
        echo "-- ${node}"
        timeout 20 vainfo --display drm --device "${node}" 2>&1 \
            | grep -E 'Driver version|vainfo:|VAProfile.*VAEntrypointVLD|error' || true
    done
else
    note_missing vainfo
fi

section "Vulkan"
if have vulkaninfo; then
    timeout 30 vulkaninfo --summary 2>&1 | grep -E 'deviceName|driverName|driverInfo|apiVersion|deviceType|ERROR' || true
else
    note_missing vulkaninfo
fi

# CPU seconds (user + system) a command used: the children time of this
# (sub)shell before and after it.
cpu_seconds() {
    local start end pid="${BASHPID}"
    start="$(awk '{ print $14 + $15 + $16 + $17 }' "/proc/${pid}/stat")"
    "$@" >/dev/null 2>&1 || echo "(the run failed: $*)" >&2
    end="$(awk '{ print $14 + $15 + $16 + $17 }' "/proc/${pid}/stat")"
    awk -v s="${start}" -v e="${end}" -v hz="$(getconf CLK_TCK)" 'BEGIN { printf "%.1f", (e - s) / hz }'
}

section "decoding test (${seconds} s of 1080p video, CPU seconds used; less is better)"
if have ffmpeg; then
    node="${nodes[0]}"
    # A sample made here: no download. testsrc2 at 1080p30, a few codecs.
    ffmpeg -loglevel error -f lavfi -i "testsrc2=size=1920x1080:rate=30" -t "${seconds}" \
        -c:v libx264 -pix_fmt yuv420p -preset veryfast "${work}/h264.mp4"
    codecs=(h264)
    if ffmpeg -hide_banner -encoders 2>/dev/null | grep -q libx265 \
        && timeout 20 vainfo --display drm --device "${node}" 2>/dev/null | grep -q 'VAProfileHEVCMain.*VLD'; then
        ffmpeg -loglevel error -f lavfi -i "testsrc2=size=1920x1080:rate=30" -t "${seconds}" \
            -c:v libx265 -pix_fmt yuv420p -preset veryfast "${work}/hevc.mp4"
        codecs+=(hevc)
    fi
    for codec in "${codecs[@]}"; do
        file="${work}/${codec}.mp4"
        cpu="$(cpu_seconds ffmpeg -loglevel error -re -i "${file}" -f null -)"
        printf '%s on the CPU: %s CPU seconds\n' "${codec}" "${cpu}"
        if [[ -e "${node}" ]]; then
            cpu="$(cpu_seconds ffmpeg -loglevel error -hwaccel vaapi -hwaccel_device "${node}" \
                -hwaccel_output_format vaapi -re -i "${file}" -f null -)"
            printf '%s with VA-API on %s: %s CPU seconds\n' "${codec}" "${node}" "${cpu}"
        fi
        if lsmod | grep -q '^nvidia '; then
            cpu="$(cpu_seconds ffmpeg -loglevel error -hwaccel cuda -re -i "${file}" -f null -)"
            printf '%s with NVDEC (cuda): %s CPU seconds\n' "${codec}" "${cpu}"
        fi
    done
    echo "Browser check by hand: play a 1080p and a 4K YouTube video for one minute each and note the CPU use in System Monitor."
else
    note_missing ffmpeg
fi

section "CPU frequency and power profiles"
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver 2>/dev/null || echo "(no cpufreq)"
for status in /sys/devices/system/cpu/intel_pstate/status /sys/devices/system/cpu/amd_pstate/status; do
    [[ -r "${status}" ]] && printf '%s: %s\n' "${status}" "$(cat "${status}")"
done
if have powerprofilesctl; then
    original="$(powerprofilesctl get 2>/dev/null || echo balanced)"
    for profile in power-saver balanced performance; do
        if powerprofilesctl set "${profile}" 2>/dev/null; then
            sleep 1
            printf '%s: governor=%s epp=%s\n' "${profile}" \
                "$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo '?')" \
                "$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo 'none')"
        else
            printf '%s: not offered on this computer\n' "${profile}"
        fi
    done
    powerprofilesctl set "${original}" 2>/dev/null || true
    powerprofilesctl list 2>&1 | grep -E 'Driver|^\*|^  [a-z]' || true
else
    note_missing powerprofilesctl
fi
printf 'thermald: %s\n' "$(systemctl is-active thermald 2>/dev/null || true)"

section "suspend and Secure Boot"
printf 'mem_sleep: %s\n' "$(cat /sys/power/mem_sleep 2>/dev/null || echo '?')"
printf 'states: %s\n' "$(cat /sys/power/state 2>/dev/null || echo '?')"
if [[ -d /sys/firmware/efi ]]; then
    if have mokutil; then
        mokutil --sb-state 2>&1 | head -n 1
        [[ -r /var/lib/dkms/mok.pub ]] && mokutil --test-key /var/lib/dkms/mok.pub 2>&1 | head -n 1
    else
        note_missing mokutil
    fi
else
    echo "legacy BIOS start: no Secure Boot"
fi
journalctl -b -k --no-pager -q 2>/dev/null | grep -iE 'PM: suspend|ACPI: PM|s2idle|nvidia.*(suspend|resume)' | tail -n 20 || true

echo
echo "Done. Send this file: ${out}"
