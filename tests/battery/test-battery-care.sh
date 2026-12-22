#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Battery care (ADR-0484 to ADR-0486): the real helper script against fake
# /sys and /var/lib trees (BATTERY_CARE_ROOT): what the probe says for a
# laptop with both levels, a laptop whose firmware has no limit, a desktop, a
# fixed-value driver and a read-only file; that a choice writes the right
# levels in the order the drivers need; that "off" puts the firmware's own
# values back and leaves nothing behind; that the remembered choice is set
# again after the firmware forgot it.
#
# Usage: test-battery-care.sh [HELPER]   (default: the helper in the source)
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HELPER="${1:-${HERE}/../../packages/distro-base/battery-care/battery-care}"
WORK="$(mktemp -d)"
trap 'rm -rf "${WORK}"' EXIT
# The helper is a template: fill in the branding as the package build does.
sed -e 's/@DISTRO_ID@/selvara/g' -e 's/@DISTRO_MAINTAINER@/Selvara/g' "${HELPER}" >"${WORK}/battery-care"
chmod +x "${WORK}/battery-care"
HELPER="${WORK}/battery-care"
export BATTERY_CARE_WAIT=0

failures=0
checks=0

check() {
    local what="$1" want="$2" got="$3"
    checks=$((checks + 1))
    if [[ "${got}" != "${want}" ]]; then
        printf 'FAIL %s\n  want: %s\n  got:  %s\n' "${what}" "${want//$'\n'/ | }" "${got//$'\n'/ | }"
        failures=$((failures + 1))
    fi
}

# A fake computer: make_tree NAME; then add supplies.
make_tree() {
    ROOT="${WORK}/$1"
    rm -rf "${ROOT}"
    mkdir -p "${ROOT}/sys/class/power_supply" "${ROOT}/sys/module" "${ROOT}/var/lib"
}

supply() { # supply NAME TYPE [SCOPE]
    mkdir -p "${ROOT}/sys/class/power_supply/$1"
    printf '%s\n' "$2" >"${ROOT}/sys/class/power_supply/$1/type"
    [[ -n "${3:-}" ]] && printf '%s\n' "$3" >"${ROOT}/sys/class/power_supply/$1/scope"
    return 0
}

attr() { # attr SUPPLY FILE VALUE [MODE]
    local file="${ROOT}/sys/class/power_supply/$1/$2"
    printf '%s\n' "$3" >"${file}"
    chmod "${4:-644}" "${file}"
}

driver_loaded() { mkdir -p "${ROOT}/sys/module/$1"; }

run() { BATTERY_CARE_ROOT="${ROOT}" BATTERY_CARE_TRACE=1 "${HELPER}" "$@" 2>&1; }
runq() { BATTERY_CARE_ROOT="${ROOT}" "${HELPER}" "$@" 2>/dev/null; }
value() { tr -d '[:space:]' <"${ROOT}/sys/class/power_supply/$1/$2"; }
field() { sed -n "s/^$2=//p" <<<"$1"; }

# --- the probe ---------------------------------------------------------------

make_tree thinkpad
supply AC Mains
supply BAT0 Battery
attr BAT0 charge_control_start_threshold 96
attr BAT0 charge_control_end_threshold 100
driver_loaded thinkpad_acpi
out="$(runq probe)"
check "probe: laptop with both levels is supported" yes "$(field "${out}" supported)"
check "probe: all five choices" 60,80,85,90,95 "$(field "${out}" choices)"
check "probe: nothing chosen" off "$(field "${out}" limit)"
check "probe: driver" thinkpad_acpi "$(field "${out}" driver)"

make_tree nolimit
supply AC Mains
supply BAT0 Battery
out="$(runq probe)"
check "probe: laptop without the files is not supported" no "$(field "${out}" supported)"
check "probe: reason no-interface" no-interface "$(field "${out}" reason)"
check "probe: no choices" "" "$(field "${out}" choices)"

make_tree desktop
supply AC Mains
out="$(runq probe)"
check "probe: desktop is not supported" no "$(field "${out}" supported)"
check "probe: reason no-battery" no-battery "$(field "${out}" reason)"

make_tree mouse
supply AC Mains
supply hidpp_battery_0 Battery Device
attr hidpp_battery_0 charge_control_end_threshold 100
out="$(runq probe)"
check "probe: a mouse's battery does not count" no-battery "$(field "${out}" reason)"

make_tree fixed
supply BAT0 Battery
attr BAT0 charge_control_end_threshold 100
driver_loaded lg_laptop
out="$(runq probe)"
check "probe: fixed-value driver is supported" yes "$(field "${out}" supported)"
check "probe: fixed-value driver offers only 80" 80 "$(field "${out}" choices)"

make_tree readonly
supply BAT0 Battery
attr BAT0 charge_control_end_threshold 100 444
out="$(runq probe)"
check "probe: a read-only file is not supported" no "$(field "${out}" supported)"

