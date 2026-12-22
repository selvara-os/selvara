#!/usr/bin/env bash
# The checks are strings evaluated later, on purpose.
# shellcheck disable=SC2016
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The login screen's PAM file through install, upgrade, removal and purge
# (ADR-0831). Runs inside the build container, which it changes (dpkg
# --force-depends: only the maintainer scripts and dpkg's file database are
# under test, not the dependency closure). Run by test-sddm-pam.sh.
#
# Usage: inner-sddm-pam.sh SCENARIO OLD_DESKTOP OLD_SDDM NEW_DESKTOP NEW_SDDM
#   SCENARIO  fresh | upgrade-sddm-first | upgrade-desktop-first | upgrade-modified
# Prints one "CHECK PASS|FAIL <scenario>: <what>" line per check; exits 1 on
# any FAIL.
set -uo pipefail
ID="${PC_ID:-selvara}"
sc="$1" od="$2" os="$3" nd="$4" ns="$5"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null 2>&1
apt-get install -y -qq --no-install-recommends sddm libpam-modules >/dev/null 2>&1 || echo "apt failed"
export OURS
OURS=$(dpkg-deb --fsys-tarfile "$ns" | tar -xO ./etc/pam.d/sddm | md5sum | cut -d' ' -f1)
fail=0
check() { if eval "$2"; then echo "CHECK PASS $sc: $1"; else echo "CHECK FAIL $sc: $1"; fail=1; fi; }
show() { echo "-- $1"; dpkg-divert --list '*pam.d*'; find /etc/pam.d -maxdepth 1 -name 'sddm*' -printf '%f '; echo; dpkg-query -W -f='${Package} ${Version} ${Status}\n' sddm "${ID}-desktop" 2>/dev/null; dpkg-query -W -f='${Conffiles}\n' "${ID}-desktop" 2>/dev/null | grep pam || true; }
dpkgi() { dpkg --force-depends --force-confdef --force-confold "$@" 2>&1 | grep -v -E '^(Selecting|\(Reading|Preparing|Unpacking|Setting up|Processing)' | tail -8; }
final_ok() {
  check "no diversion of /etc/pam.d/sddm" '[ -z "$(dpkg-divert --list /etc/pam.d/sddm)" ]'
  check "/etc/pam.d/sddm is the login screen file of sddm" '[ "$(md5sum < /etc/pam.d/sddm | cut -d" " -f1)" = "$OURS" ]'
  check "sddm records that file as its conffile, unchanged" '[ "$(dpkg-query -W -f="\${Conffiles}\n" sddm | awk "\$1==\"/etc/pam.d/sddm\"{print \$2}")" = "$OURS" ]'
  check "${ID}-desktop does not own /etc/pam.d/sddm" '! dpkg-query -W -f="\${Conffiles}\n" ${ID}-desktop 2>/dev/null | grep -q "/etc/pam.d/sddm "'
  check "no leftover sddm.sddm / .dpkg-* in /etc/pam.d (the kept .dpkg-bak aside)" '[ -z "$(find /etc/pam.d -maxdepth 1 \( -name sddm.sddm -o -name "sddm.dpkg-*" \) ! -name sddm.dpkg-bak)" ]'
}
case "$sc" in
  fresh)
    dpkgi -i "$ns"; dpkgi -i "$nd"; show "after install"; final_ok ;;
  upgrade-sddm-first|upgrade-desktop-first|upgrade-modified)
    dpkgi -i "$os"
    dpkg --force-depends --force-confnew -i "$od" >/dev/null 2>&1; dpkg --force-depends --configure -a >/dev/null 2>&1
    show "old installed"
    check "old state: diverted, our old file in place" '[ -n "$(dpkg-divert --list /etc/pam.d/sddm)" ] && grep -q faillock /etc/pam.d/sddm'
    if [ "$sc" = upgrade-modified ]; then echo "# local change" >> /etc/pam.d/sddm; fi
    if [ "$sc" = upgrade-desktop-first ]; then dpkgi -i "$nd" "$ns"; else dpkgi -i "$ns" "$nd"; fi
    show "after upgrade"; final_ok
    if [ "$sc" = upgrade-modified ]; then check "the changed file is kept as sddm.dpkg-bak" 'grep -q "# local change" /etc/pam.d/sddm.dpkg-bak 2>/dev/null'; rm -f /etc/pam.d/sddm.dpkg-bak; fi ;;
esac
dpkgi -r "${ID}-desktop"; show "after remove"
check "remove: /etc/pam.d/sddm is still sddm's file" '[ "$(md5sum < /etc/pam.d/sddm | cut -d" " -f1)" = "$OURS" ]'
check "remove: ${ID}-desktop removed cleanly" '[ "$(dpkg-query -W -f="\${Status}" ${ID}-desktop)" = "deinstall ok config-files" ] || ! dpkg -s ${ID}-desktop >/dev/null 2>&1'
dpkgi -P "${ID}-desktop"; show "after purge"
check "purge: /etc/pam.d/sddm is still sddm's file" '[ -f /etc/pam.d/sddm ] && [ "$(md5sum < /etc/pam.d/sddm | cut -d" " -f1)" = "$OURS" ]'
check "purge: ${ID}-desktop gone" '! dpkg -s ${ID}-desktop >/dev/null 2>&1'
check "purge: no diversion left by ${ID}-desktop" '! dpkg-divert --list | grep -q "by ${ID}-desktop"'
check "dpkg audit clean" '[ -z "$(dpkg --audit 2>&1)" ]'
exit $fail
