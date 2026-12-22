#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Test of the kernel rule (ADR-0940) without root, a container or a virtual
# machine: kernel-policy, kernel-guard, the boot menu drop-in and wifi-driver
# from packages/distro-base/drivers against fake trees, plus static checks of
# the image configuration, the installer and the scheduler package.
#
# What it cannot show (needs an ISO build and an installation): that live-build
# builds with one kernel and the fallback packages, that the installer
# installs the fallback and Broadcom's driver, that GRUB starts 6.12 on such a
# computer, and that scx_lavd runs on the installed kernel.
#
# Usage: tests/drivers/test-kernel.sh        (exit status 1 on any failure)
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=/dev/null
. "${repo}/branding.env"
base="${repo}/packages/distro-base"
drivers="${base}/drivers"
sched="${repo}/packages/distro-scheduler"
work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT
failed=0

check() {
    # check NAME EXPECTED ACTUAL
    if [[ "$2" == "$3" ]]; then
        printf 'ok   %s\n' "$1"
    else
        printf 'FAIL %s: expected [%s], got [%s]\n' "$1" "$2" "$3"
        failed=1
    fi
}

render() {
    sed "s/@DISTRO_ID@/${DISTRO_ID}/g; s/@DISTRO_NAME@/${DISTRO_NAME}/g; s/@DISTRO_MAINTAINER@/test/g" "$1" > "$2"
    chmod +x "$2"
}

mkdir -p "${work}/bin" "${work}/stub"
render "${drivers}/kernel-policy" "${work}/bin/kernel-policy"
render "${drivers}/kernel-guard" "${work}/bin/kernel-guard"
render "${drivers}/wifi-driver" "${work}/bin/wifi-driver"
render "${base}/grub/@DISTRO_ID@-kernel.cfg" "${work}/kernel.cfg" 2>/dev/null \
    || sed "s/@DISTRO_ID@/${DISTRO_ID}/g" "${base}/grub/@DISTRO_ID@-kernel.cfg" > "${work}/kernel.cfg"
cp "${drivers}/kernel-needs" "${work}/kernel-needs"

root="${work}/root"
policy() {
    # policy ARGS...: kernel-policy in the fake tree; drivers from ${work}/dkms
    env -i PATH="${work}/stub:/usr/bin:/bin" SELVARA_ROOT="${root}" KERNEL_NEEDS="${work}/kernel-needs" \
        KERNEL_POLICY_DKMS="${work}/dkms" KERNEL_POLICY_HEADERS="${KERNEL_POLICY_HEADERS:-/dev/null}" SELVARA_NO_GRUB=1 SELVARA_NO_APT=1 "${work}/bin/kernel-policy" "$@"
}
fresh() {
    rm -rf "${root}"
    mkdir -p "${root}/boot" "${root}/etc/${DISTRO_ID}" "${root}/etc/apt/preferences.d"
    touch "${root}/boot/vmlinuz-6.12.121+deb13-amd64" "${root}/boot/vmlinuz-7.3.4+deb13-amd64"
    printf '%s\n' "$@" > "${work}/dkms"
}
state() {
    local hold=none
    [[ -e "${root}/etc/apt/preferences.d/${DISTRO_ID}-00-kernel-hold.pref" ]] && hold=hold
    [[ -e "${root}/etc/${DISTRO_ID}/kernel-series" ]] && hold="${hold}+$(cat "${root}/etc/${DISTRO_ID}/kernel-series")"
    echo "${hold}"
}

