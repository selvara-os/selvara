#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Tests the hardware report's redaction rules against a fixture, then makes a
# real report on this computer and checks that nothing private is in it.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="${here}/../../../packages/distro-base/hwreport/hardware-report"
fail=0
check_gone() { # text that must not appear in the redacted fixture
    if grep -qF -- "$1" <<<"${redacted}"; then echo "FAIL: still present: $1"; fail=$((fail + 1)); fi
}
check_kept() { # text that must still appear
    if ! grep -qF -- "$1" <<<"${redacted}"; then echo "FAIL: wrongly removed: $1"; fail=$((fail + 1)); fi
}

redacted="$(HWREPORT_HOSTNAME=mybox HWREPORT_USERS="mario.rossi" HWREPORT_SSIDS=$'Casa Rossi 5G\n' \
    "${script}" --redact < "${here}/fixture.txt")"

for gone in 'Casa Rossi' '3c:52:a1:9f:00:7e' '00:1B:44:11:3A:B7' 'aa-bb-cc-dd-ee-ff' '192.168.1.37' 'fe80::' '2a01:4f8' \
    '0123456789ABCDEF' 'S5GXNF0R123456A' '/home/mario.rossi' 'mario.rossi' '6f1c2d3e-aaaa' '0123456789abcdef0123456789abcdef' \
    '<mybox>' 'mybox NetworkManager' 'mybox kwin' 'kernel: Command line: BOOT_IMAGE=/vmlinuz root=UUID=6'; do
    check_gone "${gone}"
done
# What is not private stays readable.
for kept in 'xx:xx:xx:xx:xx:xx' 'x.x.x.x' 'ipv6-removed' '/home/USER/.config/kwinrc' 'HOSTNAME' 'USER' 'uuid-removed' \
    '12:34:56 elapsed' 'Scene::Frame dropped 3 of 120' 'selvara-shell[2210]' 'mybox-backup' 'Samsung SSD 980 PRO' 'Serial Number: [removed]'; do
    check_kept "${kept}"
done

# A real report: the archive holds the four files and no private value.
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
archive="$("${script}" --output "${tmp}")"
[[ -f "${archive}" ]] || { echo "FAIL: no archive"; fail=$((fail + 1)); }
tar -C "${tmp}" -xzf "${archive}"
for f in README.txt hardware.txt journal-this-boot.txt journal-previous-boot.txt desktop-session.txt; do
    [[ -f "${tmp}/hardware-report/${f}" ]] || { echo "FAIL: missing ${f}"; fail=$((fail + 1)); }
done
me="$(id -un)"
if grep -rqE "/home/${me}([^A-Za-z0-9_.-]|$)|([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}" "${tmp}/hardware-report" \
    && grep -rE "/home/${me}|([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}" "${tmp}/hardware-report" | grep -vE 'xx:xx:xx:xx:xx:xx' | grep -q .; then
    echo "FAIL: a home path or MAC address is in the real report"; fail=$((fail + 1))
fi

if [[ "${fail}" -eq 0 ]]; then echo "hardware-report: all checks passed"; else echo "hardware-report: ${fail} failed"; exit 1; fi
