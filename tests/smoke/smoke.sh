#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Smoke test of the desktop in the running dev VM: session and services,
# every shell surface opened and closed through its accessible controls or
# its keyboard shortcut, and the key applications started from the dock.
# Screenshots and the report go to out/smoke/. Exits non-zero if any check
# fails. Usage: tests/smoke/smoke.sh (or make smoke)
set -euo pipefail

# shellcheck source=../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../build/scripts/lib.sh"
load_config

DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
OUT="${REPO_ROOT}/out/smoke${DEVVM_INSTANCE:+-${DEVVM_INSTANCE}}"
REPORT="${OUT}/report.txt"
GUEST_DIR="/tmp/${DISTRO_ID}-smoke"
SHELL_APP="${DISTRO_ID}-shell"
passed=0
failed=0

vm() {
    # A bound on every remote command, so a stuck one fails its check.
    timeout 120 "${DEVVM}" ssh "$@"
}

# Runs a command in the guest user's graphical session environment.
session() {
    vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 SMOKE_SHELL_APP='${SHELL_APP}'; $*"
}

guest() {
    local args=() arg
    for arg in "$@"; do
        args+=("'${arg}'")
    done
    session "python3 -I ${GUEST_DIR}/guest.py ${args[*]}"
}

key() {
    "${DEVVM}" key "$1"
    sleep 0.3
}

# shellcheck source=perf.sh
. "${REPO_ROOT}/tests/smoke/perf.sh"

shot() {
    "${DEVVM}" screenshot "${OUT}/$1.png" >/dev/null
}

record() {
    local status="$1" name="$2"
    printf '%-4s %s\n' "${status}" "${name}" | tee -a "${REPORT}"
    if [[ "${status}" == ok ]]; then
        passed=$((passed + 1))
    else
        failed=$((failed + 1))
    fi
}

check() {
    local name="$1"
    shift
    if "$@" >>"${OUT}/details.log" 2>&1; then
        record ok "${name}"
    else
        record FAIL "${name}"
    fi
}

# --- session and services -------------------------------------------------

check_session_env() {
    session "systemctl --user show-environment" | grep -qx "DESKTOP_SESSION=${DISTRO_ID}"
}

check_units() {
    session "systemctl --user is-active ${SHELL_APP}.service plasma-kwin_wayland.service" >/dev/null &&
        ! session "systemctl --user is-active --quiet plasma-plasmashell.service"
}

check_no_failed_units() {
    local user system
    user="$(session "systemctl --user --failed --no-legend --plain" || true)"
    system="$(vm "systemctl --failed --no-legend --plain" || true)"
    printf 'failed user units: %s\nfailed system units: %s\n' "${user:-none}" "${system:-none}"
    [[ -z "${user}" && -z "${system}" ]]
}

# The shell owns the bus names it took over from plasmashell (ADR-0109).
check_bus_names() {
    local name pid shell_pid
    shell_pid="$(session "systemctl --user show -P MainPID ${SHELL_APP}.service")"
    for name in org.freedesktop.Notifications org.kde.plasmashell com.canonical.Unity; do
        pid="$(session "busctl --user status ${name}" | sed -n 's/^PID=//p')"
        echo "${name}: pid ${pid:-none}, shell ${shell_pid}"
        [[ "${pid}" == "${shell_pid}" ]] || return 1
    done
}

check_krunner_absent() {
    vm "test ! -e /usr/bin/krunner" &&
        ! session "busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus StartServiceByName su org.kde.krunner 0" &&
        ! vm "pgrep -f libexec/DiscoverNotifier"
}

check_os_release() {
    vm ". /etc/os-release && test \"\${ID}\" = '${DISTRO_ID}' && test \"\${NAME}\" = '${DISTRO_NAME}'"
}

