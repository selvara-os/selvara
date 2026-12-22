#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Captures a clean base for the VM checks: a reflink copy of the golden
# installed system (out/iso-test/uefi/vm, never written) gets every package
# of one release set installed, then the copy must be clean: dpkg --audit
# empty, apt-get check clean, every package of the set installed at exactly
# its version with status "install ok installed", the session back after a
# reboot. Only then the disk is moved to DEST and made read-only.
#
# Usage (one VM slot):
#   build/scripts/vm-slot.sh tests/vm/harness/capture-base.sh SET_DIR DEST LABEL
# SET_DIR holds the release's .deb files; DEST must not exist yet.
# CAPTURE_SRC overrides the golden folder (disk.qcow2, efivars.fd).
set -euo pipefail
# shellcheck source=../../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config
SET="$(realpath "${1:?SET_DIR}")"
DEST="$(realpath -m "${2:?DEST}")"
LABEL="${3:?LABEL}"
SRC="${CAPTURE_SRC:-${MAIN_ROOT}/out/iso-test/uefi/vm}"
[[ ! -e "${DEST}" ]] || die "${DEST} exists: a captured base is never written again"
WORK="${DEST}.work"
LOGD="${WORK}/log"
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OWN="${DISTRO_ID}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${WORK}/vm" ISOTEST_USER=tester DEVVM_GPU="${DEVVM_GPU:-software}"
vm() { timeout "${T:-900}" "${DEVVM}" ssh "$@"; }
say() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" | tee -a "${LOGD}/capture.log"; }
fail() { say "NOT CLEAN: $*"; "${DEVVM}" stop >/dev/null 2>&1 || true; exit 1; }
wait_ssh() { local _; for _ in $(seq 120); do vm true 2>/dev/null && return 0; sleep 5; done; return 1; }
wait_shell() { local _; for _ in $(seq 100); do vm "pgrep -u tester -f '^/usr/bin/${OWN}-shell( |\$)'" >/dev/null 2>&1 && return 0; sleep 3; done; return 1; }

