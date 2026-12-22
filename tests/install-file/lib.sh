#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Helpers for the install-file checks: to be sourced after hold.sh has the VM
# ready. HOLD_DIR is the folder of the VM copy, FIXTURES the folder that
# make-fixtures.sh filled, RESULTS where pictures and logs go.

. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config
DEVVM_SLOT="$(cat "${HOLD_DIR:?}/slot")"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${HOLD_DIR}" DEVVM_SLOT
DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
# The accessibility helper to copy into the guest as /tmp/guest.py (put).
export GUEST="${REPO_ROOT}/tests/smoke/guest.py"
APP="${DISTRO_ID}-install-file"
# Expanded in the guest.
# shellcheck disable=SC2016
SESSION='export XDG_RUNTIME_DIR=/run/user/$(id -u) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/$(id -u)/bus; export $(systemctl --user show-environment | grep -E "^(XDG_CURRENT_DESKTOP|KDE_[A-Z_]*|XDG_SESSION_TYPE|QT_[A-Z_]*|XDG_DATA_DIRS|XDG_CONFIG_DIRS|WAYLAND_DISPLAY|DESKTOP_SESSION|XDG_SESSION_DESKTOP)=" | tr "\n" " ");'
failures=0

vm() { "${DEVVM}" ssh "${SESSION} $*"; }

ok() { log "ok: $*"; }
bad() { log "FAIL: $*"; failures=$((failures + 1)); }

# check WHAT CMD...: runs CMD in the guest and reports.
check() {
    local what="$1"
    shift
    if vm "$@" >/dev/null 2>&1; then ok "${what}"; else bad "${what}"; fi
}

# The accessibility calls of tests/smoke/guest.py, aimed at the install window.
a11y() { vm "SMOKE_SHELL_APP=${APP} python3 /tmp/guest.py $*"; }

put() { # local-file remote-path
    "${DEVVM}" ssh "cat > '$2'" < "$1"
}

shot() {
    "${DEVVM}" screenshot "${RESULTS}/$1.png" >/dev/null 2>&1 || true
}
