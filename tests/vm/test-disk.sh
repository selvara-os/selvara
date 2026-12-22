#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The installer's Disk page, driven as a user would (ADR-0421). For each
# case, on disks made by tests/vm/disk/fixture.py (SATA disks with a model,
# other systems standing in with known files):
#   1. boots the live ISO, restarts the installer with the accessibility
#      bus on and goes through its pages by role and accessible name;
#   2. reads the Disk page (disks named "<model>, <size>", no device names
#      or file system words, nothing chosen when the disk holds anything),
#      chooses the case's way (and its size on the slider), installs;
#   3. starts the installed disks without the ISO: the system reaches its
#      login screen, and next to the stand-in Windows that still starts
#      first and is listed under GRUB's "Other systems";
#   4. compares the disks with the fixture in the build container: every
#      partition and disk not chosen byte for byte, a shrunk file system
#      checked clean with its known files byte for byte, the new system's
#      partition where and as large as chosen.
# Cases: bios-next, bios-erase, shrink-ntfs (legacy BIOS, MBR); shrink-ext4,
# replace (UEFI, Secure Boot off for the unsigned stand-in Windows Boot
# Manager); multidisk, manual (UEFI, Secure Boot on).
# Results: out/disk-tests/<case>/ (checks.txt, page-*.jsonl, screenshots
# and logs in <firmware>/), summary in out/disk-tests/report.txt. A case's
# disk images are deleted when it passes and kept when it fails.
# Usage: tests/vm/test-disk.sh [CASE...]
#        tests/vm/test-disk.sh fixtures      only make the disks
#        tests/vm/test-disk.sh broken-boot   the boot check on a disk with
#                                            nothing installed (must fail)
# VM_LOCK: the lock every QEMU run holds (default the main checkout's out/.vm.lock), so that
# one VM runs on the host at a time.
# DISKTEST_BROKEN=1 also runs every disk and page check on deliberately
# broken copies, each of which must fail.
# DISKTEST_FROM=check starts again from the installed disks of a kept case.
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DISK="${REPO_ROOT}/tests/vm/disk"
RESULTS="${OUT_DIR}/disk-tests"
FIXTURES="${RESULTS}/fixtures"
STATE="${DEV_STATE_DIR}/iso-test"
# The lock is shared by every agent and the lead: the main checkout's, not
# this worktree's out/.
VM_LOCK="${VM_LOCK:-${MAIN_ROOT}/out/.vm.lock}"
ISOTEST_ISO="${ISOTEST_ISO:-${OUT_DIR}/iso/${DISTRO_ISO_NAME}-amd64.iso}"
ISOTEST_USER="tester"
# Free space a case needs on the host (its installed disks, about 9 GB),
# and the most the test keeps at once (failed cases keep their disks).
NEED_FREE_GB="${NEED_FREE_GB:-12}"
MAX_KEPT_GB="${MAX_KEPT_GB:-12}"
ALL_CASES=(bios-next bios-erase shrink-ntfs shrink-ext4 replace multidisk manual)
export ISOTEST_ISO ISOTEST_USER DISTRO_ID DISTRO_NAME

"${REPO_ROOT}/tests/vm/ovmf.sh"
OVMF="${OUT_DIR}/cache/ovmf"
OVMF_DEB="${OUT_DIR}/cache/ovmf-deb/root/usr/share/OVMF"
[[ -r "${OVMF}/OVMF_VARS_4M.fd" ]] || cp -L "${OVMF_DEB}/OVMF_VARS_4M.fd" "${OVMF}/"
export ISOTEST_OVMF_CODE="${OVMF}/OVMF_CODE_4M.secboot.fd"

install -d -m 0700 "${STATE}"
[[ -f "${STATE}/user-password" ]] || (umask 077 && openssl rand -hex 8 > "${STATE}/user-password")
ISOTEST_PASSWORD="$(cat "${STATE}/user-password")"
ISOTEST_SSH_PUBKEY=""
export ISOTEST_PASSWORD ISOTEST_SSH_PUBKEY