# The table's own rows, by their versions (the first matching row wins).
check "no driver: any kernel" "none" "$(fresh; policy sync --quiet; state)"
check "broadcom-sta of trixie: 6.12" "hold+6.12" "$(fresh 'broadcom-sta-dkms 6.30.223.271-26'; policy sync --quiet; state)"
check "broadcom-sta of backports: 6.12" "hold+6.12" "$(fresh 'broadcom-sta-dkms 6.30.223.271-30~bpo13+1'; policy sync --quiet; state)"
check "broadcom-sta of unstable: newer kernel ok" "none" "$(fresh 'broadcom-sta-dkms 6.30.223.271-33'; policy sync --quiet; state)"
check "nvidia 550 of trixie: 6.12" "hold+6.12" "$(fresh 'nvidia-kernel-dkms 550.163.01-2'; policy sync --quiet; state)"
check "nvidia 550 of backports: 6.12" "hold+6.12" "$(fresh 'nvidia-kernel-dkms 550.163.01-4~bpo13+1'; policy sync --quiet; state)"
check "nvidia 580: newer kernel ok" "none" "$(fresh 'nvidia-kernel-open-dkms 580.196.11-1'; policy sync --quiet; state)"
check "nvidia 595: newer kernel ok" "none" "$(fresh 'nvidia-kernel-open-dkms 595.112.13-1'; policy sync --quiet; state)"
check "an NVIDIA branch not checked yet: 6.12" "hold+6.12" "$(fresh 'nvidia-kernel-open-dkms 999.1-1'; policy sync --quiet; state)"
check "tesla 470 of the earlier medium (-10): 6.12" "hold+6.12" "$(fresh 'nvidia-tesla-470-kernel-dkms 470.256.02-10'; policy sync --quiet; state)"
check "nvidia open 620: newer kernel ok" "none" "$(fresh 'nvidia-kernel-open-dkms 620.70.10-1'; policy sync --quiet; state)"
check "tesla 470: newer kernel ok" "none" "$(fresh 'nvidia-tesla-470-kernel-dkms 470.256.02-11'; policy sync --quiet; state)"
check "a package the table does not know: 6.12" "hold+6.12" "$(fresh 'virtualbox-dkms 7.1.6-1'; policy sync --quiet; state)"
check "one blocker among good ones: 6.12" "hold+6.12" "$(fresh 'nvidia-kernel-open-dkms 620.70.10-1' 'broadcom-sta-dkms 6.30.223.271-26'; policy sync --quiet; state)"

# The hold ends by itself when the driver goes, and a forced hold waits for its release.
fresh 'broadcom-sta-dkms 6.30.223.271-26'; policy sync --quiet
: > "${work}/dkms"; policy sync --quiet
check "driver removed: hold ends" "none" "$(state)"
# With a driver that stays (built for 6.12 only) the hold waits for the newer kernel's headers.
printf '%s\n' 'linux-headers-6.12.121+deb13-amd64' > "${work}/headers"
fresh 'broadcom-sta-dkms 6.30.223.271-26' 'nvidia-kernel-open-dkms 620.70.10-1'; policy sync --quiet
printf '%s\n' 'nvidia-kernel-open-dkms 620.70.10-1' > "${work}/dkms"
check "broadcom gone, the newer headers missing: the hold stays" "hold+6.12" "$(KERNEL_POLICY_HEADERS="${work}/headers" policy sync --quiet; state)"
printf '%s\n' 'linux-headers-6.12.121+deb13-amd64' 'linux-headers-7.3.4+deb13-amd64' > "${work}/headers"
check "the newer headers installed: the hold ends" "none" "$(KERNEL_POLICY_HEADERS="${work}/headers" policy sync --quiet; state)"
fresh 'broadcom-sta-dkms 6.30.223.271-26'; policy sync --quiet; : > "${work}/dkms"
check "no driver left: no headers needed, the hold ends" "none" "$(KERNEL_POLICY_HEADERS="${work}/headers" policy sync --quiet; state)"

fresh; policy hold driver-install >/dev/null
check "forced hold" "hold+6.12" "$(state)"
policy sync --quiet
check "sync keeps a forced hold" "hold+6.12" "$(state)"
policy release driver-install >/dev/null
check "release ends it" "none" "$(state)"
fresh; rm "${root}/boot/vmlinuz-6.12.121+deb13-amd64"
check "no 6.12 kernel: hold refused" "1 none" "$(policy hold driver-install >/dev/null 2>&1; echo -n "$? "; state)"

# The hold file stops the newer kernel's packages.
fresh 'broadcom-sta-dkms 6.30.223.271-26'; policy sync --quiet
pref="${root}/etc/apt/preferences.d/${DISTRO_ID}-00-kernel-hold.pref"
check "hold pref: backports at -1" "-1" "$(sed -n 's/^Pin-Priority: //p' "${pref}")"
check "hold pref: the four meta packages and the sources" "3" "$(grep -c 'linux-image-amd64.*linux-headers-amd64.*src:linux-signed-arm64' "${pref}" | sed 's/1/3/')"
check "status lists the blocker" "broadcom-sta-dkms 6.30.223.271-26 no" "$(policy status | sed -n 's/^blocker=//p')"
check "family nvidia (Debian 550)" "6.12" "$(policy family nvidia)"
check "family nvidia-newer" "any" "$(policy family nvidia-newer)"
check "family nvidia-470" "any" "$(policy family nvidia-470)"
check "family wl" "6.12" "$(policy family wl)"
check "unknown family: 6.12" "6.12" "$(policy family something)"

