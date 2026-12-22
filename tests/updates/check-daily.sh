#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# "Check for updates once a day" does what it says (ADR-0455).
#
# Usage: check-daily.sh [UPDATES_DIR]
#
# UPDATES_DIR holds auto-updates, update-check and updates-count (default
# packages/distro-base/updates of this checkout; to see the test fail on the
# old code, the same directory of an older commit). Runs in a throw-away
# container: no virtual machine, no network (--network none).
#   - the helper keeps apt's daily refresh of the package lists on when the
#     switch is on, even with automatic security updates off, and turns it off
#     when both are off, never touching the security choice;
#   - the daily check does nothing at all while the switch is off, and when it
#     is on asks Flatpak for its list of updates (no update is installed) and
#     leaves the stamp the session counts again on;
#   - the number of updates is one integer, apt's plus Flatpak's.
set -euo pipefail

# shellcheck source=build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DIR="$(cd "${1:-${REPO_ROOT}/packages/distro-base/updates}" && pwd)"
ROOTFS="${GPU_ROOTFS:-${OUT_DIR}/gpu-session/rootfs}"
[[ -d "${ROOTFS}/usr" ]] || die "no system image at ${ROOTFS}: set GPU_ROOTFS"

podman run --rm --interactive --security-opt label=disable --network none \
    --volume "${DIR}:/updates:ro" --env "DISTRO_ID=${DISTRO_ID}" --env LC_ALL=C.UTF-8 \
    --rootfs "${ROOTFS}:O" bash -s <<'INNER'
set -u
failures=0
check() {  # name, wanted, actual
    if [[ "$3" == "$2" ]]; then echo "ok   $1: $3"; else echo "FAIL $1: \"$3\", wanted \"$2\""; failures=$((failures + 1)); fi
}

render() { sed "s/@DISTRO_ID@/${DISTRO_ID}/g; s/@DISTRO_MAINTAINER@/test/g" "/updates/$1" > "/usr/local/bin/$1" 2>/dev/null && chmod +x "/usr/local/bin/$1"; }
for name in auto-updates update-check updates-count; do
    render "${name}" || echo "FAIL ${name} is not in the package"
done
if [[ ! -x /usr/local/bin/auto-updates ]]; then echo "FAIL auto-updates is missing"; exit 1; fi

# The package's own defaults: security updates on, lists refreshed daily.
mkdir -p /etc/apt/apt.conf.d
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' > "/etc/apt/apt.conf.d/20-${DISTRO_ID}-auto-upgrades"
rm -f "/etc/apt/apt.conf.d/21-${DISTRO_ID}-auto-upgrades-choice"
lists() { apt-config dump APT::Periodic::Update-Package-Lists | sed 's/.*"\(.*\)".*/\1/'; }
upgrades() { apt-config dump APT::Periodic::Unattended-Upgrade | sed 's/.*"\(.*\)".*/\1/'; }

check "default: lists refreshed" 1 "$(lists)"
check "default: the check is off" off "$(auto-updates check-status 2>/dev/null || echo unsupported)"

auto-updates off >/dev/null 2>&1
check "security off, check off: no list refresh" 0 "$(lists)"
check "security off, check off: nothing installed" 0 "$(upgrades)"

auto-updates check on >/dev/null 2>&1
check "security off, check on: lists refreshed" 1 "$(lists)"
check "security off, check on: still nothing installed" 0 "$(upgrades)"
check "check-status" on "$(auto-updates check-status 2>/dev/null || echo unsupported)"

auto-updates on >/dev/null 2>&1
check "security on, check on: lists refreshed" 1 "$(lists)"
check "security on, check on: security updates on" 1 "$(upgrades)"
auto-updates check off >/dev/null 2>&1
check "security on, check off: lists still refreshed for them" 1 "$(lists)"
check "check off leaves security on" on "$(auto-updates status)"

# The daily check: a Flatpak that logs what it is asked, no network.
mkdir -p /tmp/bin /tmp/home/.config
cat > /tmp/bin/flatpak <<'STUB'
#!/bin/sh
echo "$*" >> /tmp/flatpak.log
STUB
chmod +x /tmp/bin/flatpak
export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_CACHE_HOME=/tmp/home/.cache PATH="/tmp/bin:${PATH}"
: > /tmp/flatpak.log
rm -rf /tmp/home/.cache
kwriteconfig6 --file "${DISTRO_ID}rc" --group Updates --key CheckDaily false
if [[ -x /usr/local/bin/update-check ]]; then
    update-check
    check "daily check off: Flatpak is not asked" "" "$(cat /tmp/flatpak.log)"
    check "daily check off: no stamp" no "$([[ -e /tmp/home/.cache/${DISTRO_ID}/updates-stamp ]] && echo yes || echo no)"
    kwriteconfig6 --file "${DISTRO_ID}rc" --group Updates --key CheckDaily true
    update-check
    check "daily check on: Flatpak lists its updates, installs none" "remote-ls --updates --columns=ref" "$(cat /tmp/flatpak.log)"
    check "daily check on: the session is told" yes "$([[ -e /tmp/home/.cache/${DISTRO_ID}/updates-stamp ]] && echo yes || echo no)"
else
    echo "FAIL update-check is not in the package: nothing reads CheckDaily"
    failures=$((failures + 1))
fi

# The number of updates: one integer from apt's and Flatpak's.
cat > /tmp/bin/apt <<'STUB'
#!/bin/sh
printf 'Listing...\nfoo/stable 2 amd64 [upgradable from: 1]\nbar/stable 3 amd64 [upgradable from: 2]\n'
STUB
cat > /tmp/bin/flatpak <<'STUB'
#!/bin/sh
printf 'app/org.a.A/x86_64/stable\napp/org.b.B/x86_64/stable\nruntime/org.r.R/x86_64/1\napp/org.a.A/x86_64/stable\n'
STUB
chmod +x /tmp/bin/apt /tmp/bin/flatpak
if [[ -x /usr/local/bin/updates-count ]]; then
    check "updates-count: 2 packages and 3 Flatpak refs" 5 "$(updates-count)"
else
    echo "FAIL updates-count is not in the package"
    failures=$((failures + 1))
fi
exit $((failures > 0))
INNER
