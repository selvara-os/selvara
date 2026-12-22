#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The going back never happens by surprise (ADR-0949): schedule, cancel and
# apply of /usr/libexec/<id>/rings with a fake layout in a temporary
# directory. Nothing here touches /.snapshots, a real ring, systemd or the
# disk: the helper is rendered into a temporary copy whose library is
# replaced by one that keeps the rings in directories and answers "running"
# or "stopping" to systemctl.
# Usage: tests/rings/marker-test.sh
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
id=selvara
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT

fails=0
checks=0
ok() { checks=$((checks + 1)); printf '  ok    %s\n' "$1"; }
bad() { checks=$((checks + 1)); fails=$((fails + 1)); printf '  FAIL  %s\n' "$1"; }
check() { # check DESCRIPTION CONDITION...
    local what="$1"; shift
    if "$@"; then ok "${what}"; else bad "${what}"; fi
}

mkdir -p "${T}/snap" "${T}/state" "${T}/run" "${T}/top/@" "${T}/bin"
sed "s/@DISTRO_ID@/${id}/g; s/@DISTRO_MAINTAINER@/test/g" "${root}/packages/distro-base/rings/rings.sh" > "${T}/real.sh"

cat > "${T}/fake.sh" <<EOF
# shellcheck shell=bash
. "${T}/real.sh"
RINGS_SNAPSHOTS="${T}/snap"
RINGS_STATE_DIR="${T}/state"
RINGS_BOOT_DIR="${T}/none"
rings_layout() { RINGS_REASON=""; RINGS_DEVICE=fake; RINGS_UUID=fake; RINGS_ROOT_SV='@'; RINGS_SNAP_SV=snap; return 0; }
rings_mount_top() { RINGS_TOP="${T}/top"; }
rings_umount_top() { RINGS_TOP=""; }
rings_take() {
    local top="\$1" kind="\$2" name
    count=\$(( \$(cat "${T}/counter" 2>/dev/null || echo 0) + 1 )); echo "\${count}" > "${T}/counter"
    name="ring-20261213-2\$(printf '%05d' "\${count}")"
    mkdir -p "${T}/snap/\${name}"
    printf 'kind=%s\nfrom=%s\n' "\${kind}" "\$4" > "${T}/snap/\${name}.ring"
    printf '%s\n' "\${name}"
}
rings_replace_root() {
    [[ -z "\${FAKE_FAIL_REPLACE:-}" ]] || return 1
    printf '%s\n' "\$2" > "\$1/@/replaced-with"
}
systemctl() { if [[ "\${FAKE_STOPPING:-}" == 1 ]]; then echo stopping; else echo running; fi; }
EOF

# A test copy of the helper: no root needed, its paths in T, no real
# index unit, no changes scan of the real system, no mount namespace.
sed "s/@DISTRO_ID@/${id}/g; s/@DISTRO_MAINTAINER@/test/g" "${root}/packages/distro-base/rings/rings" | sed -e "s|^\. /usr/lib/${id}/rings.sh|. ${T}/fake.sh|" \
    -e "s|^RUN=.*|RUN=${T}/run|" \
    -e "s|^BOOT_ID=.*|BOOT_ID=${T}/boot_id|" \
    -e "s|^LOG_FILE=.*|LOG_FILE=${T}/rings.log|" \
    -e 's|\[\[ "\$(id -u)" == 0 \]\] \|\| die 1 "run as root or through pkexec"|:|' \
    -e 's|^command="\${1:-}"$|index_later() { :; }; changes() { :; }; private() { :; }\ncommand="${1:-}"|' \
    > "${T}/rings"
chmod +x "${T}/rings"
grep -q "^index_later() { :; }" "${T}/rings" || { echo "the test copy was not patched"; exit 1; }
grep -q "${T}/fake.sh" "${T}/rings" || { echo "the test copy does not use the fake library"; exit 1; }

cat > "${T}/bin/plymouth" <<EOF
#!/usr/bin/env bash
echo "\$*" >> "${T}/plymouth.log"
EOF
chmod +x "${T}/bin/plymouth"
export PATH="${T}/bin:${PATH}"

echo "this-start" > "${T}/boot_id"
old=ring-20261211-235141
new=ring-20261213-004958
mkdir -p "${T}/snap/${old}" "${T}/snap/${new}"
printf 'kind=driver\n' > "${T}/snap/${old}.ring"
printf 'kind=manual\n' > "${T}/snap/${new}.ring"