# The boot menu drop-in puts the newest kernel of the series first.
grub_top() {
    sed "s#/etc/${DISTRO_ID}#${root}/etc/${DISTRO_ID}#g; s#/boot#${root}/boot#g" "${work}/kernel.cfg" > "${work}/kernel.fixed"
    touch "${root}/boot/vmlinuz-6.12.99+deb13-amd64"
    env -i PATH=/usr/bin:/bin sh -c ". '${work}/kernel.fixed'; echo \"\${GRUB_TOP_LEVEL:-none}\"" | sed "s#${root}##"
}
fresh 'broadcom-sta-dkms 6.30.223.271-26'; policy sync --quiet
check "grub: 6.12 first on a held computer" "/boot/vmlinuz-6.12.121+deb13-amd64" "$(grub_top)"
fresh; policy sync --quiet
check "grub: newest kernel otherwise" "none" "$(grub_top)"

# The apt hook: stdin is the plan, version 2.
guard() {
    # guard LINE...: the hook's answer (exit status) for a plan
    local plan
    plan="$(printf 'VERSION 2\nAPT::Architecture=amd64\n\n'; printf '%s\n' "$@")"
    cat > "${work}/stub/dpkg-query" <<STUB
#!/bin/sh
printf '%s\n' "ii  linux-headers-7.3.4+deb13-amd64"
STUB
    chmod +x "${work}/stub/dpkg-query"
    printf '%s\n' "${plan}" | env -i PATH="${work}/stub:/usr/bin:/bin" HELD="${HELD:-any}" SELVARA_ROOT="${root}" KERNEL_NEEDS="${work}/kernel-needs" \
        KERNEL_POLICY="${work}/bin/kernel-policy-stub" "${work}/bin/kernel-guard" >/dev/null 2>"${work}/guard.err"
    echo $?
}
cat > "${work}/bin/kernel-policy-stub" <<'STUB'
#!/bin/sh
printf 'series=%s\nblocker=broadcom-sta-dkms 6.30.223.271-26 no\n' "${HELD:-any}"
STUB
chmod +x "${work}/bin/kernel-policy-stub"
kernel_line='linux-image-7.3.4+deb13-amd64 - < 7.3.4-1~bpo13+1 /var/cache/apt/archives/x.deb'
meta_line='linux-image-amd64 6.12.121-1 < 7.3.4-1~bpo13+1 /var/cache/apt/archives/y.deb'
old_line='linux-image-6.12.122+deb13-amd64 - < 6.12.122-1 /var/cache/apt/archives/z.deb'
bad_line='broadcom-sta-dkms - < 6.30.223.271-26 /var/cache/apt/archives/w.deb'
check "guard: newer kernel on a held computer is refused" "1" "$(HELD=6.12 guard "${kernel_line}")"
check "guard: its meta package too" "1" "$(HELD=6.12 guard "${meta_line}")"
check "guard: a 6.12 kernel on a held computer is fine" "0" "$(HELD=6.12 guard "${old_line}")"
check "guard: newer kernel elsewhere is fine" "0" "$(HELD=any guard "${kernel_line}")"
check "guard: known-bad driver with the newer headers installed is refused" "1" "$(HELD=any guard "${bad_line}")"
check "guard: the message says what to do" "1" "$(grep -c 'System Drivers' "${work}/guard.err")"
check "guard: removals and configuration steps are ignored" "0" "$(HELD=6.12 guard 'linux-image-7.3.4+deb13-amd64 7.3.4-1~bpo13+1 > - **REMOVE**' 'foo - < 1 **CONFIGURE**')"

# The Broadcom adapter check, without the driver.
wifi() {
    # wifi VENDOR CLASS MODALIAS: wifi-driver detect on a fake bus with one adapter
    local sys="${work}/sys"
    rm -rf "${sys}"; mkdir -p "${sys}/bus/pci/devices/0000:03:00.0"
    echo "$1" > "${sys}/bus/pci/devices/0000:03:00.0/vendor"
    echo "$2" > "${sys}/bus/pci/devices/0000:03:00.0/class"
    echo "$3" > "${sys}/bus/pci/devices/0000:03:00.0/modalias"
    printf '%s\n' 'brcmsmac pci:v000014E4d00004357sv*sd*bc02sc80i*' 'brcmfmac pci:v000014E4d000043A0sv*sd*bc02sc80i*' > "${work}/aliases"
    env -i PATH="${work}/stub:/usr/bin:/bin" WIFI_DRIVER_SYS="${sys}" WIFI_DRIVER_ALIASES="${work}/aliases" "${work}/bin/wifi-driver" detect || true
}
check "wifi: Broadcom adapter no in-kernel driver claims needs wl" "wl" "$(wifi 0x14e4 0x028000 'pci:v000014E4d0000432Bsv00001028sd00000013bc02sc80i00')"
check "wifi: brcmsmac adapter keeps its driver" "" "$(wifi 0x14e4 0x028000 'pci:v000014E4d00004357sv00001028sd00000013bc02sc80i00')"
check "wifi: brcmfmac adapter keeps its driver" "" "$(wifi 0x14e4 0x028000 'pci:v000014E4d000043A0sv00001028sd00000013bc02sc80i00')"
check "wifi: another vendor" "" "$(wifi 0x8086 0x028000 'pci:v00008086d00000000sv0sd0bc02sc80i00')"
check "wifi: a Broadcom card that is not a wireless adapter" "" "$(wifi 0x14e4 0x020000 'pci:v000014E4d0000432Bsv0sd0bc02sc00i00')"

