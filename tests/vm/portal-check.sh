#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Guest side of the portal check (Nightly 3, Block 1 items 2 and 3), run
# through tests/vm/vm-probe.sh in the test user's session:
#
#   PROBE_DIR=... PROBE_BASE=<installed system> PROBE_SCRIPT=tests/vm/portal-check.sh \
#     PROBE_UPLOAD=<folder> PROBE_AFTER=2 build/scripts/vm-slot.sh tests/vm/vm-probe.sh
#
# PROBE_UPLOAD holds: the built xdg-desktop-portal_*.deb with Packages and
# Release of a flat archive around it (Origin = the system's NAME), the
# selvara-appchooser .deb, the new held-stack pref, held-stack.py and
# held-stack.list, apps-graphics, graphics-check (rendered),
# tests/vm/update/screencast.py and tests/vm/atspi-press.py. Every result is a "RESULT <name> <PASS|FAIL>
# <details>" line of log/probe.txt; the screenshot at the end shows the
# screen sharing picker and the offer of the apps' graphics part.
# result() only prints, so "A && result PASS || result FAIL" cannot run both.
# shellcheck disable=SC2015
set -uo pipefail

up=/tmp/upload
work=/tmp/pcheck
rm -rf "${work}"
mkdir -p "${work}"
cd "${work}" || exit 1
id_="$(. /etc/os-release && echo "${ID}")"
libexec="/usr/libexec/${id_}"

result() { echo "RESULT $1 $2 ${3:-}"; }
pid() { systemctl --user show -p MainPID --value xdg-desktop-portal.service; }
windows() {
    local since tag=pcheck$RANDOM id
    printf '%s\n' 'for (const c of workspace.stackingOrder) { if (c.caption) console.log("win " + c.resourceClass + " | " + c.caption); }' > "/tmp/${tag}.js"
    since="$(date '+%Y-%m-%d %H:%M:%S')"
    id="$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss "/tmp/${tag}.js" "${tag}" | awk '{print $2}')"
    busctl --user call org.kde.KWin "/Scripting/Script${id}" org.kde.kwin.Script run >/dev/null
    sleep 1
    busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s "${tag}" >/dev/null
    rm -f "/tmp/${tag}.js"
    journalctl --user --since "${since}" -o cat --no-pager | sed -n 's/^js: win //p' | sort -u
}
cores() { coredumpctl list --no-pager --no-legend /usr/libexec/xdg-desktop-portal 2>/dev/null | wc -l; }

D=(--session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop)
P=org.freedesktop.portal

# The calls that crashed 1.20.3: a Request object with an invalid
# handle_token. PHASE is "before" or "after" (the result is judged by the
# host: before = crash expected, after = an InvalidArgument error and the
# same portal process).
tcall() {
    local name="$1" out before after
    shift
    systemctl --user start xdg-desktop-portal.service; sleep 1
    before="$(pid)"
    out="$(timeout 20 gdbus call "${D[@]}" --method "$@" 2>&1 | head -c 220)"
    sleep 2
    after="$(pid)"
    if [[ "${before}" == "${after}" && "${after}" != 0 ]] && systemctl --user is-active -q xdg-desktop-portal.service; then
        result "${phase}-token-${name}" alive "pid ${before}; reply: ${out}"
    else
        result "${phase}-token-${name}" crashed "pid ${before} -> ${after}; reply: ${out}"
    fi
}
token_battery() {
    phase="$1"
    local crashes0
    crashes0="$(cores)"
    tcall openuri-dash "${P}.OpenURI.OpenURI" "" "https://example.org" "{'handle_token': <'tok-en'>}"
    tcall openuri-empty "${P}.OpenURI.OpenURI" "" "https://example.org" "{'handle_token': <''>}"
    tcall filechooser-dash "${P}.FileChooser.OpenFile" "" "T" "{'handle_token': <'a-b'>}"
    tcall screenshot-dash "${P}.Screenshot.Screenshot" "" "{'handle_token': <'a-b'>}"
    tcall inhibit-amp "${P}.Inhibit.Inhibit" "" 8 "{'handle_token': <'Invalid-Token&'>}"
    echo "core dumps of the portal: ${crashes0} -> $(cores)"
}

echo "== versions"
dpkg-query -W xdg-desktop-portal xdg-desktop-portal-kde xdg-desktop-portal-gtk flatpak "${id_}-appchooser" 2>&1
flatpak list --columns=application,branch,origin 2>&1 | head -20