H() { "${T}/rings" "$@"; }
marker="${T}/snap/rings.restore"
reset() {
    rm -f "${T}/state/driver-failure" "${marker}" "${T}/state/rings-result" "${T}/top/@${T}/state/rings-result" "${T}/top/@/replaced-with" "${T}/rings.log" "${T}/plymouth.log" "${T}/counter" "${T}/run/status"
    find "${T}/snap" -maxdepth 1 -name 'ring-20261213-2*' -exec rm -rf {} +
}
now() { date +%s; }
write_marker() { # write_marker RING SOURCE TIME BOOT
    printf 'Ring=%s\nSource=%s\nTime=%s\nBoot=%s\nUid=1000\nTty=no\n' "$1" "$2" "$3" "$4" > "${marker}"
}
rc() { local r=0; "$@" >/dev/null 2>&1 || r=$?; echo "${r}"; }
# A refusal is written in the system that stays; a going back, in the new one.
result_field() {
    local file="${T}/state/rings-result"
    [[ -e "${T}/top/@${file}" ]] && file="${T}/top/@${file}"
    sed -n "s/^$1=//p" "${file}" 2>/dev/null | head -n 1
}
status_field() { sed -n "s/^$1=//p" "${T}/run/status" 2>/dev/null | head -n 1; }
no_replace() { [[ ! -e "${T}/top/@/replaced-with" ]]; }
replaced_with() { [[ "$(cat "${T}/top/@/replaced-with" 2>/dev/null)" == "$1" ]]; }

echo "schedule"
reset
check "no source: refused (2)" test "$(rc H schedule "${old}")" = 2
check "no source: no marker written" test ! -e "${marker}"
check "unknown source: refused (2)" test "$(rc H schedule "${old}" whatever)" = 2
check "two sources in one word: refused (2)" test "$(rc H schedule "${old}" "app settings")" = 2
check "the whole list in one word: refused (2)" test "$(rc H schedule "${old}" "app settings drivers recovery driver-failure cli")" = 2
check "a part of a name: refused (2)" test "$(rc H schedule "${old}" driver)" = 2
check "unknown ring: refused (5)" test "$(rc H schedule ring-20200101-000000 app)" = 5
check "a bad ring name: refused (2)" test "$(rc H schedule '../etc' app)" = 2
check "no marker after the refusals" test ! -e "${marker}"
H schedule "${old}" app </dev/null >/dev/null 2>&1
check "marker names the ring" test "$(sed -n 's/^Ring=//p' "${marker}")" = "${old}"
check "marker names who asked" test "$(sed -n 's/^Source=//p' "${marker}")" = app
check "marker has the time" test "$(( $(now) - $(sed -n 's/^Time=//p' "${marker}") ))" -lt 5
check "marker has the start" test "$(sed -n 's/^Boot=//p' "${marker}")" = this-start
check "marker is private (0600)" test "$(stat -c %a "${marker}")" = 600
check "a call without a terminal is recorded as such" grep -q '^Tty=no' "${marker}"
check "the log says who asked" grep -q "asked by app" "${T}/rings.log"
check "status: pending is the ring" test "$(status_field pending)" = "${old}"
check "status: pending source" test "$(status_field pending_source)" = app
check "a ring waiting to be gone to cannot be deleted (4)" test "$(rc H delete "${old}")" = 4

echo "cancel"
H cancel >/dev/null 2>&1
check "cancel removes the marker" test ! -e "${marker}"
check "cancel is logged" grep -q "was cancelled" "${T}/rings.log"
check "status: nothing pending" test -z "$(status_field pending)"

echo "apply, not at shutdown"
reset
write_marker "${old}" settings "$(now)" this-start
unset FAKE_STOPPING
H apply >/dev/null 2>&1
check "the system keeps running: nothing replaced" no_replace
check "the marker stays for the real shutdown" test -e "${marker}"

echo "apply, a fresh request from this start"
export FAKE_STOPPING=1
H apply >/dev/null 2>&1
check "the system goes back to the ring" replaced_with "${old}"
check "the marker is gone" test ! -e "${marker}"
check "result: went back" test "$(result_field Result)" = went-back
check "result: the way back ring is named" test -n "$(result_field WayBack)"
check "result: who asked" test "$(result_field Source)" = settings
check "the way back ring exists" test -d "${T}/snap/$(result_field WayBack)"
check "the log has the going back" grep -q "went back to the ring ${old}" "${T}/rings.log"
check "the result file is the new system's" test -e "${T}/top/@${T}/state/rings-result"

echo "apply, the request is too old"
reset
write_marker "${old}" app "$(( $(now) - 90000 ))" this-start
H apply >/dev/null 2>&1
check "nothing replaced" no_replace
check "no way back ring made" test ! -e "${T}/counter"
check "the marker is gone" test ! -e "${marker}"
check "result: refused, too old" test "$(result_field Result):$(result_field Reason)" = refused:too-old
check "the refusal is logged with the reason" grep -q "REFUSED going back to ${old}: too-old" "${T}/rings.log"

echo "apply, a request just inside a day"
reset
write_marker "${old}" app "$(( $(now) - 86000 ))" this-start
H apply >/dev/null 2>&1
check "goes back" replaced_with "${old}"

echo "apply, a request from a previous start"
reset
write_marker "${old}" drivers "$(now)" an-older-start
H apply >/dev/null 2>&1
check "nothing replaced" no_replace
check "result: refused, other start" test "$(result_field Result):$(result_field Reason)" = refused:other-start
check "result keeps who asked" test "$(result_field Source)" = drivers