# Tools of the fixtures and the disk checks, in the build container with a
# private apt state (no build lock needed). Privileged: ntfs-3g mounts
# through FUSE.
in_container() {
    # shellcheck disable=SC2016  # expanded by the container's bash
    "${REPO_ROOT}/build/scripts/container.sh" run-privileged \
        env DISTRO_ID="${DISTRO_ID}" DISTRO_NAME="${DISTRO_NAME}" bash -c '
        set -euo pipefail
        mkdir -p /tmp/apt-state/lists/partial /tmp/apt-cache/archives/partial
        apt() { apt-get -q -o Dir::State=/tmp/apt-state -o Dir::Cache=/tmp/apt-cache \
            -o Dir::State::status=/var/lib/dpkg/status "$@"; }
        apt update -qq >/dev/null
        DEBIAN_FRONTEND=noninteractive apt install -y -qq --no-install-recommends \
            ntfs-3g fuse3 e2fsprogs fdisk dosfstools mtools grub-efi-amd64-bin >/dev/null
        "$@"' disktest "$@"
}

# A fixture is made once and kept while fixture.py (and the dual-boot
# stand-in it reuses) is unchanged.
make_fixture() {
    local name="$1" dir="${FIXTURES}/$1" stamp
    stamp="$(cat "${DISK}/fixture.py" "${REPO_ROOT}/tests/vm/dualboot/fixture.py" | sha256sum | cut -d' ' -f1)"
    if [[ -f "${dir}/fixture.json" && "$(cat "${dir}/stamp" 2>/dev/null)" == "${stamp}" ]]; then
        return 0
    fi
    rm -rf "${dir}"
    install -d "${dir}"
    in_container python3 /src/tests/vm/disk/fixture.py "${name}" "/src/out/disk-tests/fixtures/${name}"
    printf '%s\n' "${stamp}" > "${dir}/stamp"
}

# Every QEMU run holds the host's VM lock.
vm() {
    flock "${VM_LOCK}" python3 -I "${DISK}/disktest.py" "$@"
}

check_space() {
    local free kept
    free="$(df --output=avail -B1G "${OUT_DIR}" | tail -n1 | tr -d ' ')"
    kept="$(du -s -B1G "${RESULTS}" 2>/dev/null | cut -f1)"
    (( free >= NEED_FREE_GB )) || die "only ${free} GB free on the host, a case needs ${NEED_FREE_GB} GB"
    (( kept + 9 <= MAX_KEPT_GB )) || die "out/disk-tests holds ${kept} GB already: remove the disks of failed cases first"
}

results=()
record() {
    results+=("$(printf '%-12s %-4s %s' "$1" "$2" "$3")")
}

failures() {
    grep -c '^FAIL' "$1" 2>/dev/null || true
}