make_tree toshiba
supply BAT1 Battery
attr BAT1 charge_control_end_threshold 100
driver_loaded toshiba_acpi
check "probe: toshiba offers only 80" 80 "$(field "$(runq probe)" choices)"

# --- choosing and writing ----------------------------------------------------

make_tree thinkpad
supply AC Mains
supply BAT0 Battery
attr BAT0 charge_control_start_threshold 96
attr BAT0 charge_control_end_threshold 100
driver_loaded thinkpad_acpi
out="$(run set 80)"
check "set 80: start is lowered before the end" \
    "write BAT0/charge_control_start_threshold 75
write BAT0/charge_control_end_threshold 80" "$(grep '^write' <<<"${out}")"
check "set 80: end level" 80 "$(value BAT0 charge_control_end_threshold)"
check "set 80: start level" 75 "$(value BAT0 charge_control_start_threshold)"
check "set 80: remembered" 80 "$(grep '^limit=' "${ROOT}/var/lib/"*/battery-care.conf 2>/dev/null | cut -d= -f2)"
check "set 80: the probe sees it" 80 "$(field "$(runq probe)" limit)"

out="$(run set 95)"
check "set 95 after 80: end is raised before the start" \
    "write BAT0/charge_control_end_threshold 95
write BAT0/charge_control_start_threshold 90" "$(grep '^write' <<<"${out}")"

out="$(run set 95)"
check "set the same again: nothing is written" "" "$(grep '^write' <<<"${out}" || true)"

# The firmware forgets (a power cycle): apply sets the choice again.
attr BAT0 charge_control_end_threshold 100
attr BAT0 charge_control_start_threshold 96
runq apply >/dev/null
check "apply: end level again" 95 "$(value BAT0 charge_control_end_threshold)"
check "apply: start level again" 90 "$(value BAT0 charge_control_start_threshold)"

out="$(run set off)"
check "off: end is full" 100 "$(value BAT0 charge_control_end_threshold)"
check "off: the firmware's start level is back" 96 "$(value BAT0 charge_control_start_threshold)"
check "off: nothing is left behind" "" "$(ls "${ROOT}"/var/lib/*/battery-care.conf 2>/dev/null || true)"
check "off: the probe says off" off "$(field "$(runq probe)" limit)"

# Nothing was chosen: apply writes nothing at all.
out="$(run apply)"
check "apply with no choice writes nothing" "" "$(grep '^write' <<<"${out}" || true)"
# What someone else set in the firmware is left alone.
attr BAT0 charge_control_end_threshold 90
runq apply >/dev/null
check "apply with no choice leaves the firmware's level" 90 "$(value BAT0 charge_control_end_threshold)"

# --- a Dell: the thresholds count only in Custom mode ------------------------

make_tree dell
supply BAT0 Battery
attr BAT0 charge_control_start_threshold 50
attr BAT0 charge_control_end_threshold 100
attr BAT0 charge_types "Trickle Fast [Standard] Adaptive Custom"
driver_loaded dell_laptop
out="$(run set 60)"
check "dell: start 55 before end 60" \
    "write BAT0/charge_control_start_threshold 55
write BAT0/charge_control_end_threshold 60
write BAT0/charge_types Custom" "$(grep '^write' <<<"${out}")"
printf 'Trickle Fast Standard Adaptive [Custom]\n' >"${ROOT}/sys/class/power_supply/BAT0/charge_types"
out="$(run set off)"
check "dell off: the original mode is back" "Standard" "$(grep '^write BAT0/charge_types' <<<"${out}" | cut -d' ' -f3)"
check "dell off: the original start level is back" 50 "$(value BAT0 charge_control_start_threshold)"

# --- one level only (asus, lg, toshiba) --------------------------------------

make_tree asus
supply BAT0 Battery
attr BAT0 charge_control_end_threshold 100
driver_loaded asus_wmi
out="$(run set 85)"
check "end-only: only the end is written" "write BAT0/charge_control_end_threshold 85" "$(grep '^write' <<<"${out}")"

make_tree fixed
supply BAT0 Battery
attr BAT0 charge_control_end_threshold 100
driver_loaded lg_laptop
set +e
run set 60 >/dev/null
check "fixed driver: 60 is refused" 3 "$?"
set -e
run set 80 >/dev/null
check "fixed driver: 80 is written" 80 "$(value BAT0 charge_control_end_threshold)"

# --- refusals ----------------------------------------------------------------

make_tree nolimit
supply BAT0 Battery
set +e
run set 80 >/dev/null
check "unsupported: set is refused" 3 "$?"
run set 77 >/dev/null
check "a level that is not offered is refused" 2 "$?"
run bogus >/dev/null
check "unknown command" 2 "$?"
set -e

printf '%s checks, %s failed\n' "${checks}" "${failures}"
[[ "${failures}" == 0 ]]