echo "apply, a marker of the old kind (the ring name alone)"
reset
printf '%s\n' "${old}" > "${marker}"
H apply >/dev/null 2>&1
check "nothing replaced" no_replace
check "result: refused, no record" test "$(result_field Reason)" = no-record
check "the marker is gone" test ! -e "${marker}"

echo "apply, a marker with no known source (written by hand)"
reset
write_marker "${old}" nobody "$(now)" this-start
H apply >/dev/null 2>&1
check "nothing replaced" no_replace
check "result: refused, unknown source" test "$(result_field Reason)" = unknown-source

echo "apply, a marker whose source is two names"
reset
write_marker "${old}" "app cli" "$(now)" this-start
H apply >/dev/null 2>&1
check "nothing replaced" no_replace
check "result: refused, unknown source" test "$(result_field Reason)" = unknown-source

echo "apply, a time in the future"
reset
write_marker "${old}" app "$(( $(now) + 4000 ))" this-start
H apply >/dev/null 2>&1
check "nothing replaced" no_replace
check "result: refused, from the future" test "$(result_field Reason)" = from-the-future

echo "apply, the ring is gone"
reset
write_marker ring-20200101-000000 app "$(now)" this-start
H apply >/dev/null 2>&1
check "nothing replaced" no_replace
check "result: refused, gone" test "$(result_field Reason)" = gone
check "the marker is gone" test ! -e "${marker}"

echo "apply, the replacement fails"
reset
write_marker "${old}" app "$(now)" this-start
FAKE_FAIL_REPLACE=1 H apply >/dev/null 2>&1 || true
check "nothing replaced" no_replace
check "the request does not stay for later" test ! -e "${marker}"
check "result: failed" test "$(result_field Result):$(result_field Reason)" = failed:replace

echo "apply, from pkexec (a person's call, not the shutdown)"
reset
write_marker "${old}" app "$(now)" this-start
check "refused (4)" test "$(PKEXEC_UID=1000 rc H apply)" = 4
check "nothing replaced" no_replace
check "the marker stays" test -e "${marker}"

echo "confirmed again"
reset
write_marker "${old}" app "$(( $(now) - 90000 ))" an-older-start
H schedule "${old}" app </dev/null >/dev/null 2>&1
H apply >/dev/null 2>&1
check "a request made again is honoured" replaced_with "${old}"

echo "status and the stale request"
reset
write_marker "${old}" app "$(( $(now) - 90000 ))" this-start
H index >/dev/null 2>&1
check "a refused request is not pending" test -z "$(status_field pending)"
check "but it is named" test "$(status_field stale):$(status_field stale_reason)" = "${old}:too-old"
check "and its ring is still not deletable (4)" test "$(rc H delete "${old}")" = 4

echo "the shutdown screen"
reset
write_marker "${old}" app "$(now)" this-start
H announce >/dev/null 2>&1
check "plymouth is told" grep -q "display-message --text=${id}-restore:The system is going back to how it was on" "${T}/plymouth.log"
reset
write_marker "${old}" app "$(( $(now) - 90000 ))" this-start
H announce >/dev/null 2>&1
check "nothing is said for a request that will be refused" test ! -e "${T}/plymouth.log"
unset FAKE_STOPPING
reset
write_marker "${old}" app "$(now)" this-start
H announce >/dev/null 2>&1
check "nothing is said when the system keeps running" test ! -e "${T}/plymouth.log"

echo "a failed driver change: only an explicit offer, never a silent request"
reset
check "driver-failure without an offer is refused (2)" test "$(rc H schedule "${old}" driver-failure)" = 2
check "no marker written" test ! -e "${marker}"
check "offer through pkexec is refused (4)" test "$(PKEXEC_UID=1000 rc H offer "${old}")" = 4
check "offer of an unknown ring is refused (5)" test "$(rc H offer ring-20200101-000000)" = 5
H offer "${old}" >/dev/null 2>&1
check "an offer writes no request" test ! -e "${marker}"
check "status names the offer" test "$(status_field offer)" = "${old}"
check "status: nothing is pending" test -z "$(status_field pending)"
check "driver-failure for another ring is refused (2)" test "$(rc H schedule "${new}" driver-failure)" = 2
H schedule "${old}" driver-failure </dev/null >/dev/null 2>&1
check "the explicit request is written, from driver-failure" test "$(sed -n 's/^Source=//p' "${marker}")" = driver-failure
export FAKE_STOPPING=1
H apply >/dev/null 2>&1
check "and carried out at the shutdown like any other" replaced_with "${old}"
unset FAKE_STOPPING
reset
printf 'Ring=%s\nTime=%s\n' "${old}" "$(( $(now) - 700000 ))" > "${T}/state/driver-failure"
H index >/dev/null 2>&1
check "an offer older than a week is not shown" test -z "$(status_field offer)"
check "and cannot be used (2)" test "$(rc H schedule "${old}" driver-failure)" = 2

echo
printf '%s checks, %s failed\n' "${checks}" "${fails}"
(( fails == 0 ))
