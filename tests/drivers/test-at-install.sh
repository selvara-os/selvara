#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Test of the graphics driver step of the installation: runs graphics-driver
# and driver-install --at-install in a throwaway container without network,
# with stand-ins for the package tools, for each card family and each
# failure. Nothing is installed on the computer running it.
#
# Usage: tests/drivers/test-at-install.sh      (exit status 1 on any failure)
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
if [[ "${1:-}" != --inside ]]; then
    engine="${CONTAINER_ENGINE:-podman}"
    exec "${engine}" run --rm --network=none -v "${repo}:/repo:ro" docker.io/library/debian:trixie \
        bash /repo/tests/drivers/test-at-install.sh --inside
fi
[[ -e /run/.containerenv || -e /.dockerenv ]] || { echo "only inside a container" >&2; exit 2; }
# shellcheck source=/dev/null
. "${repo}/branding.env"
lib="/usr/libexec/${DISTRO_ID}"
record="/var/lib/${DISTRO_ID}/graphics-install"
stub=/tmp/stub
state=/tmp/state
failed=0
mkdir -p "${lib}" "${stub}" /boot /etc/modprobe.d /etc/udev/rules.d /etc/apt/preferences.d
touch /boot/vmlinuz-6.12.0-test-amd64
render() { sed "s/@DISTRO_ID@/${DISTRO_ID}/g; s/@DISTRO_NAME@/${DISTRO_NAME}/g" "$1" > "$2"; chmod +x "$2"; }
render "${repo}/packages/distro-base/drivers/driver-install" "${lib}/driver-install"
render "${repo}/packages/distro-base/drivers/drivers-log" "${lib}/drivers-log"
render "${repo}/packages/distro-installer/helpers/graphics-driver" /tmp/graphics-driver
cat > "${lib}/gpu-detect" <<'S'
#!/bin/sh
printf "GPU_ID='%s'\nGPU_NAME='card'\nGPU_DRIVER='nouveau'\nGPU_MODE='discrete'\nGPU_CHOICE='%s'\nGPU_BOOT_ID='x'\nGPU_TEST='0'\n" "$ID" "$CHOICE"
S
cat > "${stub}/mokutil" <<'S'
#!/bin/sh
echo "SecureBoot ${SB:-disabled}"
S
cat > "${stub}/curl" <<'S'
#!/bin/sh
[ "$FAIL" = offline ] && exit 6
while [ $# -gt 0 ]; do [ "$1" = -o ] && [ "$2" != /dev/null ] && : > "$2"; shift; done
S
printf '#!/bin/sh\ncat >/dev/null\n' > "${stub}/sha256sum"
cat > "${stub}/dpkg" <<'S'
#!/bin/sh
case "$1" in
    --print-architecture) echo amd64 ;;
    -i) echo cuda-keyring >> /tmp/state/installed ;;
esac
exit 0
S
cat > "${stub}/dpkg-query" <<'S'
#!/bin/sh
case "$*" in
    *binary:Package*) sed 's/^/ii  /' /tmp/state/installed ;;
    *Abbrev*) for p; do :; done; grep -qx "$p" /tmp/state/installed && printf 'ii ' ;;
    *Version*) echo 620.0-1 ;;
esac
exit 0
S
cat > "${stub}/apt-cache" <<'S'
#!/bin/sh
printf 'nvidia-open:\n  Installed: (none)\n  Candidate: 620.0-1\n  Version table:\n     620.0-1 500\n        500 https://developer.download.nvidia.com/compute/cuda/repos/debian13/x86_64  Packages\n'
S
cat > "${stub}/apt-get" <<'S'
#!/bin/sh
op="" sim=0 dl=0 names=""
while [ $# -gt 0 ]; do
    case "$1" in
        -o) shift ;; -s) sim=1 ;; --download-only) dl=1 ;; -*) ;;
        update|install|purge) op="$1" ;;
        *) names="$names ${1%%=*}" ;;
    esac
    shift