# System surfaces carry the name (ADR-0128): console greeting, sessions,
# About module in place of KDE's.
check_system_branding() {
    vm "head -n1 /etc/issue | grep -q '^${DISTRO_NAME} '" &&
        [[ "$(vm "ls /usr/share/wayland-sessions /usr/share/xsessions | grep '\\.desktop\$' | LC_ALL=C sort | tr '\\n' ' '")" == "${DISTRO_ID}-x11.desktop ${DISTRO_ID}.desktop " ]] &&
        vm "ls /usr/lib/*/qt6/plugins/plasma/kcms/systemsettings/kcm_${DISTRO_ID}_{about,privacy,clipboard}.so" &&
        ! vm "ls /usr/lib/*/qt6/plugins/plasma/kcms/kcm_about-distro.so" 2>/dev/null
}

# Secure by default (ADR-0171): AppArmor is enabled and enforcing profiles.
check_apparmor() {
    local enabled enforcing
    enabled="$(vm "cat /sys/module/apparmor/parameters/enabled")"
    enforcing="$(vm "sudo aa-status --enforced")"
    echo "AppArmor enabled: ${enabled}, profiles in enforce mode: ${enforcing}"
    [[ "${enabled}" == Y ]] && (( enforcing > 0 ))
}

check_clipboard_db_mode() {
    local mode
    mode="$(vm "stat -c %a ~/.local/share/${SHELL_APP}/clipboard.sqlite")"
    echo "clipboard database mode ${mode}"
    [[ "${mode}" == 600 ]]
}

# Puts a key of the user's config back to the system default and tells the
# shell. kwriteconfig6 --delete leaves a "Key[$d]" marker that would hide
# the system default from then on, so the marker goes too.
reset_key() {
    local file="$1" group="$2" key="$3"
    session "kwriteconfig6 --file ${file} --group ${group} --key ${key} --notify --delete" &&
        vm "sed -i '/^${key}\\[\\\$d\\]\$/d' ~/.config/${file}"
}

# Settings > Clipboard turns recording off at once, and clears the history
# through the shell's D-Bus interface (ADR-0147). The previous setting is
# restored afterwards.
check_clipboard_settings() {
    local count="python3 -c \"import sqlite3,os;print(sqlite3.connect(os.path.expanduser('~/.local/share/${SHELL_APP}/clipboard.sqlite')).execute('select count(*) from items').fetchone()[0])\""
    local before after
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Clipboard --key Enabled --notify false" || return 1
    sleep 1
    before="$(vm "${count}")"
    session "echo smoke-disabled-\$RANDOM | wl-copy >/dev/null 2>&1"
    sleep 2
    after="$(vm "${count}")"
    reset_key "${DISTRO_ID}rc" Clipboard Enabled
    echo "items while off: ${before} -> ${after}"
    [[ "${before}" == "${after}" ]] || return 1
    session "busctl --user call org.${DISTRO_ID}.Shell /Clipboard org.${DISTRO_ID}.Clipboard clearAll" || return 1
    sleep 1
    after="$(vm "${count}")"
    echo "items after clear: ${after}"
    [[ "${after}" == 0 ]]
}

# The optional top bar stats appear as soon as Settings switches them on
# (ADR-0149), and go away again.
check_topbar_stats() {
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group TopBar --key ShowMemory --notify true" &&
        guest showing "Top Bar/Memory use" &&
        reset_key "${DISTRO_ID}rc" TopBar ShowMemory &&
        guest hidden "Top Bar/Memory use"
}

# --- shell surfaces -------------------------------------------------------

check_always_visible() {
    guest showing "Top Bar" "Dock" "Desktop" &&
        guest showing "Top Bar/Clipboard" "Top Bar/Network" "Top Bar/Control Center" &&
        guest showing "Dock/Applications" "Dock/Trash"
}

# Opens a popup with a control, checks it shows, screenshots it, closes it
# with Escape and checks it hides.
check_popup() {
    local control="$1" surface="$2" name="$3"
    guest press "${control}" &&
        guest showing "${surface}" &&
        shot "${name}" &&
        key esc &&
        guest hidden "${surface}"
}

check_clipboard_capture() {
    local text="smoke clipboard ${RANDOM}"
    session "printf '%s' '${text}' | wl-copy >/dev/null 2>&1" &&
        guest press "Top Bar/Clipboard" &&
        guest showing "Clipboard" &&
        guest contains "Clipboard/Clipboard history" "${text}" &&
        shot clipboard &&
        key esc &&
        guest hidden "Clipboard"
}