echo "== 1. before: Debian's 1.20.3+ds-1"
token_battery before

echo "== 2. held stack: the pin must give our version"
version="$(dpkg-deb -f "${up}"/xdg-desktop-portal_*.deb Version)"
echo "our version ${version}"
echo "deb [trusted=yes] file:${up} ./" | sudo tee /etc/apt/sources.list.d/pcheck-local.list >/dev/null
sudo apt-get update -q -o Dir::Etc::sourcelist=/etc/apt/sources.list.d/pcheck-local.list -o Dir::Etc::sourceparts=- -o APT::Get::List-Cleanup=0 2>&1 | tail -n 3
grep -A2 'src:xdg-desktop-portal:any' "/etc/apt/preferences.d/${id_}-held-stack.pref"
cand="$(apt-cache policy xdg-desktop-portal | sed -n 's/^  Candidate: //p')"
apt-cache policy xdg-desktop-portal | head -n 8
if [[ "${cand}" == 1.20.3+ds-1 ]]; then
    result held-old-pref PASS "with the 2.2.1 pref the candidate stays ${cand} (the update that brings the new pref cannot install ours in the same run)"
else
    result held-old-pref FAIL "candidate ${cand}"
fi
echo "-- held-stack.py on this system (old pref, ours not installed)"
gen="$(python3 -I "${up}/held-stack.py" "${up}/held-stack.list" 2>/dev/null | grep -A2 'src:xdg-desktop-portal:any')"
echo "${gen}"
if grep -q "Pin: version ${version}$" <<< "${gen}"; then
    result held-generator PASS "pins ${version}"
else
    result held-generator FAIL "${gen}"
fi
sudo cp "/etc/apt/preferences.d/${id_}-held-stack.pref" "${work}/old.pref"
sudo cp "${up}/${id_}-held-stack.pref" "/etc/apt/preferences.d/${id_}-held-stack.pref"
cand="$(apt-cache policy xdg-desktop-portal | sed -n 's/^  Candidate: //p')"
apt-cache policy xdg-desktop-portal | head -n 8
LC_ALL=C apt-get -s -q -o Debug::NoLocking=1 full-upgrade 2>/dev/null | grep -E '^(Inst|Remv) ' | grep -iE 'portal|^Remv' | head
if [[ "${cand}" == "${version}" ]]; then
    result held-new-pref PASS "candidate ${cand} at 990"
else
    result held-new-pref FAIL "candidate ${cand}"
fi

echo "== 3. install ours through apt, and the application chooser"
sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -q --no-install-recommends xdg-desktop-portal 2>&1 | tail -n 4
sudo DEBIAN_FRONTEND=noninteractive dpkg -i "${up}"/"${id_}"-appchooser_*.deb 2>&1 | tail -n 2
dpkg-query -W xdg-desktop-portal "${id_}-appchooser"
systemctl --user daemon-reload
systemctl --user restart xdg-desktop-portal.service
sleep 3

echo "== 4. after: the same calls"
token_battery after

echo "== 5. normal use"
cat > req.py <<'PY'
"""Calls a portal method with a handle_token and waits for its Response."""
import os, sys, time, gi
gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib
iface, method, sig = sys.argv[1], sys.argv[2], sys.argv[3]
args = sys.argv[4:]
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
token = "pcheck%d" % int(time.time() * 1000)
sender = bus.get_unique_name()[1:].replace(".", "_")
path = "/org/freedesktop/portal/desktop/request/%s/%s" % (sender, token)
loop = GLib.MainLoop()
answer = {}
def on_response(conn, s, p, i, name, params):
    answer["r"] = params.unpack()
    loop.quit()
bus.signal_subscribe("org.freedesktop.portal.Desktop", "org.freedesktop.portal.Request", "Response", path, None, Gio.DBusSignalFlags.NONE, on_response)
opts = {"handle_token": GLib.Variant("s", token)}
fdl = None
values = []
for a in args:
    if a.startswith("fd:"):
        fdl = Gio.UnixFDList.new()
        values.append(fdl.append(os.open(a[3:], os.O_RDONLY)))
    else:
        values.append(a)
values.append(opts)
t0 = time.time()
try:
    reply = bus.call_with_unix_fd_list_sync("org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
        "org.freedesktop.portal." + iface, method, GLib.Variant(sig, tuple(values)), None, Gio.DBusCallFlags.NONE, 30000, fdl, None)
