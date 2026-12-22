#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# Shared layer of the VM checks (sourced, never run). One check runs on its
# own copy-on-write overlay of a prepared base (tests/vm/harness/prep-base.sh),
# so every check starts from the same known state, inside a slot given by
# build/scripts/vm-slot.sh.
#
# Before sourcing: H_OUT (results folder), H_BASE (prepared base folder:
# disk.qcow2, efivars.fd, known_hosts, manifest.txt), H_WORK (scratch, the
# overlay goes in H_WORK/vm). Optional: DEVVM_GPU, DEVVM_RESOLUTION,
# DEVVM_SECOND_DISPLAY, H_SCALE (output scale set after the session starts).
#
# Results: h_res PASS|FAIL-product|FAIL-test TEXT writes H_OUT/result.txt.
# Input: h_click NAME clicks a control by accessible name with the real
# pointer and proves the click landed (the pointer is where it was sent, and
# the tree, the focus, the windows or the picture changed); h_press NAME does
# the control's accessibility action; h_drag moves a held button between two
# verified points. A click that does not land is logged as CLICK-NOT-LANDED
# in H_OUT/harness.log and returns 3, so a check can never read a missed
# click as a product verdict.
# shellcheck disable=SC2034

# shellcheck source=../../../build/scripts/lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/../../../build/scripts/lib.sh"
load_config
H_HERE="${REPO_ROOT}/tests/vm/harness"
H_DEVVM="${REPO_ROOT}/build/devvm/devvm.sh"
H_OWN="${DISTRO_ID}"
# Helpers live in a folder that survives a reboot; /tmp/ui-test is a link to
# it, made again at every boot by tmpfiles.d (prep-base.sh), for older tests.
H_UI=/var/lib/${DISTRO_ID}-test/ui
: "${H_OUT:?H_OUT}" "${H_WORK:?H_WORK}"
[[ -z "${H_MODE:-}" ]] || export DEVVM_RESOLUTION="${H_MODE}" DEVVM_MODE="${H_MODE}"
export DEVVM_INSTANCE=uefi DEVVM_VM_DIR="${H_WORK}/vm" ISOTEST_USER="${ISOTEST_USER:-tester}"
export DEVVM_GPU="${DEVVM_GPU:-software}"
mkdir -p "${H_OUT}"
H_LOG="${H_OUT}/harness.log"
H_FAILED=0
H_COMPLETED=0

hlog() { printf '[%s] %s\n' "$(date +%H:%M:%S)" "$*" >> "${H_LOG}"; }
h_vm() { timeout "${H_TIMEOUT:-300}" "${H_DEVVM}" ssh "$@"; }
h_session() { h_vm "export XDG_RUNTIME_DIR=/run/user/\$(id -u) WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus; $*"; }
h_ui() { local a q=""; for a in "$@"; do q+=" $(printf '%q' "${a}")"; done; h_session "python3 -I ${H_UI}/ui.py${q}"; }
h_res() { # PASS|FAIL-product|FAIL-test TEXT
    printf '%s %s\n' "$1" "$2" | tee -a "${H_OUT}/result.txt"
    [[ "$1" == PASS ]] || H_FAILED=1
}
h_ok() { if "$@" >/dev/null 2>&1; then return 0; fi; return 1; }
h_shot() { "${H_DEVVM}" screenshot "${H_OUT}/$1.png" >/dev/null 2>&1 || hlog "screenshot $1 failed"; }
h_qmp() { python3 -I "${REPO_ROOT}/build/devvm/qmp.py" "${DEVVM_VM_DIR}/qmp.sock" "$@"; }
# A screen dump that leaves the pointer where it is (devvm.sh screenshot
# moves it to the middle of the screen, which would end a drag or a hover).
h_still() { h_qmp screendump "{\"filename\": \"$(realpath -m "$1")\", \"format\": \"png\"}" >/dev/null 2>&1 || hlog "screen dump $1 failed"; }
h_key() { "${H_DEVVM}" key "$1" >/dev/null; }
h_type() { # plain text, letters digits space and a few signs
    local i c k
    for ((i = 0; i < ${#1}; i++)); do
        c="${1:i:1}"
        case "${c}" in
            [a-z0-9]) k="${c}" ;;
            [A-Z]) k="shift-${c,,}" ;;
            ' ') k="spc" ;; '.') k="dot" ;; '-') k=minus ;; '_') k=shift-minus ;; '/') k=slash ;; ',') k=comma ;;
            *) hlog "h_type: cannot type '${c}'"; return 1 ;;
        esac
        h_key "${k}"
    done
}

