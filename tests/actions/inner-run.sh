#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The part of run.sh that runs inside the throw-away system image.
set -euo pipefail

# The packages built in this checkout (design only when it was built), over
# the image's own.
debs=()
for package in design shell; do
    for deb in /packages/distro-"${package}"/"${DISTRO_ID}"-"${package}"_*_amd64.deb; do
        [[ -f "${deb}" ]] && debs+=("${deb}")
    done
done
dpkg -i --force-depends --force-confnew "${debs[@]}" >/dev/null 2>&1
export HOME=/tmp/home XDG_CONFIG_HOME=/tmp/home/.config XDG_DATA_HOME=/tmp/home/.local/share XDG_RUNTIME_DIR=/tmp/xdg
mkdir -p "${XDG_CONFIG_HOME}" "${XDG_DATA_HOME}" "${XDG_RUNTIME_DIR}"
chmod 700 "${XDG_RUNTIME_DIR}"
export QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1
export QML_IMPORT_PATH=/tests/qml

# shellcheck disable=SC2016
{
# The unit test as the package build runs it: a session bus, no shortcut
# daemon.
echo "== the registry (unit test)"
unit=0
dbus-run-session -- /build/actionregistrytest > /tmp/unit.log 2>&1 || unit=1
grep -E "^(FAIL|Totals)" /tmp/unit.log || true
if (( unit )); then echo "FAIL! the unit test failed"; fi

dbus-run-session -- bash -c '
set -euo pipefail
/usr/lib/x86_64-linux-gnu/libexec/kglobalacceld >/tmp/kglobalacceld.log 2>&1 &
for _ in $(seq 100); do
    dbus-send --session --print-reply --dest=org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus.NameHasOwner string:org.kde.kglobalaccel 2>/dev/null | grep -q "boolean true" && break
    sleep 0.1
done
status=0
echo "== the registry against the shortcut daemon"
/build/actionservicetest || status=1
echo "== the menu of the shell"
QT_MESSAGE_PATTERN="%{message}" timeout 60 /build/qml-host /tests/qml/MenuTest.qml ${MENU_ARGS} 2>&1 | grep -E "^(PASS|FAIL)|qml:|Error|error" || true
exit "${status}"
'
} 2>&1 | tee /tmp/run.log
if grep -q "^FAIL\|FAIL!" /tmp/run.log; then exit 1; fi
if ! grep -q "^PASS the registry's menu signal opens the menu" /tmp/run.log; then echo "the menu test did not run"; exit 1; fi