run_case() {
    local case="$1" dir="${RESULTS}/$1" fixture firmware secure
    read -r fixture firmware secure < <(python3 -I "${DISK}/diskcheck.py" spec "${case}")
    make_fixture "${fixture}"
    export DISKTEST_DIR="${dir}" DISKTEST_FIXTURE="${FIXTURES}/${fixture}"
    case "${secure}" in
        on) export ISOTEST_OVMF_VARS="${OVMF}/OVMF_VARS_4M.ms.fd" ;;
        off) export ISOTEST_OVMF_VARS="${OVMF}/OVMF_VARS_4M.fd" ;;
        *) export ISOTEST_OVMF_VARS="" ;;
    esac
    if [[ "${DISKTEST_FROM:-}" != check ]]; then
        check_space
        rm -rf "${dir}"
        install -d "${dir}"
        # Copies of the fixture's disks (shared blocks on a copy-on-write
        # file system, sparse otherwise).
        local raw
        for raw in "${FIXTURES}/${fixture}"/disk*.raw; do
            cp --reflink=auto "${raw}" "${dir}/"
        done
        if ! vm install "${case}"; then
            record "${case}" FAIL "install (see ${dir}/checks.txt and ${dir}/${firmware}/)"
            return 1
        fi
    else
        sed -i '/^# Installed system/,$d' "${dir}/checks.txt"
    fi
    if ! vm check "${case}"; then
        record "${case}" FAIL "installed system (see ${dir}/checks.txt)"
        return 1
    fi
    {
        printf '# Disks after the installation\n'
        in_container python3 /src/tests/vm/disk/diskcheck.py images "${case}" \
            "/src/out/disk-tests/${case}" "/src/out/disk-tests/fixtures/${fixture}" || true
    } >> "${dir}/checks.txt"
    if [[ -n "${DISKTEST_BROKEN:-}" ]]; then
        {
            printf '# Broken copies: each check must fail\n'
            python3 -I "${DISK}/diskcheck.py" broken-page "${case}" "${dir}/page-disk.jsonl" \
                "${FIXTURES}/${fixture}/fixture.json" "${dir}/disk-order.txt" || true
            in_container python3 /src/tests/vm/disk/diskcheck.py broken "${case}" \
                "/src/out/disk-tests/${case}" "/src/out/disk-tests/fixtures/${fixture}" || true
        } >> "${dir}/checks.txt"
    fi
    local failed
    failed="$(failures "${dir}/checks.txt")"
    if (( failed > 0 )); then
        record "${case}" FAIL "${failed} checks failed (see ${dir}/checks.txt), disks kept"
        return 1
    fi
    record "${case}" ok "$(grep -c '^ok' "${dir}/checks.txt") checks (${dir}/checks.txt)"
    [[ -n "${DISKTEST_KEEP:-}" ]] || rm -f "${dir}"/disk*.raw
}

# The boot check on the empty fixture disk, with nothing installed on it:
# it must fail.
broken_boot() {
    local dir="${RESULTS}/broken-boot"
    make_fixture empty
    rm -rf "${dir}"
    install -d "${dir}"
    cp --reflink=auto "${FIXTURES}/empty/disk0.raw" "${dir}/"
    export DISKTEST_DIR="${dir}" DISKTEST_FIXTURE="${FIXTURES}/empty"
    export ISOTEST_OVMF_VARS="${OVMF}/OVMF_VARS_4M.ms.fd"
    if vm check manual; then
        record broken-boot FAIL "the boot check passed on a disk with nothing installed"
        return 1
    fi
    record broken-boot ok "the boot check fails on a disk with nothing installed ($(grep '^FAIL' "${dir}/checks.txt" | head -n1))"
    rm -f "${dir}/disk0.raw"
}

case "${1:-}" in
    fixtures)
        for name in mbr gpt multi empty; do
            make_fixture "${name}"
        done
        exit 0
        ;;
esac
[[ -f "${ISOTEST_ISO}" ]] || die "no ISO at ${ISOTEST_ISO}: run make iso ARCH=amd64"
[[ -f "${ISOTEST_ISO}.sha256" ]] || die "no checksum file next to ${ISOTEST_ISO}"
(cd "$(dirname "${ISOTEST_ISO}")" && sha256sum --quiet -c "$(basename "${ISOTEST_ISO}").sha256") \
    || die "the ISO does not match its checksum file"
install -d "${RESULTS}"
status=0
cases=("$@")
(( ${#cases[@]} > 0 )) || cases=("${ALL_CASES[@]}")
for case in "${cases[@]}"; do
    if [[ "${case}" == broken-boot ]]; then
        broken_boot || status=1
    else
        run_case "${case}" || status=1
    fi
done
{
    printf '== %s, %s\n' "$(date '+%F %T')" "$(basename "${ISOTEST_ISO}")"
    printf '%s\n' "${results[@]}"
} | tee -a "${RESULTS}/report.txt"
exit "${status}"