# The shell process: its name is cut to 15 characters by the kernel, so it
# is always matched on the command line (pgrep -f), never on the name.
h_running() { # program (full name, /usr/bin/ prefix implied)
    h_vm "pgrep -u ${ISOTEST_USER} -f '^(/usr/bin/)?$1( |\$)'" 2>/dev/null
}
h_wait_session() {
    local _
    for _ in $(seq "${1:-150}"); do
        h_running "${H_OWN}-shell" >/dev/null && return 0
        sleep 3
    done
    return 1
}

# ---- VM lifecycle ---------------------------------------------------------
h_slot_ports_free() {
    local port=$((2223 + 10 * (${DEVVM_SLOT:-1} - 1)))
    ! ss -Htln | awk '{print $4}' | sed 's/.*://' | grep -qx "${port}"
}
h_up() {
    [[ -n "${DEVVM_SLOT:-}" ]] || die "h_up: run through build/scripts/vm-slot.sh"
    [[ -r "${H_BASE}/disk.qcow2" && -r "${H_BASE}/manifest.txt" ]] || die "h_up: ${H_BASE} is not a prepared base (prep-base.sh)"
    h_slot_ports_free || die "h_up: the SSH port of slot ${DEVVM_SLOT} is in use by a VM that is not ours"
    rm -rf "${H_WORK}/vm"; install -d "${H_WORK}/vm"
    # A copy-on-write overlay: the prepared base is never written.
    qemu-img create -q -f qcow2 -F qcow2 -b "$(realpath "${H_BASE}/disk.qcow2")" "${H_WORK}/vm/disk.qcow2"
    cp --reflink=auto "${H_BASE}/efivars.fd" "${H_WORK}/vm/"
    [[ ! -r "${H_BASE}/known_hosts" ]] || cp "${H_BASE}/known_hosts" "${H_WORK}/vm/"
    chmod 644 "${H_WORK}"/vm/*
    trap h_down EXIT
    hlog "slot ${DEVVM_SLOT}, gpu ${DEVVM_GPU}, mode ${DEVVM_RESOLUTION}, second display ${DEVVM_SECOND_DISPLAY:-0}, base ${H_BASE}"
    "${H_DEVVM}" start >> "${H_LOG}" 2>&1 || die "VM did not start"
    local _
    for _ in $(seq 90); do h_vm true 2>/dev/null && break; sleep 5; done
    h_wait_session || { h_shot session-missing; die "no session"; }
    sleep "${H_SETTLE:-15}"
    # The prepared base finished the first-run Welcome; if it is open anyway
    # (a product matter, recorded), it is closed before the check.
    if h_ui windows 2>/dev/null | grep -q "\"cls\": \"${H_OWN}-welcome\""; then
        h_shot welcome-at-login
        echo "NOTE the Welcome was open at login although the base finished it (welcome-at-login.png): closed before the check" >> "${H_OUT}/result.txt"
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${H_OWN}-welcome( |\$)'; true"
        sleep 2
    fi
    h_helpers
    h_versions
    # The card's EDID offers the wanted mode; KWin may keep another one it
    # remembered, so the mode is set, then the scale.
    if ! h_session "kscreen-doctor -o" 2>/dev/null | sed 's/\x1b\[[0-9;]*m//g' | grep -q "${DEVVM_RESOLUTION}@[0-9.]*\*"; then
        h_session "kscreen-doctor output.1.mode.${DEVVM_RESOLUTION}@60" >> "${H_LOG}" 2>&1 || h_session "kscreen-doctor output.1.mode.${DEVVM_RESOLUTION}" >> "${H_LOG}" 2>&1
        sleep 6
    fi
    if [[ -n "${H_SCALE:-}" && "${H_SCALE}" != 1 ]]; then
        h_session "kscreen-doctor output.1.scale.${H_SCALE}" >> "${H_LOG}" 2>&1
        sleep 6
    fi
    h_layout > "${H_OUT}/screens.json"
    hlog "screens $(cat "${H_OUT}/screens.json")"
}
h_down() {
    local rc=$?
    # The overlay is thrown away: QEMU quits at once instead of an ACPI
    # shutdown that can take two minutes and hold the slot.
    h_qmp quit >/dev/null 2>&1 || true
    sleep 2
    "${H_DEVVM}" stop >/dev/null 2>&1
    rm -f "${H_WORK}/vm/disk.qcow2"
    if (( ! H_COMPLETED )); then echo "OVERALL FAIL-test (the run stopped before the checks finished, exit ${rc}: test infrastructure, no product verdict)" >> "${H_OUT}/result.txt"
    elif (( H_FAILED )); then echo "OVERALL FAIL" >> "${H_OUT}/result.txt"; else echo "OVERALL PASS" >> "${H_OUT}/result.txt"; fi
}
# Copies the guest helpers again (the base has them; a check may carry newer ones).
h_helpers() {
    h_vm "sudo install -d -m 0755 -o ${ISOTEST_USER} ${H_UI}"
    local f
    for f in "${H_HERE}/ui.py" "${REPO_ROOT}"/tests/vm/update/{press,names,extents}.py "${REPO_ROOT}/tests/vm/walk/states.py"; do
        h_vm "cat > ${H_UI}/$(basename "${f}")" < "${f}"
    done
    h_vm "test -L /tmp/ui-test || ln -sfn ${H_UI} /tmp/ui-test"
}
# The package versions in the guest must be those of the prepared base,
# which prep-base.sh asserted against the package folder.
h_versions() {
    h_vm "dpkg-query -W -f='\${Package}\t\${Version}\n'" > "${H_OUT}/versions-all.txt" 2>&1
    local pkg ver bad=0
    while IFS=$'\t' read -r pkg ver; do
        [[ -n "${pkg}" ]] || continue
        if ! grep -qxF "${pkg}	${ver}" "${H_OUT}/versions-all.txt"; then
            echo "INVALID: ${pkg} is not ${ver} in the guest" | tee -a "${H_OUT}/result.txt"
            bad=1
        fi
    done < "${H_BASE}/manifest.txt"
    (( ! bad )) || die "the guest does not hold the package versions of the folder"
    grep -E "^${H_OWN}-(base|shell|design)	" "${H_OUT}/versions-all.txt" | sed 's/^/installed: /' >> "${H_OUT}/result.txt"
    # The install log of the base names them too (prep-base.sh asserted it).
    local p
    [[ -s "${H_BASE}/manifest.txt" ]] || { echo "base without a package folder: the update check asserts its own versions" >> "${H_OUT}/result.txt"; return 0; }
    for p in shell design; do
        ver="$(awk -F'\t' -v p="${H_OWN}-${p}" '$1==p {print $2}' "${H_BASE}/manifest.txt")"
        grep -qF -e "Setting up ${H_OWN}-${p}:amd64 (${ver})" -e "Setting up ${H_OWN}-${p} (${ver})" "${H_BASE}/prep-log/install.log" \
            && echo "install log: ${H_OWN}-${p} ${ver} set up" >> "${H_OUT}/result.txt" \
            || { echo "INVALID: ${H_OWN}-${p} ${ver} not in the base's install log" | tee -a "${H_OUT}/result.txt"; die "install log"; }
    done
    echo "package folder: $(cat "${H_BASE}/debs-folder.txt" 2>/dev/null)" >> "${H_OUT}/result.txt"
}
h_theme() { # dark|light
    local scheme="${DISTRO_NAME}Dark"
    [[ "$1" == light ]] && scheme="${DISTRO_NAME}Light"
    h_session "plasma-apply-colorscheme ${scheme}" >> "${H_LOG}" 2>&1
    sleep "${2:-5}"
}
h_settings_stop() { h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${H_OWN}-settings( |\$)'; systemctl --user stop h-app.service; true" >/dev/null 2>&1; sleep 1; }
h_settings_open() { # kcm, [language]
    h_settings_stop
    local lang="${2:-en}" loc=en_US.UTF-8
    [[ "${lang}" == it ]] && loc=it_IT.UTF-8
    h_session "systemd-run --user --quiet --collect --unit=h-app --setenv=LANGUAGE=${lang} --setenv=LANG=${loc} --setenv=LC_ALL=${loc} ${H_OWN}-settings $1"
    local _
    for _ in $(seq 30); do h_ui find "${H_OWN}-settings" --contains --app settings >/dev/null 2>&1 && break; h_ui windows 2>/dev/null | grep -q '"Selvara Settings\|Settings' && break; sleep 1; done
    sleep "${H_PAGE_SETTLE:-6}"
}

# ---- pointer -------------------------------------------------------------
# The USB tablet's absolute range 0..32767 covers the bounding box of every
# output in KWin's logical coordinates, whatever the scale and the mode, so
# a logical point maps to the tablet without the physical size. Every move
# is checked against KWin's cursor position and corrected once.
h_layout() { h_ui screens; }
H_BBOX=""
h_bbox() {
    [[ -n "${H_BBOX}" ]] && { echo "${H_BBOX}"; return; }
    H_BBOX="$(h_layout | python3 -I -c 'import json,sys
s=json.load(sys.stdin)
x0=min(o["x"] for o in s); y0=min(o["y"] for o in s); x1=max(o["x"]+o["w"] for o in s); y1=max(o["y"]+o["h"] for o in s)
print(x0, y0, x1-x0, y1-y0)')"
    echo "${H_BBOX}"
}
h_layout_changed() { H_BBOX=""; }
h_abs() { # X Y (logical) -> tablet events
    local bx by bw bh ax ay
    read -r bx by bw bh <<<"$(h_bbox)"
    ax=$(( ( ($1 - bx) * 32767 + bw / 2 ) / bw )); ay=$(( ( ($2 - by) * 32767 + bh / 2 ) / bh ))
    (( ax < 0 )) && ax=0; (( ay < 0 )) && ay=0; (( ax > 32767 )) && ax=32767; (( ay > 32767 )) && ay=32767
    h_qmp input-send-event "{\"events\": [{\"type\": \"abs\", \"data\": {\"axis\": \"x\", \"value\": ${ax}}}, {\"type\": \"abs\", \"data\": {\"axis\": \"y\", \"value\": ${ay}}}]}" >/dev/null
}
h_cursor() { h_ui cursor; }
h_pointer() { # X Y logical; returns 1 when KWin's cursor is not within 3 px
    # Closed loop: the point sent is corrected by what KWin reports, so a
    # layout that changed (a display moved or rotated) is followed.
    local cx cy try sx="$1" sy="$2"
    for try in 1 2 3 4; do
        h_abs "${sx}" "${sy}"
        sleep 0.4
        read -r cx cy <<<"$(h_cursor)"
        [[ -n "${cx}" ]] || { hlog "pointer: KWin gave no cursor position"; return 1; }
        cx="${cx%.*}"; cy="${cy%.*}"
        if (( cx - $1 <= 3 && $1 - cx <= 3 && cy - $2 <= 3 && $2 - cy <= 3 )); then
            return 0
        fi
        hlog "pointer: sent ${sx},${sy} for ${1},${2}, KWin has ${cx},${cy} (try ${try})"
        # First a fresh layout with the point itself (a display moved),
        # then a correction by what KWin reports.
        if (( try == 1 )); then
            h_layout_changed
        else
            sx=$(( sx + $1 - cx )); sy=$(( sy + $2 - cy ))
        fi
    done
    return 1
}
h_button() { # down|up [left|right|middle]
    local d=true; [[ "$1" == up ]] && d=false
    h_qmp input-send-event "{\"events\": [{\"type\": \"btn\", \"data\": {\"down\": ${d}, \"button\": \"${2:-left}\"}}]}" >/dev/null
}
h_digest() { h_ui digest; }
h_modkey() { # down|up ctrl|shift|alt
    local d=true; [[ "$1" == up ]] && d=false
    h_qmp input-send-event "{\"events\": [{\"type\": \"key\", \"data\": {\"down\": ${d}, \"key\": {\"type\": \"qcode\", \"data\": \"$2\"}}}]}" >/dev/null
}
h_pixels_differ() { # a.png b.png [min changed pixels]
    python3 -I - "$1" "$2" "${3:-1500}" <<'PY'
import sys
from PIL import Image, ImageChops
a = Image.open(sys.argv[1]).convert("L"); b = Image.open(sys.argv[2]).convert("L")
if a.size != b.size:
    sys.exit(0)
d = ImageChops.difference(a, b).point(lambda v: 255 if v > 24 else 0)
n = d.histogram()[255]
sys.exit(0 if n >= int(sys.argv[3]) else 1)
PY
}
# h_find NAME [ui.py options]: prints "X Y W H" of the control, global logical.
h_find() {
    local name="$1"; shift
    h_ui find "${name}" "$@" 2>>"${H_LOG}" | python3 -I -c 'import json,sys
d=json.loads(sys.stdin.read() or "null")
if not d or not d.get("rect"): sys.exit(1)
print(*d["rect"])'
}
# h_click NAME [ui.py options]: a real click on the centre of the control,
# proven to have landed. H_CLICK_BUTTON=right for a context menu.
h_click() {
    local name="$1"; shift
    local rect x y w h before after tag="${name//[^A-Za-z0-9]/_}"
    rect="$(h_find "${name}" --wait "${H_FIND_WAIT:-10}" "$@")" || {
        h_ui dump > "${H_OUT}/click-notfound-${tag}.txt" 2>&1
        hlog "CLICK-NOT-FOUND ${name} ($*): tree in click-notfound-${tag}.txt"
        return 2
    }
    read -r x y w h <<<"${rect}"
    # The pointer first, then the state before: the hover and the cursor
    # itself are not counted as the click's effect.
    h_pointer $((x + w / 2)) $((y + h / 2)) || { hlog "CLICK-NOT-LANDED ${name}: the pointer could not be placed at $((x + w / 2)),$((y + h / 2))"; return 3; }
    sleep 0.8
    before="$(h_digest)"
    h_still "${H_WORK}/click-before.png"
    h_button down "${H_CLICK_BUTTON:-left}"; sleep 0.08; h_button up "${H_CLICK_BUTTON:-left}"
    sleep "${H_CLICK_SETTLE:-1.5}"
    after="$(h_digest)"
    if [[ "${before}" != "${after}" ]]; then
        hlog "click ${name} at $((x + w / 2)),$((y + h / 2)): landed (${before} -> ${after})"
        return 0
    fi
    # The tree may not change (a canvas, a menu of another process): the picture.
    h_still "${H_WORK}/click-after.png"
    if h_pixels_differ "${H_WORK}/click-before.png" "${H_WORK}/click-after.png" 400; then
        hlog "click ${name} at $((x + w / 2)),$((y + h / 2)): landed (the picture changed)"
        return 0
    fi
    cp "${H_WORK}/click-before.png" "${H_OUT}/notlanded-${tag}-before.png" 2>/dev/null
    cp "${H_WORK}/click-after.png" "${H_OUT}/notlanded-${tag}-after.png" 2>/dev/null
    hlog "CLICK-NOT-LANDED ${name} at $((x + w / 2)),$((y + h / 2)): nothing changed (notlanded-${tag}-*.png)"
    return 3
}
# h_click_at X Y: the same proof for a point (a canvas, the desktop).
h_click_at() {
    local before after
    h_pointer "$1" "$2" || { hlog "CLICK-NOT-LANDED at $1,$2: pointer not placed"; return 3; }
    sleep 0.8
    before="$(h_digest)"
    h_still "${H_WORK}/click-before.png"
    h_button down "${H_CLICK_BUTTON:-left}"; sleep 0.08; h_button up "${H_CLICK_BUTTON:-left}"
    sleep "${H_CLICK_SETTLE:-1.5}"
    after="$(h_digest)"
    [[ "${before}" != "${after}" ]] && { hlog "click at $1,$2: landed (${before} -> ${after})"; return 0; }
    h_still "${H_WORK}/click-after.png"
    h_pixels_differ "${H_WORK}/click-before.png" "${H_WORK}/click-after.png" 400 && { hlog "click at $1,$2: landed (the picture changed)"; return 0; }
    hlog "CLICK-NOT-LANDED at $1,$2: nothing changed"
    return 3
}
# h_press NAME [ui.py options]: the accessibility action, the way a screen
# reader presses it; proven by a change of the tree or the windows.
h_press() {
    local name="$1"; shift
    local before after
    before="$(h_digest)"
    h_ui press "${name}" --wait "${H_FIND_WAIT:-10}" "$@" >> "${H_LOG}" 2>&1 || { hlog "PRESS-FAILED ${name} ($*)"; return 2; }
    sleep "${H_CLICK_SETTLE:-1.5}"
    after="$(h_digest)"
    [[ "${before}" != "${after}" ]] && return 0
    hlog "PRESS-NO-EFFECT ${name}: nothing changed in the tree or the windows"
    return 3
}
# h_drag X0 Y0 X1 Y1: held left button from one verified point to another,
# in steps (drag thresholds and hover targets see motion), released at the end.
h_drag() {
    local x0="$1" y0="$2" x1="$3" y1="$4" i n="${H_DRAG_STEPS:-16}"
    h_pointer "${x0}" "${y0}" || { hlog "DRAG-NOT-STARTED at ${x0},${y0}"; return 3; }
    # H_DRAG_MOD=ctrl|shift|alt holds that key through the whole drag (Ctrl:
    # copy); several keys are separated by spaces ("ctrl shift").
    # H_DRAG_MOD_LATE=1 presses them once the drag has started, as people
    # usually do (a key held at the press changes the selection in Files).
    local k
    if [[ "${H_DRAG_MOD_LATE:-0}" != 1 ]]; then for k in ${H_DRAG_MOD:-}; do h_modkey down "${k}"; done; fi
    h_button down; sleep 0.4
    for ((i = 1; i <= n; i++)); do
        h_abs $((x0 + (x1 - x0) * i / n)) $((y0 + (y1 - y0) * i / n)); sleep 0.06
        if (( i == 4 )) && [[ "${H_DRAG_MOD_LATE:-0}" == 1 ]]; then for k in ${H_DRAG_MOD:-}; do h_modkey down "${k}"; done; sleep 0.2; fi
    done
    sleep "${H_DRAG_HOVER:-0.8}"
    if ! h_pointer "${x1}" "${y1}"; then
        h_button up; for k in ${H_DRAG_MOD:-}; do h_modkey up "${k}"; done; hlog "DRAG-NOT-AT-TARGET ${x1},${y1}"; return 3
    fi
    h_still "${H_OUT}/${H_DRAG_SHOT:-drag-hover}.png"
    h_button up
    sleep 0.5
    for k in ${H_DRAG_MOD:-}; do h_modkey up "${k}"; done
    sleep 1
    hlog "drag ${x0},${y0} -> ${x1},${y1}: done"
}
h_center() { local x y w h; read -r x y w h <<<"$1"; echo "$((x + w / 2)) $((y + h / 2))"; }
# h_drag_names FROM TO [ui.py options for both]
h_drag_names() {
    local a b
    a="$(h_find "$1" --wait 10 "${@:3}")" || { hlog "DRAG source ${1} not found"; return 2; }
    b="$(h_find "$2" --wait 10 "${@:3}")" || { hlog "DRAG target ${2} not found"; return 2; }
    # shellcheck disable=SC2046
    h_drag $(h_center "${a}") $(h_center "${b}")
}