except Exception as e:
    print("error %s" % e)
    sys.exit(1)
GLib.timeout_add_seconds(int(os.environ.get("WAIT", "20")), loop.quit)
loop.run()
print("response %s after %.1f s" % (answer.get("r", ("none",))[0] if answer else "none", time.time() - t0))
sys.exit(0 if answer and answer["r"][0] == 0 else 2)
PY
# OpenURI of a link: the default browser (the LibreWolf Flatpak) opens it.
out="$(WAIT=15 python3 req.py OpenURI OpenURI '(ssa{sv})' "" "https://example.org/" 2>&1)"
sleep 6
browser="$(pgrep -af librewolf | head -n 2)"
[[ "${out}" == "response 0"* && -n "${browser}" ]] && result openuri-link PASS "${out}; ${browser:0:120}" || result openuri-link FAIL "${out}; ${browser:0:120}"
flatpak kill io.gitlab.librewolf-community >/dev/null 2>&1; sleep 2

# The application chooser path: a store link and a .exe are answered at once.
printf 'MZ' > setup.exe
out="$(WAIT=10 python3 req.py OpenURI OpenURI '(ssa{sv})' "" "appstream://org.kde.kate" 2>&1)"
sleep 3
proc="$(pgrep -af "${id_}-store" | head -n1)"
[[ "${out}" == "response 0"* && -n "${proc}" ]] && result chooser-store-link PASS "${out}; ${proc}" || result chooser-store-link FAIL "${out}; ${proc}"
pkill -u "$(id -u)" -f "${id_}-store appstream" >/dev/null 2>&1
out="$(WAIT=10 python3 req.py OpenURI OpenFile '(sha{sv})' "" "fd:${work}/setup.exe" 2>&1)"
sleep 3
proc="$(pgrep -af "${id_}-windows-app" | head -n1)"
[[ "${out}" == "response 0"* && -n "${proc}" ]] && result chooser-exe PASS "${out}; ${proc}" || result chooser-exe FAIL "${out}; ${proc}"
pkill -u "$(id -u)" -f "${id_}-windows-app" >/dev/null 2>&1

# The file chooser, asked from inside the LibreWolf sandbox (its gdbus):
# the KDE backend shows its dialog, and its Cancel button (pressed through
# the accessibility tree, as a person would) closes it.
cancel_dialog() {
    local app
    for app in xdg-desktop-portal-kde org.freedesktop.impl.portal.desktop.kde; do
        python3 "${up}/atspi-press.py" "${app}" Cancel >/dev/null 2>&1 && return 0
    done
    return 1
}
handle="$(timeout 20 flatpak run --command=gdbus io.gitlab.librewolf-community call --session \
    --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop \
    --method org.freedesktop.portal.FileChooser.OpenFile "" "Open a picture" "{'handle_token': <'pcheckfc'>}" 2>&1)"
sleep 5
wins="$(windows)"
echo "${wins}"
dialog="$(grep -i 'Open a picture' <<< "${wins}" | head -n1)"
cancel_dialog; sleep 2
gone="$(windows | grep -ci 'Open a picture')"
[[ "${handle}" == *"/request/"* && -n "${dialog}" && "${gone}" == 0 ]] && result filechooser-flatpak PASS "${handle}; window ${dialog}; closed by Cancel" || result filechooser-flatpak FAIL "${handle}; windows: $(tr '\n' ';' <<< "${wins}"); still open after Cancel: ${gone}"
# The same from the host, as a GTK or Qt app does: Cancel answers 1.
WAIT=20 python3 req.py FileChooser SaveFile '(ssa{sv})' "" "Save a copy" > "${work}/fs.out" 2>&1 &
fs=$!
sleep 5
wins="$(windows)"
dialog="$(grep -i 'Save a copy' <<< "${wins}" | head -n1)"
cancel_dialog
wait "${fs}"
out="$(cat "${work}/fs.out")"
[[ -n "${dialog}" && "${out}" == "response 1"* ]] && result filechooser-host PASS "window ${dialog}; Cancel: ${out}" || result filechooser-host FAIL "${out}; $(tr '\n' ';' <<< "${wins}")"

# Settings through the KDE backend.
out="$(gdbus call "${D[@]}" --method ${P}.Settings.ReadOne org.freedesktop.appearance color-scheme 2>&1)"
[[ "${out}" == *"uint32"* ]] && result settings-kde PASS "${out}" || result settings-kde FAIL "${out}"