rm -rf "${WORK}"; install -d "${WORK}/vm" "${LOGD}"
cp --reflink=always "${SRC}/disk.qcow2" "${SRC}/efivars.fd" "${WORK}/vm/"
chmod 644 "${WORK}"/vm/*
say "copy of ${SRC} ($(sha256sum "${SRC}/efivars.fd" | cut -c1-12) efivars), set ${SET}, slot ${DEVVM_SLOT:-none}"
"${DEVVM}" start >> "${LOGD}/capture.log" 2>&1 || fail "VM did not start"
wait_ssh || fail "no SSH"
vm "cat /etc/os-release; dpkg-query -W -f='\${Package}\t\${Version}\t\${Status}\n' '${OWN}*' sddm kwin-wayland" > "${LOGD}/before.txt" 2>&1 || true
vm "sudo dpkg --audit" > "${LOGD}/audit-golden.txt" 2>&1 || true
say "golden: $(grep -m1 '^VERSION=' "${LOGD}/before.txt"); dpkg --audit lines: $(wc -l < "${LOGD}/audit-golden.txt")"

# Package and version from the control file (the host has no dpkg-deb):
# a .deb is an ar archive whose control.tar.* holds ./control.
deb_id() {
    python3 -I - "$1" <<'PY'
import io, lzma, sys, tarfile
data = open(sys.argv[1], "rb").read()
assert data[:8] == b"!<arch>\n"
pos = 8
while pos < len(data):
    name = data[pos:pos + 16].decode().strip().rstrip("/")
    size = int(data[pos + 48:pos + 58].decode().strip())
    body = data[pos + 60:pos + 60 + size]
    pos += 60 + size + (size % 2)
    if name.startswith("control.tar"):
        if name.endswith(".zst"):
            import subprocess
            body = subprocess.run(["zstd", "-dc"], input=body, capture_output=True, check=True).stdout
            mode = "r:"
        else:
            mode = "r:*"
        with tarfile.open(fileobj=io.BytesIO(body), mode=mode) as t:
            member = [m for m in t.getmembers() if m.name.lstrip("./") == "control"][0]
            fields = {}
            for line in t.extractfile(member).read().decode().splitlines():
                if ":" in line and not line.startswith(" "):
                    k, v = line.split(":", 1)
                    fields[k] = v.strip()
            print("%s\t%s" % (fields["Package"], fields["Version"]))
            sys.exit(0)
sys.exit("no control in " + sys.argv[1])
PY
}

# The set, and what each package must be at the end.
: > "${LOGD}/expected.txt"
for deb in "${SET}"/*.deb; do
    [[ "${deb}" == *-dbgsym_* ]] && continue
    deb_id "${deb}" >> "${LOGD}/expected.txt"
done
vm "rm -rf /var/tmp/capture && mkdir -p /var/tmp/capture"
for deb in "${SET}"/*.deb; do
    [[ "${deb}" == *-dbgsym_* ]] && continue
    vm "cat > /var/tmp/capture/$(basename "${deb}")" < "${deb}"
done
vm "sudo apt-get update -q" > "${LOGD}/apt-update.txt" 2>&1 || fail "apt-get update failed (log/apt-update.txt)"
T=1800 vm "sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --allow-downgrades -o Dpkg::Options::=--force-confnew /var/tmp/capture/*.deb" > "${LOGD}/install.txt" 2>&1 || fail "the set did not install (log/install.txt)"
vm "rm -rf /var/tmp/capture"

check_clean() { # tag
    local tag="$1" pkg ver got bad=0
    vm "sudo dpkg --audit" > "${LOGD}/audit-${tag}.txt" 2>&1 || true
    [[ ! -s "${LOGD}/audit-${tag}.txt" ]] || { bad=1; say "dpkg --audit (${tag}) is not empty"; }
    vm "sudo apt-get check" > "${LOGD}/apt-check-${tag}.txt" 2>&1 || { bad=1; say "apt-get check (${tag}) failed"; }
    vm "dpkg-query -W -f='\${Package}\t\${Version}\t\${Status}\n'" > "${LOGD}/all-${tag}.txt" 2>&1
    grep -v -P '\tinstall ok installed$' "${LOGD}/all-${tag}.txt" | grep -v -P '\t(deinstall|purge) ok not-installed$' > "${LOGD}/not-ok-${tag}.txt" || true
    [[ ! -s "${LOGD}/not-ok-${tag}.txt" ]] || { bad=1; say "packages in a half state (${tag}): $(tr '\n' ' ' < "${LOGD}/not-ok-${tag}.txt")"; }
    while IFS=$'\t' read -r pkg ver; do
        got="$(awk -F'\t' -v p="${pkg}" '$1==p && $3=="install ok installed" {print $2}' "${LOGD}/all-${tag}.txt")"
        [[ "${got}" == "${ver}" ]] || { bad=1; say "${pkg}: wanted ${ver}, installed '${got}' (${tag})"; }
    done < "${LOGD}/expected.txt"
    return "${bad}"
}
check_clean install || fail "after the install"
say "install clean: $(wc -l < "${LOGD}/expected.txt") packages of the set at their versions, dpkg --audit empty, apt-get check clean"
vm "sudo systemctl reboot" >/dev/null 2>&1 || true
sleep 25
wait_ssh || fail "no SSH after the reboot"
wait_shell || { "${DEVVM}" screenshot "${LOGD}/no-session.png" >/dev/null 2>&1 || true; fail "no session after the reboot"; }
sleep 20
"${DEVVM}" screenshot "${LOGD}/session.png" >/dev/null 2>&1 || true
check_clean reboot || fail "after the reboot"
vm "cat /etc/os-release; uname -r; findmnt -no FSTYPE /; sudo ls /.snapshots 2>/dev/null" > "${LOGD}/after.txt" 2>&1 || true
vm "sudo journalctl -b -p err --no-pager -o short-precise | tail -n 60" > "${LOGD}/journal-errors.txt" 2>&1 || true
say "after reboot: $(grep -m1 '^VERSION=' "${LOGD}/after.txt"), clean"
vm "sync; sudo systemctl poweroff" >/dev/null 2>&1 || true
for _ in $(seq 60); do "${DEVVM}" status 2>/dev/null | grep -qi 'active (running)' || break; sleep 3; done
"${DEVVM}" stop >/dev/null 2>&1 || true

say "moving the disk to ${DEST}"
install -d "${DEST}"
mv "${WORK}/vm/disk.qcow2" "${WORK}/vm/efivars.fd" "${DEST}/"
[[ ! -r "${WORK}/vm/known_hosts" ]] || cp "${WORK}/vm/known_hosts" "${DEST}/"
cp -r "${LOGD}" "${DEST}/capture-log"
cp "${LOGD}/expected.txt" "${DEST}/manifest.txt"
awk -F'\t' '{print $1"\t"$2}' "${LOGD}/all-reboot.txt" > "${DEST}/versions-all.txt"
printf '%s\n' "${SET}" > "${DEST}/set-folder.txt"
chmod 444 "${DEST}"/disk.qcow2 "${DEST}"/efivars.fd "${DEST}"/manifest.txt "${DEST}"/versions-all.txt
rm -rf "${WORK}"
printf '[%s] captured %s in %s\n' "$(date +%H:%M:%S)" "${LABEL}" "${DEST}" | tee -a "${DEST}/capture-log/capture.log"