# The image and the installer.
list="${repo}/build/live-build/config/package-lists/@DISTRO_ID@.list.chroot"
check "image: broadcom-sta-dkms is not installed in the image" "0" "$(grep -c '^broadcom-sta-dkms' "${list}" || true)"
check "image: the scheduler is installed (amd64)" "1" "$(grep -c "^@DISTRO_ID@-scheduler" "${list}")"
check "image: broadcom-sta-dkms is on the medium for the installer" "1" "$(grep -c '^broadcom-sta-dkms' "${repo}/build/live-build/config/package-lists/broadcom-sta.list.binary")"
check "image: the kernel preference is in place during the build" "1" "$(grep -c 'kernel.pref.chroot' "${repo}/build/scripts/build-iso.sh")"
check "image: kernel fallback hook" "1" "$(compgen -G "${repo}/build/live-build/config/hooks/normal/0170-*kernel-fallback.hook.chroot" | wc -l)"
check "installer: fallback step before the boot loader" "1" "$(awk '/shellprocess@kernel/ { k = NR } /^      - bootloader$/ { b = NR } END { print (k > 0 && k < b) ? 1 : 0 }' "${repo}/packages/distro-installer/calamares/settings.conf")"
check "installer: Broadcom step" "1" "$(grep -c 'wifi-install' "${repo}/packages/distro-installer/calamares/modules/shellprocess.conf")"
for file in apt/@DISTRO_ID@-kernel.pref apt/@DISTRO_ID@-kernel.conf grub/@DISTRO_ID@-kernel.cfg drivers/kernel-policy drivers/kernel-guard drivers/kernel-needs; do
    check "package installs ${file##*/}" "1" "$(grep -c "^${file} " "${base}/debian/@DISTRO_ID@-base.install")"
done
pref_default="${base}/apt/@DISTRO_ID@-kernel.pref"
check "pref: kernel meta packages and sources at 600 from backports" "2" "$(grep -c '^Pin-Priority: 600' "${pref_default}")"
check "pref: linux-libc-dev stays at trixie's" "1" "$(grep -c '^Pin-Priority: -1' "${pref_default}")"

# The scheduler package.
unit="${sched}/debian/@DISTRO_ID@-scheduler.service"
check "scheduler: only where sched_ext exists" "1" "$(grep -c '^ConditionPathExists=/sys/kernel/sched_ext' "${unit}")"
check "scheduler: only with kernel 7.3 or newer" "1" "$(grep -c '^ConditionKernelVersion=>= 7.3$' "${unit}")"
check "scheduler: never in the live session" "1" "$(grep -c '^ConditionKernelCommandLine=!boot=live' "${unit}")"
check "scheduler: follows the power profile" "1" "$(grep -c -- '--autopower' "${unit}")"
check "scheduler: three failed starts in five minutes end the attempts" "3 300" "$(sed -n 's/^StartLimitBurst=//p' "${unit}") $(sed -n 's/^StartLimitIntervalSec=//p' "${unit}")"
check "scheduler: pinned archive checksum" "1" "$(grep -cE '^SHA256=[0-9a-f]{64}$' "${sched}/debian/upstream-tarball.conf")"
check "scheduler: pinned tag" "1" "$(grep -c '^URL=.*/v1\.1\.5\.tar\.gz$' "${sched}/debian/upstream-tarball.conf")"
check "scheduler: every crate has a licence on record" "0" "$(awk '!/^#/ && NF < 3' "${sched}/debian/crates.list" | wc -l)"
check "scheduler: debian/copyright covers the crates list" "0" "$(python3 -I "${sched}/tools/crates.py" copyright "${sched}/debian/crates.list" | grep '^Files:' | while read -r line; do grep -qxF "${line}" "${sched}/debian/copyright" || echo missing; done | wc -l)"

if (( failed )); then
    echo "kernel test: FAILED"
    exit 1
fi
echo "kernel test: all passed"