echo "== 6. the apps' graphics part for NVIDIA (fake module version)"
mkdir -p "${work}/fakesys/module/nvidia"
echo "550.163.01" > "${work}/fakesys/module/nvidia/version"
none="$(bash "${up}/apps-graphics" missing 2>&1)"
[[ -z "${none}" ]] && result gl-no-nvidia PASS "nothing without an NVIDIA module" || result gl-no-nvidia FAIL "${none}"
miss="$(APPS_GRAPHICS_TEST_SYS="${work}/fakesys" bash "${up}/apps-graphics" missing 2>&1)"
echo "${miss}"
grep -q '^flathub runtime/org.freedesktop.Platform.GL.nvidia-550-163-01/x86_64/1.4$' <<< "${miss}" \
    && result gl-missing PASS "${miss//$'\n'/; }" || result gl-missing FAIL "${miss//$'\n'/; }"
# A stand-in for Flathub's extension in a local repository: the computer
# has no internet. apps-graphics tries the runtime's remote (flathub,
# unreachable) and then the other remotes.
mkdir -p "${work}/ext/files/lib"
echo "stand-in for the test" > "${work}/ext/files/lib/README"
printf '[Runtime]\nname=org.freedesktop.Platform.GL.nvidia-550-163-01\n' > "${work}/ext/metadata"
flatpak build-export --runtime --arch=x86_64 "${work}/glrepo" "${work}/ext" 1.4 >/dev/null 2>&1
flatpak build-update-repo "${work}/glrepo" >/dev/null 2>&1
sudo flatpak remote-add --system --no-gpg-verify pcheck "file://${work}/glrepo" 2>&1
sudo env APPS_GRAPHICS_TEST_SYS="${work}/fakesys" bash "${up}/apps-graphics" install 2>&1 | grep -vE '^\s*$' | tail -n 8
inst="$(flatpak list --system --runtime --columns=ref,origin | grep nvidia)"
again="$(APPS_GRAPHICS_TEST_SYS="${work}/fakesys" bash "${up}/apps-graphics" missing 2>&1)"
[[ -n "${inst}" && -z "${again}" ]] && result gl-install PASS "${inst}" || result gl-install FAIL "installed: ${inst}; still missing: ${again}"
sudo flatpak uninstall --system --noninteractive -y org.freedesktop.Platform.GL.nvidia-550-163-01 >/dev/null 2>&1

echo "== 7. screen sharing reaches the picker; the login offer for the apps' graphics part"
python3 "${up}/screencast.py" 60 > "${work}/screencast.out" 2>&1 &
sleep 8
wins="$(windows)"
cat "${work}/screencast.out"
pick="$(grep -iE 'portal' <<< "${wins}" | head -n1)"
grep -q starting "${work}/screencast.out" && [[ -n "${pick}" ]] && result screencast-picker PASS "window ${pick}" || result screencast-picker FAIL "$(tr '\n' ';' < "${work}/screencast.out"); $(tr '\n' ';' <<< "${wins}")"
sudo install -m 0755 "${up}/apps-graphics" "${libexec}/apps-graphics"
timeout 12 dbus-monitor --session "interface='org.freedesktop.Notifications',member='Notify'" > "${work}/notify.out" 2>&1 &
sleep 1
APPS_GRAPHICS_TEST_SYS="${work}/fakesys" sh "${up}/graphics-check" > "${work}/gc.out" 2>&1 &
sleep 4
offer="$(grep -A12 'member=Notify' "${work}/notify.out" | grep -E 'string "(Apps|Install)' | tr -s ' ' | tr '\n' ' ')"
echo "notification: ${offer}"
[[ "${offer}" == *"Apps can"* ]] && result gl-offer PASS "${offer}" || result gl-offer FAIL "$(head -c 600 "${work}/notify.out")"
journalctl --user -b -o cat --no-pager | grep -i "apps lack" | tail -n 1
gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.GetServerInformation 2>&1
echo "== portal journal"
journalctl --user -b --no-pager -o cat -u xdg-desktop-portal.service | grep -viE '^(Started|Starting|Stopping|Stopped)' | tail -n 15
echo "== portal still up: $(systemctl --user is-active xdg-desktop-portal.service), core dumps $(cores)"
sudo rm -f /etc/apt/sources.list.d/pcheck-local.list