done
case "$op" in
    install)
        if [ $sim = 1 ]; then
            [ "$FAIL" = removal ] && echo "Remv important [1]"
            for p in $names nvidia-kernel-dkms nvidia-kernel-open-dkms; do echo "Inst $p (1)"; done
            exit 0
        fi
        if [ $dl = 1 ]; then [ "$FAIL" = download ] && exit 100; exit 0; fi
        case "$names" in *libgles-nvidia1*) [ "$FAIL" = parts ] && exit 100 ;; esac
        for p in $names; do echo "$p" >> /tmp/state/installed; done
        case "$names" in *linux-headers*)
            echo nvidia-driver-libs >> /tmp/state/installed
            if [ "$FAIL" != gbm ]; then mkdir -p /usr/lib/x86_64-linux-gnu/gbm; : > /usr/lib/x86_64-linux-gnu/gbm/nvidia-drm_gbm.so; fi
            [ "$FAIL" = midway ] && exit 100 ;;
        esac
        sort -u -o /tmp/state/installed /tmp/state/installed ;;
    purge)
        for p in $names; do sed -i "/^$p\$/d" /tmp/state/installed; done ;;
esac
exit 0
S
cat > "${stub}/dkms" <<'S'
#!/bin/sh
[ "$FAIL" = module ] || echo "nvidia/620.0, 6.12.0-test-amd64, x86_64: installed"
S
chmod +x "${stub}"/* "${lib}/gpu-detect"

check() {
    if [[ "$2" == "$3" ]]; then printf 'ok   %s\n' "$1"; else
        printf 'FAIL %s: expected %s, got %s\n' "$1" "$2" "$3"; failed=1; tail -8 /tmp/out; fi
}
run() { # run CHOICE FAIL [SB] [ID]
    rm -rf "${state}" "${record}" /usr/lib/x86_64-linux-gnu/gbm /etc/modprobe.d/"${DISTRO_ID}"-nvidia.conf \
        /etc/apt/preferences.d/"${DISTRO_ID}"-nvidia
    mkdir -p "${state}"
    echo base-files > "${state}/installed"
    status=0
    env PATH="${stub}:/usr/sbin:/usr/bin:/sbin:/bin" CHOICE="$1" FAIL="$2" SB="${3:-disabled}" ID="${4-10de:1e04}" \
        /tmp/graphics-driver > /tmp/out 2>&1 || status=$?
    result="$(sed -n 's/^result=//p' "${record}" 2>/dev/null || true)"
    left="$(grep -cvx base-files "${state}/installed" || true)"
}
clean() { [[ "${left}" == 0 && ! -e "/etc/modprobe.d/${DISTRO_ID}-nvidia.conf" && ! -e "/etc/apt/preferences.d/${DISTRO_ID}-nvidia" ]] && echo clean || echo "left ${left}"; }

for choice in nvidia-newer nvidia; do
    run "${choice}" ""
    check "${choice}: installed" "0 installed" "${status} ${result}"
    check "${choice}: options written" yes "$([[ -e /etc/modprobe.d/${DISTRO_ID}-nvidia.conf ]] && echo yes || echo no)"
    for fail in download removal midway module gbm parts; do
        # The parts step only has work when parts are missing, as here.
        run "${choice}" "${fail}"
        check "${choice}: ${fail} fails, all removed" "0 failed clean" "${status} ${result} $(clean)"
    done
    run "${choice}" offline
    check "${choice}: offline" "0 offline clean" "${status} ${result} $(clean)"
    run "${choice}" "" enabled
    check "${choice}: Secure Boot on" "0 secure-boot clean" "${status} ${result} $(clean)"
done
check "branch pin package for the newest driver" 1 "$(run nvidia-newer ""; grep -cx nvidia-driver-pinning-620 "${state}/installed")"
run nvidia-470 ""
check "Kepler: nothing installed" "0  clean" "${status} ${result} $(clean)"
run none "" disabled ""
check "AMD or Intel: nothing installed" "0  clean" "${status} ${result} $(clean)"

if [[ "${failed}" != 0 ]]; then echo "test-at-install: FAILED"; exit 1; fi
echo "test-at-install: all checks passed"