# A notification shows as a popup, then appears in the history, which opens
# from the clock (the last item of the top bar).
# True when the top right of the screen, under the top bar, changed between
# two screenshots: a popup is really drawn. (The accessibility tree is not
# enough: it listed popups KWin never showed, ADR-0148.)
region_changed() {
    python3 - "${OUT}/$1.png" "${OUT}/$2.png" <<'PY'
import sys
from PIL import Image, ImageChops
a, b = (Image.open(path).convert("RGB") for path in sys.argv[1:3])
width, height = a.size
box = (width - width // 4, height // 30, width, height // 4)
diff = ImageChops.difference(a.crop(box), b.crop(box)).convert("L")
changed = sum(1 for value in diff.getdata() if value > 24) / (diff.width * diff.height)
print(f"popup area changed: {changed:.1%}")
sys.exit(0 if changed > 0.02 else 1)
PY
}

# The Welcome app opens full screen at every login until it is finished
# (the product's first run); the shell's checks need the desktop, so the
# test finishes it, as a user would.
finish_welcome() {
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Welcome --key Finished true; pkill -x ${DISTRO_ID}-welcome || true" >/dev/null 2>&1
    sleep 1
}

check_notification() {
    local summary="Smoke test ${RANDOM}"
    shot notification-before &&
        session "gdbus call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.Notify smoke 0 dialog-information '${summary}' 'Notification body' '[]' '{}' 30000" &&
        sleep 3 &&
        shot notification &&
        region_changed notification-before notification &&
        guest press "Top Bar/Top bar/#-1" &&
        guest showing "Notification History" &&
        guest contains "Notification History" "${summary}" 25 &&
        shot notification-history &&
        key esc &&
        guest hidden "Notification History"
}

# The launcher (ADR-0160): opens from the dock; its icons and the Utilities
# folder's carry no duplicate names, no system tools or KDE names, and none
# is cut by the screen's edges.
# Dock and window motion (ADR-0162): a starting application's dock icon
# bounces for up to 10 s, and minimizing uses KWin's Magic Lamp (the
# genie) aimed at the dock icon. KWin runs no animated effect on a software
# renderer such as the dev VM's llvmpipe, so the effect itself is checked
# by hand on a GPU; this checks the configuration that turns both on.
check_motion_config() {
    [[ "$(session "kreadconfig6 --file kwinrc --group Plugins --key magiclampEnabled")" == true ]] &&
        [[ "$(session "kreadconfig6 --file klaunchrc --group TaskbarButtonSettings --key Timeout")" == 10 ]] &&
        [[ "$(session "kreadconfig6 --file klaunchrc --group FeedbackStyle --key TaskbarButton")" == true ]]
}

# Screen-reader audit (docs/brief.md 8.3): every control a screen reader can
# reach has a name, on the desktop, in each panel of the shell, and on our
# own Settings pages. KDE's hosted pages are left to KDE.
check_accessible_names() {
    local target page ok=0
    guest unnamed || ok=1
    for target in "Top Bar/Control Center" "Top Bar/Clipboard" "Top Bar/Network" "Dock/Applications"; do
        guest press "${target}" >/dev/null && sleep 1.5 && { guest unnamed || { echo "in ${target}"; ok=1; }; }
        key esc
        sleep 0.5
    done
    for page in landingpage "${DISTRO_ID}_appearance" "${DISTRO_ID}_dock" "${DISTRO_ID}_accessibility" "${DISTRO_ID}_trackpad" "${DISTRO_ID}_privacy"; do
        session "systemd-run --user --quiet --collect ${DISTRO_ID}-settings kcm_${page}"
        sleep 3
        guest unnamed "${DISTRO_ID}-settings" || { echo "on kcm_${page}"; ok=1; }
    done
    stop_app "${DISTRO_ID}-settings"
    session "pkill -f '^${DISTRO_ID}-settings' || true"
    return "${ok}"
}

# Shell proportions at every scale (ADR-0163). Every shell surface is
# sized from tokens in logical pixels, so at 100, 125, 150 and 200% the top
# bar, a dock icon and a launcher icon keep the same logical size and the
# same proportions; at 100% the top bar is about half a dock icon, as on
# macOS. The display's own scale is restored afterwards.
check_scale_proportions() {
    local output original scale ok=0
    read -r output original < <(session "kscreen-doctor -j" | python3 -c '
import json, sys
o = next(o for o in json.load(sys.stdin)["outputs"] if o["enabled"])
print(o["name"], o["scale"])')
    [[ -n "${output}" ]] || { echo "no enabled output"; return 1; }
    : >"${OUT}/proportions.txt"
    for scale in 1 1.25 1.5 2; do
        session "kscreen-doctor output.${output}.scale.${scale}" >/dev/null 2>&1 || { ok=1; break; }
        sleep 4
        guest enable >/dev/null 2>&1
        {
            guest extents "Top Bar" | sed "s/^/${scale}\t/"
            guest extents "Dock/Files" | sed "s/^/${scale}\t/"
            guest press "Dock/Applications" && sleep 1 &&
                guest extents "Applications/Files" | sed "s/^/${scale}\t/"
            key esc
        } >>"${OUT}/proportions.txt" || ok=1
        shot "scale-${scale}"
    done
    session "kscreen-doctor output.${output}.scale.${original}" >/dev/null 2>&1
    sleep 4
    guest enable >/dev/null 2>&1
    (( ok == 0 )) || return 1
    python3 - "${OUT}/proportions.txt" <<'PY'
import sys
from collections import defaultdict

sizes = defaultdict(dict)
for line in open(sys.argv[1]):
    scale, path, _x, _y, width, height = line.rstrip("\n").split("\t")
    sizes[path][scale] = (int(width), int(height))
ok = True
for path, by_scale in sizes.items():
    print(path, by_scale)
    if len(by_scale) != 4:
        print(f"{path}: measured at {len(by_scale)} of 4 scales")
        ok = False
    # One logical pixel of rounding at fractional scales. The top bar spans
    # the screen, so only its height counts.
    w0, h0 = by_scale.get("1", (0, 0))
    for w, h in by_scale.values():
        if (path != "Top Bar" and abs(w - w0) > 1) or abs(h - h0) > 1:
            print(f"{path}: logical size changes with the scale")
            ok = False
            break
bar = sizes["Top Bar"].get("1", (0, 0))[1]
icon = sizes["Dock/Files"].get("1", (0, 0))[1]
if not (icon and 0.35 <= bar / icon <= 0.65):
    print(f"top bar {bar} px against a dock icon of {icon} px: not the macOS proportion")
    ok = False
sys.exit(0 if ok else 1)
PY
}

# The launcher in one of its two styles (ADR-0161, ADR-0176): "fullscreen"
# (default) or "panel", the dock panel. The style is switched live through
# <id>rc, which the shell watches; the default is restored afterwards.
set_launcher_style() {
    session "kwriteconfig6 --file ${DISTRO_ID}rc --group Launcher --key Style --notify $1" && sleep 1
}

check_launcher() {
    local style="$1"
    set_launcher_style "${style}" || return 1
    check_launcher_style "${style}"
    local status=$?
    set_launcher_style fullscreen
    return "${status}"
}

# Windows have round corners on all four sides (ADR-0179): KWin runs the
# rounded corners effect with our radius, and a terminal window is shot for
# the gallery, dark and light.
check_window_corners() {
    local loaded size exclusions ok=0
    loaded="$(session "busctl --user get-property org.kde.KWin /Effects org.kde.kwin.Effects loadedEffects")" || return 1
    [[ "${loaded}" == *kwin4_effect_shapecorners* ]] || { echo "the rounded corners effect is not loaded"; ok=1; }
    size="$(vm "kreadconfig6 --file kwinrc --group Round-Corners --key Size")"
    echo "corner radius: ${size}"
    # The window radius of the design (docs/beta1-spec.md 6.7, kwinrc).
    [[ "${size}" == 12 ]] || ok=1
    # KWin types the shell's layer surfaces as normal windows (ADR-0179):
    # the effect must leave them alone.
    exclusions="$(vm "kreadconfig6 --file kwinrc --group Round-Corners --key Exclusions")"
    [[ ",${exclusions}," == *",${SHELL_APP},"* ]] || { echo "the shell is not excluded from the effect"; ok=1; }
    session "systemd-run --user --quiet --collect --unit=app-smoke-corners konsole" || return 1
    sleep 6
    shot window-corners
    session "systemctl --user stop app-smoke-corners.service" >/dev/null 2>&1 || true
    return "${ok}"
}

# The full-screen launcher leaves the dock in view, above it (ADR-0176):
# the dock's Files icon looks the same with the launcher open as closed
# (covered, it would show the launcher's blurred wallpaper instead).
check_launcher_keeps_dock() {
    local dock files
    set_launcher_style fullscreen || return 1
    dock="$(guest extents "Dock")" && files="$(guest extents "Dock/Files")" || return 1
    shot dock-closed
    guest press "Dock/Applications" && guest showing "Applications" || return 1
    sleep 1.5
    shot dock-under-launcher
    key esc
    sleep 1
    python3 - "${OUT}/dock-closed.png" "${OUT}/dock-under-launcher.png" "${dock}" "${files}" <<'PY'
import sys
from PIL import Image, ImageChops, ImageStat

closed, opened, dock, files = sys.argv[1:]
dock_height = int(dock.split("\t")[4])
_, x, y, w, h = files.split("\t")
x, y, w, h = int(x), int(y), int(w), int(h)
a = Image.open(closed).convert("RGB")
b = Image.open(opened).convert("RGB")
# The dock is anchored to the bottom of the screen.
top = a.height - dock_height + y
box = (x + w // 4, top + h // 4, x + 3 * w // 4, top + 3 * h // 4)
difference = sum(ImageStat.Stat(ImageChops.difference(a.crop(box), b.crop(box))).mean) / 3
print(f"Files icon at {box}: mean difference {difference:.1f}")
sys.exit(0 if difference < 12 else 1)
PY
}

check_launcher_style() {
    local style="$1"
    guest press "Dock/Applications" &&
        guest showing "Applications" &&
        sleep 1 &&
        guest buttons "Applications" >"${OUT}/launcher-${style}-items.txt" &&
        shot "launcher-${style}" &&
        guest press "Applications/Folder Utilities" &&
        sleep 1 &&
        guest buttons "Applications" >"${OUT}/launcher-${style}-folder.txt" &&
        shot "launcher-${style}-folder" &&
        key esc &&
        key esc &&
        guest hidden "Applications" &&
        python3 - "${OUT}/launcher-${style}-items.txt" "${OUT}/launcher-${style}-folder.txt" <<'PY'
import sys
from collections import Counter

FORBIDDEN = ("KDE", "Info Center", "Install System", "Konsole", "Dolphin", "Discover",
             "System Settings", "Partition Manager", "Crash", "Spectacle")
SCREEN_WIDTH, SCREEN_HEIGHT = 1920, 1080
ok = True
grid_names = set()
for path in sys.argv[1:]:
    rows = [line.rstrip("\n").split("\t") for line in open(path) if line.strip()]
    # The page dots are buttons too, without icons to check. With a folder
    # open, the grid's icons stay under it: the folder's own are the rest.
    tiles = [(name, *map(int, rest)) for name, *rest in rows
             if not name.startswith("Page ") and name not in grid_names]
    if not grid_names:
        grid_names = {name for name, *_ in tiles}
    print(f"{path}: {len(tiles)} icons")
    for name, count in Counter(name for name, *_ in tiles).items():
        if count > 1:
            print(f"duplicate name: {name}")
            ok = False
    for name, x, y, w, h in tiles:
        if any(word in name for word in FORBIDDEN):
            print(f"system tool or KDE name: {name}")
            ok = False
        if x < 0 or y < 0 or x + w > SCREEN_WIDTH or y + h > SCREEN_HEIGHT:
            print(f"cut by the screen edge: {name} at {x},{y} {w}x{h}")
            ok = False
    # Two icons drawn over each other mean a broken grid.
    for i, (name, x, y, w, h) in enumerate(tiles):
        for other, ox, oy, ow, oh in tiles[i + 1:]:
            if x < ox + ow and ox < x + w and y < oy + oh and oy < y + h:
                print(f"overlapping icons: {name} and {other}")
                ok = False
sys.exit(0 if ok else 1)
PY
}

# Search (ADR-0220, named Search since the Apple name was dropped): typing
# filters its grid of applications ("file" finds Files).
check_spotlight_key() {
    local combo="$1" name="$2"
    key "${combo}" &&
        guest showing "Search" &&
        key f && key i && key l && key e &&
        guest count "Search/Matching Applications" 1 &&
        shot "${name}" &&
        key esc &&
        guest hidden "Search"
}

# Stops an application through the systemd unit the launcher started it
# in: a stop requested from systemd ends cleanly, where a kill would leave
# a failed unit behind.
stop_app() {
    # Native applications run in app-<id>@<n>.service, Flatpak ones in
    # app-flatpak-<id>-<n>.scope.
    # An application stopped this way may exit with an error status: clear
    # it so the failed-units check of the next run does not count it.
    session "systemctl --user stop 'app-$1@*.service' 'app-flatpak-$1-*.scope'; systemctl --user reset-failed 'app-$1@*.service' 'app-flatpak-$1-*.scope' 2>/dev/null || true"
}

# Starts an application from its dock icon and waits for its window's
# accessible application to appear, then closes it.
check_dock_launch() {
    local item="$1" app="$2" desktop_id="$3"
    guest press "Dock/${item}" &&
        guest app "${app}" 30 &&
        shot "app-${app}" &&
        stop_app "${desktop_id}"
}

# The default terminal (kitty, shown as the Terminal; not a Qt application,
# so checked by its process instead of its accessible application).
check_terminal_launch() {
    guest press "Dock/Terminal" &&
        vm "for _ in \$(seq 30); do pgrep -x kitty >/dev/null && exit 0; sleep 1; done; exit 1" &&
        sleep 2 &&
        shot app-terminal &&
        stop_app kitty && session "pkill -x kitty || true"
}

# The dock shows only installed apps (ADR-0200): without a browser it must
# show no browser icon at all; with Firefox, the icon must start it.
check_browser_launch() {
    if ! vm "flatpak info org.mozilla.firefox >/dev/null 2>&1"; then
        guest hidden "Dock/Firefox"
        return
    fi
    guest press "Dock/Firefox" &&
        vm "for _ in \$(seq 60); do pgrep -f /app/lib/firefox/firefox >/dev/null && exit 0; sleep 1; done; exit 1" &&
        sleep 8 &&
        shot app-firefox &&
        stop_app org.mozilla.firefox
}

main() {
    "${DEVVM}" status >/dev/null 2>&1 || die "the dev VM is not running: make vm-start"
    rm -rf "${OUT}"
    mkdir -p "${OUT}"
    : >"${REPORT}"
    vm "rm -rf ${GUEST_DIR} && mkdir -p ${GUEST_DIR}"
    vm "cat > ${GUEST_DIR}/guest.py" <"${REPO_ROOT}/tests/smoke/guest.py"
    finish_welcome

    # SMOKE_PERF_ONLY=1 runs only the performance checks, =memory only the
    # low-memory test, =kwin only KWin's animations.
    if [[ "${SMOKE_PERF_ONLY:-}" == kwin ]]; then
        check "performance: KWin animations" check_perf_kwin_effects
        printf '\n%d passed, %d failed. Logs in %s\n' "${passed}" "${failed}" "${OUT}" | tee -a "${REPORT}"
        (( failed == 0 ))
        return
    fi
    if [[ "${SMOKE_PERF_ONLY:-}" == memory ]]; then
        check "memory settings for 4 GB (ADR-0173)" check_memory_setup
        check "performance: low memory" check_perf_memory_pressure
        printf '\n%d passed, %d failed. Logs in %s\n' "${passed}" "${failed}" "${OUT}" | tee -a "${REPORT}"
        (( failed == 0 ))
        return
    fi
    if [[ -z "${SMOKE_PERF_ONLY:-}" ]]; then
    # On the host, before the VM checks (ADR-0171).
    check "no jargon in interface strings" python3 -I "${REPO_ROOT}/tests/lint/strings.py" "${REPO_ROOT}"
    check "every colour and font size from the design tokens" python3 -I "${REPO_ROOT}/tests/lint/consistency.py" "${REPO_ROOT}"
    check "every control has a name for screen readers" python3 -I "${REPO_ROOT}/tests/lint/accessibility.py" "${REPO_ROOT}"
    check "every text colour reaches WCAG AA" python3 -I "${REPO_ROOT}/tests/lint/contrast.py" "${REPO_ROOT}"
    check "the glass of the bar stays in Panorama" python3 -I "${REPO_ROOT}/tests/shell/check-panorama-glass.py"
    check "every feature has a Welcome page and a slide" python3 -I "${REPO_ROOT}/tests/features/check-features.py"
    check "session is ${DISTRO_ID}" check_session_env
    check "shell and KWin running, plasmashell not running" check_units
    check "no failed systemd units" check_no_failed_units
    check "shell owns the notification, OSD and badge bus names" check_bus_names
    check "KRunner application and Discover notifier absent" check_krunner_absent
    check "os-release carries the branding" check_os_release
    check "console, sessions and About page carry the branding" check_system_branding
    check "clipboard database is private (0600)" check_clipboard_db_mode
    check "AppArmor enabled and enforcing" check_apparmor

    check "accessibility bus on, shell registered" guest enable
    finish_welcome
    key esc
    check "top bar, dock and desktop visible" check_always_visible
    shot desktop
    check "control center opens and closes" check_popup "Top Bar/Control Center" "Control Center" control-center
    check "system menu opens from the logo" check_popup "Top Bar/${DISTRO_NAME} menu" "System Menu" system-menu
    check "clipboard captures a copy and shows it" check_clipboard_capture
    check "clipboard settings apply at once and clear the history" check_clipboard_settings
    check "top bar stats can be switched on" check_topbar_stats
    check "notification popup and history" check_notification
    check "dock launch bounce and minimize genie configured" check_motion_config
    check "same proportions at 100, 125, 150 and 200%" check_scale_proportions
    check "every control has a name for screen readers" check_accessible_names
    check "launcher full screen (default)" check_launcher fullscreen
    check "launcher as a dock panel" check_launcher panel
    check "full-screen launcher keeps the dock in view" check_launcher_keeps_dock
    check "windows have round corners (ADR-0179)" check_window_corners
    # The macOS scheme is the default (ADR-0159): the physical Alt key is
    # Command and the physical Super key is Option.
    check "Search on Option+Space (physical Super+Space)" check_spotlight_key meta_l-spc spotlight-meta-space
    check "Search on Command+Space (physical Alt+Space)" check_spotlight_key alt-spc spotlight-alt-space
    check "Search on Option+F2 (Alt+F2)" check_spotlight_key meta_l-f2 spotlight-alt-f2
    check "the default terminal starts from the dock" check_terminal_launch
    check "Files starts from the dock" check_dock_launch Files dolphin org.kde.dolphin
    check "Settings starts from the dock" check_dock_launch Settings "${DISTRO_ID}-settings" "${DISTRO_ID}-settings"
    check "the browser in the dock is installed and starts" check_browser_launch
    check "memory settings for 4 GB (ADR-0173)" check_memory_setup
    fi

    # Last: they restart the session and the shell (ADR-0158).
    # SMOKE_SKIP_PERF=1 leaves them out, while the host is busy with
    # something else (an ISO build) and timings would mean nothing.
    if [[ -z "${SMOKE_SKIP_PERF:-}" ]]; then
    check "performance: session start-up" check_perf_startup
    check "performance: idle memory" check_perf_idle_memory
    check "performance: shell idle CPU" check_perf_idle_cpu
    check "performance: shell animations, main thread, input latency" check_perf_frames
    check "performance: own apps start time" check_perf_app_launch
    check "performance: low memory" check_perf_memory_pressure
    fi

    printf '\n%d passed, %d failed. Screenshots and logs in %s\n' "${passed}" "${failed}" "${OUT}" | tee -a "${REPORT}"
    (( failed == 0 ))
}

main "$@"
