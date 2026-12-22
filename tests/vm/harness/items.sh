#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Davide
# SPDX-License-Identifier: GPL-3.0-or-later
# The checks run by tests/vm/harness/run.sh (sourced after lib.sh). Each
# item_X writes h_res lines: PASS, FAIL-product (the product did the wrong
# thing, evidence named) or FAIL-test (the harness could not drive or
# observe it: no product verdict).
# shellcheck disable=SC2016,SC2034

OWN="${H_OWN}"
has() { grep -qF -- "$1" "$2"; }
dump() { h_ui dump "$@" 2>/dev/null; }
# A check by real click, with the reason when it did not land.
click_or_test() { # name [ui.py options] ; on failure records FAIL-test
    local rc=0
    h_click "$@" || rc=$?
    if (( rc )); then
        h_res FAIL-test "could not click '$1' (exit ${rc}: $( ((rc == 2)) && echo 'not found' || echo 'did not land'); harness.log)"
        return 1
    fi
    return 0
}
press_or_test() {
    local rc=0
    h_press "$@" || rc=$?
    (( rc == 0 )) && return 0
    h_res FAIL-test "could not press '$1' (exit ${rc}; harness.log)"
    return 1
}

# ---- harness self test ----------------------------------------------------
item_selftest() {
    h_running "${OWN}-shell" >/dev/null && h_res PASS "shell found by command line" || h_res FAIL-test "shell not found by command line"
    h_ui screens > "${H_OUT}/screens.json"; h_res PASS "screens: $(cat "${H_OUT}/screens.json")"
    local bx by bw bh ok=1 p
    read -r bx by bw bh <<<"$(h_bbox)"
    for p in "$((bx + 10)) $((by + 10))" "$((bx + bw / 2)) $((by + bh / 2))" "$((bx + bw - 20)) $((by + bh - 20))" "$((bx + bw / 3)) $((by + 2 * bh / 3))"; do
        # shellcheck disable=SC2086
        h_pointer ${p} || ok=0
        echo "pointer ${p} -> $(h_cursor)" >> "${H_OUT}/pointer.txt"
    done
    (( ok )) && h_res PASS "pointer lands where sent at 4 points (pointer.txt)" || h_res FAIL-test "pointer mapping off (pointer.txt, harness.log)"
    h_ui windows > "${H_OUT}/windows.json"
    dump > "${H_OUT}/dump.txt"
    grep -P '^button\tFiles\t' "${H_OUT}/dump.txt" | head -n1 > "${H_OUT}/dock-files.txt"
    local y; y="$(awk -F'\t' '{print $4}' "${H_OUT}/dock-files.txt")"
    [[ -n "${y}" ]] && (( y > bh / 2 )) && h_res PASS "dock button placed at the bottom (global y ${y}): window origin resolved" || h_res FAIL-test "dock button y '${y}' not at the bottom: window origin not resolved"
    h_shot desktop
    click_or_test "Control Center" --role button && { h_res PASS "real click opened Control Center"; h_shot control-center; h_key esc; sleep 1; }
    click_or_test "Files" --role button --app shell && sleep 6
    h_running dolphin >/dev/null && h_res PASS "Files (dolphin) started from the dock, found by command line" || h_res FAIL-test "dolphin not running after the dock click"
    h_shot files
    h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; true"; sleep 2
    sleep 4
    # A click on nothing (the empty middle of the top bar, which takes no
    # focus) must be reported as not landed.
    local rc=0
    h_click_at $((bx + bw * 3 / 4 - 40)) $((by + 20)) || rc=$?
    # Any click on this desktop moves the focus (KWin's active window), so
    # a click "on nothing" still lands; recorded, not judged.
    echo "NOTE a click on an empty part of the top bar returned ${rc} (3 = not landed; a focus change counts as landed)" >> "${H_OUT}/result.txt"
    # Drag: a file from Files onto the Trash of the dock (a Wayland drag
    # between two programs).
    h_vm "rm -rf ~/dragt && mkdir -p ~/dragt && echo harness > ~/dragt/harness-drag.txt"
    h_session "systemd-run --user --quiet --collect --unit=h-dragt dolphin --new-window /home/${ISOTEST_USER}/dragt"; sleep 10
    if H_DRAG_SHOT=drag-over-trash h_drag_names "harness-drag.txt" "Trash"; then
        sleep 3
        h_vm "test -e ~/.local/share/Trash/files/harness-drag.txt" && h_res PASS "drag from Files onto the dock Trash moved the file to the Trash" \
            || h_res FAIL-test "drag done but the file is not in the Trash (drag-over-trash.png)"
    else
        h_res FAIL-test "drag could not be done (harness.log)"
    fi
    h_shot after-drag
}

# ---- Storage admin actions (Tier 3) ---------------------------------------
wheel() { local i; for ((i = 0; i < $1; i++)); do h_qmp input-send-event '{"events": [{"type": "btn", "data": {"down": true, "button": "wheel-down"}}]}' >/dev/null; h_qmp input-send-event '{"events": [{"type": "btn", "data": {"down": false, "button": "wheel-down"}}]}' >/dev/null; sleep 0.2; done; }
size_bytes() { python3 -I -c 'import sys;n,u=sys.argv[1].split();m={"B":1,"kB":1e3,"KB":1e3,"MB":1e6,"GB":1e9,"KiB":1024,"MiB":1048576,"GiB":1073741824}
print(int(float(n.replace(",","."))*m[u]))' "$1"; }
app_dialog() { # verb name tag
    press_or_test "$1 $2" || return 1
    sleep 2; h_shot "dialog-$3"; dump > "${H_OUT}/dialog-$3.txt"
}
item_storage() {
    h_vm "bash -s" < "${REPO_ROOT}/tests/vm/night/fixtures-storage.sh" > "${H_OUT}/fixtures.txt" 2>&1 || { h_res FAIL-test "fixtures did not install (fixtures.txt)"; return; }
    h_settings_open "kcm_${OWN}_storage"; sleep 15
    h_shot page-top; h_pointer 960 600 || true; wheel 25; sleep 2; h_shot page-bottom
    h_press "Show all apps" || press_or_test "Show all apps" --hidden || { dump > "${H_OUT}/no-show-all.txt"; return; }
    sleep 10
    local r; r="$(h_find "Search apps" --wait 10)" && { read -r x y w hh <<<"${r}"; h_pointer $((x + w / 2)) $((y + hh / 2)); h_button down; h_button up; h_type night; }
    sleep 30
    dump > "${H_OUT}/names-apps.txt"; h_shot apps-list
    local n
    for n in "SysApp" "UserApp" "Night Deb App" "NightImage"; do
        has "${n}" "${H_OUT}/names-apps.txt" && h_res PASS "listed: ${n}" || h_res FAIL-product "not listed: ${n} (names-apps.txt, apps-list.png)"
    done
    h_vm "du -sb ~/.var/app/org.nighttest.UserApp ~/.cache/NightImage ~/.cache/nightimage; flatpak list --app --columns=application,size,installation" > "${H_OUT}/raw-sizes.txt" 2>&1
    grep -P 'UserApp' "${H_OUT}/names-apps.txt" > "${H_OUT}/row-userapp.txt"
    # per-app sizes: the user Flatpak holds 35 MB of data and cache
    grep -q -E '([3-9][0-9]|[1-9][0-9]{2})(\.[0-9])? MB' "${H_OUT}/row-userapp.txt" && h_res PASS "per-app size includes data and cache: $(tr '\n\t' '  ' < "${H_OUT}/row-userapp.txt" | head -c 200)" \
        || h_res FAIL-product "user Flatpak row does not show its 35 MB of data and cache: $(tr '\n\t' '  ' < "${H_OUT}/row-userapp.txt" | head -c 200) (raw-sizes.txt)"
    local before dialog bytes diff
    before="$(h_vm 'du -sb ~/.cache/NightImage ~/.cache/nightimage | awk "{s+=\$1} END{print s}"')"
    if app_dialog "Clear the cache of" "NightImage" cache; then
        dialog="$(grep -o -E '[0-9.,]+ [KMG]i?B of cache' "${H_OUT}/dialog-cache.txt" | head -n1)"
        if [[ -z "${dialog}" ]]; then h_res FAIL-product "no cache size in the confirmation (dialog-cache.txt)"; else
            bytes="$(size_bytes "${dialog% of cache}")"; diff=$(( bytes > before ? bytes - before : before - bytes ))
            (( diff * 10 <= before )) && h_res PASS "cache confirmation (${dialog}) matches ${before} bytes on disk" || h_res FAIL-product "cache confirmation ${dialog} vs ${before} bytes on disk"
        fi
        grep -P '^(list item|label)\t[^\t]*NightImage' "${H_OUT}/names-apps.txt" > "${H_OUT}/row-nightimage-before.txt" || true
        press_or_test "Clear cache" && { sleep 6; h_shot after-cache; }
        local left; left="$(h_vm 'du -sbc ~/.cache/NightImage ~/.cache/nightimage 2>/dev/null | tail -n1 | cut -f1')"
        h_vm 'test -e ~/Applications/NightImage.AppImage' && (( ${left:-0} < 100000 )) && h_res PASS "cache cleared (${left} bytes left), app kept" || h_res FAIL-product "cache not cleared (${left} bytes) or app lost"
        # The row's size follows: the cache is no longer counted.
        sleep 8; dump > "${H_OUT}/names-after-cache.txt"
        grep -P '^(list item|label)\t[^\t]*NightImage' "${H_OUT}/names-after-cache.txt" > "${H_OUT}/row-nightimage-after.txt" || true
        local sb sa
        sb="$(grep -o -E '[0-9.,]+ [KMG]i?B' "${H_OUT}/row-nightimage-before.txt" | head -n1)"; sa="$(grep -o -E '[0-9.,]+ [KMG]i?B' "${H_OUT}/row-nightimage-after.txt" | head -n1)"
        if [[ -n "${sb}" && -n "${sa}" ]] && (( $(size_bytes "${sa}") < $(size_bytes "${sb}") )); then h_res PASS "NightImage row size updated after clearing: ${sb} -> ${sa} (row-nightimage-*.txt)"
        else h_res FAIL-product "NightImage row size not updated after clearing: '${sb}' -> '${sa}' (row-nightimage-*.txt)"; fi
    else
        h_res FAIL-product "no Clear cache action for NightImage (10 MB of cache; names-apps.txt)"
    fi
    app_dialog Uninstall "UserApp" user-flatpak && { press_or_test Uninstall --last; sleep 15; h_shot after-user-flatpak; }
    h_vm "flatpak list --user --app --columns=application" | grep -q nighttest && h_res FAIL-product "user Flatpak still installed" || h_res PASS "user Flatpak removed"
    h_vm "test -d ~/.var/app/org.nighttest.UserApp" && h_res FAIL-product "user Flatpak data left behind" || h_res PASS "user Flatpak data removed with it"
    app_dialog Uninstall "NightImage" appimage && { has "Trash" "${H_OUT}/dialog-appimage.txt" && h_res PASS "AppImage confirmation names the Trash" || h_res FAIL-product "AppImage confirmation does not name the Trash"; press_or_test Uninstall --last; sleep 8; }
    h_vm 'test ! -e ~/Applications/NightImage.AppImage && test -e ~/.local/share/Trash/files/NightImage.AppImage' && h_res PASS "AppImage moved to the Trash" || h_res FAIL-product "AppImage not in the Trash"
    # System Flatpak and .deb: the policy prompt first, cancelled.
    app_dialog Uninstall "SysApp" system-flatpak && { press_or_test Uninstall --last; sleep 6; h_shot polkit-flatpak; }
    dump > "${H_OUT}/polkit-flatpak.txt"
    grep -qi -E 'authenticat|password|permission' "${H_OUT}/polkit-flatpak.txt" && h_res PASS "system Flatpak: the policy prompt asks (polkit-flatpak.png)" || h_res FAIL-product "system Flatpak: no policy prompt (polkit-flatpak.png)"
    h_key esc; sleep 8
    h_vm "flatpak list --system --app --columns=application" | grep -q nighttest && h_res PASS "system Flatpak kept when the prompt is cancelled" || h_res FAIL-product "system Flatpak removed without authentication"
    app_dialog Uninstall "Night Deb App" deb && { press_or_test Uninstall --last; sleep 8; h_shot polkit-deb; }
    dump > "${H_OUT}/polkit-deb.txt"
    grep -qi -E 'authenticat|password|permission' "${H_OUT}/polkit-deb.txt" && h_res PASS ".deb: the policy prompt asks (polkit-deb.png)" || h_res FAIL-product ".deb: no policy prompt"
    h_key esc; sleep 8
    h_vm "dpkg -s nightdeb 2>/dev/null | grep -q '^Status: install ok installed'" && h_res PASS ".deb kept when the prompt is cancelled" || h_res FAIL-product ".deb removed without authentication"
    # Authorised by a rule for the test user (the password is not typed).
    h_vm "sudo tee /etc/polkit-1/rules.d/49-h-test.rules >/dev/null" <<RULES
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.${OWN}.storage.") == 0 && subject.user == "${ISOTEST_USER}") { return polkit.Result.YES; }
});
RULES
    h_vm "sudo systemctl restart polkit"; sleep 3
    app_dialog Uninstall "SysApp" system-flatpak2 && { press_or_test Uninstall --last; sleep 25; h_shot after-system-flatpak; }
    dump > "${H_OUT}/after-system-flatpak.txt"
    h_vm "flatpak list --system --app --columns=application" | grep -q nighttest && h_res FAIL-product "system Flatpak still installed after authorisation (after-system-flatpak.png/.txt)" || h_res PASS "system Flatpak removed after authorisation"
    app_dialog Uninstall "Night Deb App" deb2 && { press_or_test Uninstall --last; sleep 25; h_shot after-deb; }
    h_vm "dpkg -s nightdeb 2>/dev/null | grep -q '^Status: install ok installed'" && h_res FAIL-product ".deb still installed after authorisation" || h_res PASS ".deb removed after authorisation"
    dump > "${H_OUT}/names-final.txt"
    grep -q -P '^list item\tNight Deb App' "${H_OUT}/names-final.txt" && h_res FAIL-product "removed .deb still listed" || h_res PASS "removed .deb left the list"
    has "System disk, read-only here" "${H_OUT}/names-final.txt" && h_res PASS "system disk shown read-only" || h_res FAIL-product "system disk read-only line not found (names-final.txt)"
    h_vm "journalctl --user -b -o cat --no-pager | grep -a -i storage | tail -n 30" > "${H_OUT}/storage-journal.txt" 2>&1
}

# ---- Quick Look (Tier 3) --------------------------------------------------
# Quick Look is a layer-shell surface without a caption: its window is found
# by class, the file it shows by the accessible name of its view.
ql_open() { h_ui windows | python3 -I -c 'import json,sys
print(len([x for x in json.load(sys.stdin) if x.get("cls")==sys.argv[1]]))' "${OWN}-quicklook"; }
ql_window() { # file name: 1 when Quick Look is open on it, else 0
    [[ "$(ql_open)" -ge 1 ]] || { echo 0; return; }
    dump --app quicklook | grep -qF "	$1	" && echo 1 || echo 0
}
ql_running() { h_running "${OWN}-quicklook" | grep -c . ; }
item_quicklook() {
    # 60-second video and song (out/ql-assets): the 4- and 6-second ones of
    # out/n22 end before their controls are read.
    local assets="${H_QL_ASSETS:-${REPO_ROOT}/out/ql-assets}" scheme name n
    h_vm "rm -rf ~/ql && mkdir ~/ql"
    tar -C "${assets}" -c . | h_vm "tar -C ~/ql -x"
    local cores_before; cores_before="$(h_vm "coredumpctl list --no-pager 2>/dev/null | grep -c . || true")"
    for scheme in dark light; do
        h_theme "${scheme}"
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; true"; sleep 2
        h_session "systemd-run --user --quiet --collect --unit=h-files-${scheme} dolphin /home/${ISOTEST_USER}/ql"
        sleep 10
        click_or_test "0sub" --app dolphin || { h_shot "${scheme}-files-noclick"; continue; }
        h_shot "${scheme}-0-files"
        h_key spc
        local _w; for _w in $(seq 10); do sleep 1; [[ "$(ql_open)" -ge 1 ]] && break; done
        sleep 1
        [[ "$(ql_open)" -ge 1 && "$(ql_window 0sub)" -ge 1 ]] && h_res PASS "${scheme}: Space opened Quick Look on 0sub" || { h_res FAIL-product "${scheme}: Space did not open Quick Look on 0sub (process $(ql_running), window $(ql_open), named $(ql_window 0sub))"; h_shot "${scheme}-1-not-open"; h_vm "journalctl --user -b -o cat --no-pager | grep -i quicklook | tail -n 20" > "${H_OUT}/${scheme}-ql-journal.txt"; continue; }
        h_shot "${scheme}-1-folder"
        n=2
        for name in 2image.png 3doc.pdf 4clip.webm 5song.wav 6code.py; do
            h_key right; sleep 3
            [[ "$(ql_window "${name}")" -ge 1 ]] && h_res PASS "${scheme}: Right moved to ${name}" || { h_res FAIL-product "${scheme}: Right did not reach ${name} (${scheme}-${n}-tree.txt)"; dump --app quicklook > "${H_OUT}/${scheme}-${n}-tree.txt"; }
            h_shot "${scheme}-${n}-${name%%.*}"
            if [[ "${name}" == 4clip.webm || "${name}" == 5song.wav ]]; then
                sleep 2
                dump --app quicklook > "${H_OUT}/${scheme}-${name%%.*}-tree.txt"
                local t1 t2
                t1="$(grep -o -E '[0-9]+:[0-9]{2} / [0-9]+:[0-9]{2}' "${H_OUT}/${scheme}-${name%%.*}-tree.txt" | head -n1)"
                # The control's name is its state: Play while paused, Pause while playing.
                if grep -qP '^(push )?button\t(Pause|Play)\t' "${H_OUT}/${scheme}-${name%%.*}-tree.txt"; then
                    local before_state after_state
                    before_state="$(grep -oP '^(push )?button\t\K(Pause|Play)' "${H_OUT}/${scheme}-${name%%.*}-tree.txt" | tail -n1)"
                    [[ "${before_state}" == Pause ]] && h_res PASS "${scheme} ${name}: plays at once when shown (the control reads Pause)" \
                        || h_res FAIL-product "${scheme} ${name}: does not play at once when shown (the control reads ${before_state}; ${scheme}-${n}-${name%%.*}.png)"
                    if click_or_test "${before_state}" --app quicklook --last; then
                        sleep 2
                        # The control's own name after the click (the focus can stay in Files).
                        dump --app quicklook > "${H_OUT}/${scheme}-${name%%.*}-tree2.txt"
                        after_state="$(grep -oP '^(push )?button\t\K(Pause|Play)' "${H_OUT}/${scheme}-${name%%.*}-tree2.txt" | tail -n1)"
                        [[ "${after_state}" =~ ^(Pause|Play)$ && "${after_state}" != "${before_state}" ]] && h_res PASS "${scheme} ${name}: the ${before_state} control turned to ${after_state} after a real click" \
                            || h_res FAIL-product "${scheme} ${name}: clicking ${before_state} left the control '${after_state}'"
                        h_shot "${scheme}-${n}-${name%%.*}-toggled"
                        [[ "${after_state}" =~ ^(Pause|Play)$ ]] && { h_press "${after_state}" --app quicklook --last >/dev/null 2>&1 || true; }
                    fi
                else
                    h_res FAIL-product "${scheme} ${name}: no Play/Pause control in the tree (${scheme}-${name%%.*}-tree.txt)"
                fi
            fi
            n=$((n + 1))
        done
        h_key left; sleep 3
        [[ "$(ql_window 5song.wav)" -ge 1 ]] && h_res PASS "${scheme}: Left went back to 5song.wav" || h_res FAIL-product "${scheme}: Left did not go back"
        h_key esc; sleep 3
        [[ "$(ql_open)" == 0 ]] && h_res PASS "${scheme}: Escape closed Quick Look" || h_res FAIL-product "${scheme}: Escape did not close it"
        h_shot "${scheme}-8-closed"
        dump --app dolphin | grep -P '\tselected' | head -3 > "${H_OUT}/${scheme}-selection.txt"
        h_key spc
        for _w in $(seq 8); do sleep 1; [[ "$(ql_open)" -ge 1 ]] && break; done; sleep 1
        [[ "$(ql_window 5song.wav)" -ge 1 ]] && h_res PASS "${scheme}: Space reopened it on the file shown last" || h_res FAIL-product "${scheme}: Space did not reopen it on 5song.wav"
        h_key spc; sleep 3
        [[ "$(ql_open)" == 0 ]] && h_res PASS "${scheme}: Space closed it" || h_res FAIL-product "${scheme}: Space did not close it"
    done
    h_vm "journalctl --user -b -o cat --no-pager | grep -i -E 'quicklook|quick look' | tail -n 40" > "${H_OUT}/quicklook-journal.txt" 2>&1
    local cores_after; cores_after="$(h_vm "coredumpctl list --no-pager 2>/dev/null | grep -c . || true")"
    h_vm "coredumpctl list --no-pager 2>/dev/null | tail -n 5" > "${H_OUT}/coredumps.txt" 2>&1
    if [[ "${cores_after}" == "${cores_before}" ]]; then h_res PASS "no new core dump"; else
        h_vm "coredumpctl info --no-pager \$(coredumpctl list --no-pager --no-legend | tail -n1 | awk '{print \$5}') 2>&1 | head -n 80" > "${H_OUT}/coredump-info.txt" 2>&1
        h_res FAIL-product "new core dump: $(tail -n1 "${H_OUT}/coredumps.txt" | awk '{print $NF" "$(NF-1)" "$7}') (coredumps.txt, coredump-info.txt)"
    fi
}

# ---- Files icon zoom (Tier 2) ---------------------------------------------
icon_size() { h_ui find "$1" --app dolphin 2>/dev/null | python3 -I -c 'import json,sys
d=json.loads(sys.stdin.read() or "null"); print(d["rect"][2] if d and d.get("rect") else 0)'; }
item_fileszoom() {
    h_vm "rm -rf ~/zoom && mkdir ~/zoom && for i in 1 2 3 4 5 6 7 8; do echo \$i > ~/zoom/file\$i.txt; done"
    local scheme s0 s1 s2 s3
    for scheme in dark light; do
        h_theme "${scheme}"
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; true"; sleep 2
        h_session "systemd-run --user --quiet --collect --unit=h-zoom-${scheme} dolphin --new-window /home/${ISOTEST_USER}/zoom"; sleep 10
        click_or_test "file1.txt" --app dolphin || continue
        s0="$(icon_size file1.txt)"; h_shot "${scheme}-zoom-0"
        h_key ctrl-equal; sleep 2; h_key ctrl-equal; sleep 2
        s1="$(icon_size file1.txt)"; h_shot "${scheme}-zoom-plus"
        (( s1 > s0 )) && h_res PASS "${scheme}: Ctrl+Plus made the items larger (${s0} -> ${s1} px)" || h_res FAIL-product "${scheme}: Ctrl+Plus did nothing (${s0} -> ${s1} px)"
        h_key ctrl-minus; sleep 2; h_key ctrl-minus; sleep 2; h_key ctrl-minus; sleep 2
        s2="$(icon_size file1.txt)"; h_shot "${scheme}-zoom-minus"
        (( s2 < s1 )) && h_res PASS "${scheme}: Ctrl+Minus made them smaller (${s1} -> ${s2} px)" || h_res FAIL-product "${scheme}: Ctrl+Minus did nothing (${s1} -> ${s2} px)"
        # Ctrl and the wheel over the view
        local r x y w hh; r="$(h_find file1.txt --app dolphin)" && read -r x y w hh <<<"${r}"
        h_pointer $((x + w / 2)) $((y + hh + 40)) || true
        h_qmp input-send-event '{"events": [{"type": "key", "data": {"down": true, "key": {"type": "qcode", "data": "ctrl"}}}]}' >/dev/null
        local i; for i in 1 2 3; do h_qmp input-send-event '{"events": [{"type": "btn", "data": {"down": true, "button": "wheel-up"}}]}' >/dev/null; h_qmp input-send-event '{"events": [{"type": "btn", "data": {"down": false, "button": "wheel-up"}}]}' >/dev/null; sleep 0.4; done
        h_qmp input-send-event '{"events": [{"type": "key", "data": {"down": false, "key": {"type": "qcode", "data": "ctrl"}}}]}' >/dev/null
        sleep 2; s3="$(icon_size file1.txt)"; h_shot "${scheme}-zoom-wheel"
        (( s3 > s2 )) && h_res PASS "${scheme}: Ctrl+wheel up made them larger (${s2} -> ${s3} px)" || h_res FAIL-product "${scheme}: Ctrl+wheel did nothing (${s2} -> ${s3} px)"
        dump --app dolphin > "${H_OUT}/${scheme}-tree.txt"
        if grep -qi -P '^slider\t' "${H_OUT}/${scheme}-tree.txt"; then
            local sl; sl="$(grep -i -P '^slider\t' "${H_OUT}/${scheme}-tree.txt" | head -n1 | cut -f2)"
            h_res PASS "${scheme}: a size slider is shown (accessible name '${sl}')"
            [[ -n "${sl}" ]] || h_res FAIL-product "${scheme}: the size slider has no accessible name"
        else
            h_res FAIL-product "${scheme}: no size slider in the Files window as it opens (${scheme}-tree.txt, ${scheme}-zoom-plus.png: the bar at the bottom right is the disk space bar)"
        fi
    done
}

# ---- Displays page 13 (Tier 2) ---------------------------------------------
ksd() { h_session "kscreen-doctor -o" 2>&1 | sed 's/\x1b\[[0-9;]*m//g'; }
keep_if_asked() { # the keep-or-revert prompt after a change ("Keep these settings?", a countdown)
    if h_find "Keep settings" --wait 8 >/dev/null 2>&1; then
        h_still "${H_OUT}/confirm-$1.png"
        h_res PASS "$1: the keep-or-revert prompt is shown (confirm-$1.png)"
        # At once: the countdown is short. A real click; on a rotated
        # screen the tablet cannot reach every point, so the screen
        # reader's action is the fallback (logged).
        if [[ "$1" == orientation* ]]; then
            # Rotated: the tablet's range no longer covers the screen as KWin
            # lays it out, and the countdown is short: the action at once.
            h_press "Keep settings" >/dev/null 2>&1 || h_res FAIL-test "$1: could not press Keep settings"
        elif ! H_CLICK_SETTLE=0.8 h_click "Keep settings" >/dev/null 2>&1; then
            hlog "Keep settings: pointer click did not land, pressing it by its accessibility action"
            h_press "Keep settings" >/dev/null 2>&1 || h_res FAIL-test "$1: could not press Keep settings"
        fi
        sleep 3
    fi
    dump > "${H_OUT}/after-$1.txt"
    h_layout_changed
}
combo_pick() { # label tag: open a combo box by a real click, choose the next entry
    click_or_test "$1" --role "combo box" || return 1
    sleep 2; h_shot "$2-open"
    h_key down; h_key ret; sleep 6
    h_shot "$2-changed"
}
item_displays() {
    local scheme
    for scheme in dark light; do
        h_theme "${scheme}"; h_settings_open "kcm_${OWN}_displays"; sleep 6; h_shot "displays-${scheme}"
    done
    dump --app settings > "${H_OUT}/names-page.txt"
    local n
    for n in "Arrange displays" "Resolution" "Refresh rate" "Scale" "Orientation"; do
        has "${n}" "${H_OUT}/names-page.txt" && h_res PASS "page shows: ${n}" || h_res FAIL-product "page lacks: ${n}"
    done
    ksd > "${H_OUT}/ksd-before.txt"
    local outputs; outputs="$(grep -c '^Output:' "${H_OUT}/ksd-before.txt")"
    echo "outputs: ${outputs}" >> "${H_OUT}/result.txt"
    # scale
    if click_or_test "125%" --role "radio button"; then
        keep_if_asked scale; ksd > "${H_OUT}/ksd-125.txt"
        grep -q "Scale: 1.25" "${H_OUT}/ksd-125.txt" && h_res PASS "scale 125% applied (ksd-125.txt)" || h_res FAIL-product "click on 125% landed but scale is $(grep -m1 -o 'Scale: [0-9.]*' "${H_OUT}/ksd-125.txt")"
        h_shot scale-125
        click_or_test "100%" --role "radio button" && { keep_if_asked scale-back; ksd | grep -q -E 'Scale: 1$' && h_res PASS "scale back to 100%" || h_res FAIL-product "scale not back to 100% ($(ksd | grep -m1 -o 'Scale: [0-9.]*'))"; }
    fi
    # orientation
    if combo_pick "Orientation" orientation; then
        keep_if_asked orientation; ksd > "${H_OUT}/ksd-rot.txt"
        grep -m1 -i 'Rotation' "${H_OUT}/ksd-rot.txt" | grep -q -E 'Rotation: 1$' && h_res FAIL-product "orientation unchanged after choosing the next entry ($(grep -m1 Rotation "${H_OUT}/ksd-rot.txt"))" || h_res PASS "orientation changed ($(grep -m1 -i Rotation "${H_OUT}/ksd-rot.txt" | tr -d '\t'))"
        h_session "kscreen-doctor output.1.rotation.normal" >/dev/null 2>&1; sleep 5; h_layout_changed
    fi
    # resolution
    if combo_pick "Resolution" resolution; then
        keep_if_asked resolution; ksd > "${H_OUT}/ksd-res.txt"
        cmp -s <(grep -m1 -o 'Geometry: [0-9,x ]*' "${H_OUT}/ksd-before.txt") <(grep -m1 -o 'Geometry: [0-9,x ]*' "${H_OUT}/ksd-res.txt") && h_res FAIL-product "resolution unchanged after choosing the next entry" || h_res PASS "resolution changed: $(grep -m1 -o 'Geometry: [0-9,x ]*' "${H_OUT}/ksd-res.txt")"
        h_session "kscreen-doctor output.1.mode.${DEVVM_RESOLUTION}@60" >/dev/null 2>&1; sleep 5; h_layout_changed
    fi
    # refresh rate
    if click_or_test "Refresh rate" --role "combo box"; then
        sleep 2; h_shot refresh-open; dump > "${H_OUT}/refresh-open.txt"
        grep -q -E '[0-9]+(\.[0-9]+)? Hz' "${H_OUT}/refresh-open.txt" && h_res PASS "refresh rate list opens with rates ($(grep -o -E '[0-9]+(\.[0-9]+)? Hz' "${H_OUT}/refresh-open.txt" | sort -u | tr '\n' ' '))" || h_res FAIL-product "refresh rate list shows no rate (refresh-open.png)"
        h_key esc; sleep 1
    fi
    if (( outputs >= 2 )); then
        h_settings_open "kcm_${OWN}_displays"; sleep 4
        dump --app settings > "${H_OUT}/names-two.txt"; h_shot two-displays
        ksd | grep -o 'Geometry: [0-9,x ]*' > "${H_OUT}/geom-before.txt"
        # Arrange: drag the second display's tile to the other side of the first.
        local a b ax ay aw ah bx by bw bh
        a="$(grep -P '^list item\t[^\t]*, [0-9]+ × [0-9]+\t' "${H_OUT}/names-two.txt" | sed -n 1p)"
        b="$(grep -P '^list item\t[^\t]*, [0-9]+ × [0-9]+\t' "${H_OUT}/names-two.txt" | sed -n 2p)"
        echo "tiles: ${a} | ${b}" >> "${H_LOG}"
        if [[ -n "${a}" && -n "${b}" ]]; then
            IFS=$'\t' read -r _ _ ax ay aw ah _ <<<"${a}"; IFS=$'\t' read -r _ _ bx by bw bh _ <<<"${b}"
            H_DRAG_SHOT=arrange-drag h_drag $((bx + bw / 2)) $((by + bh / 2)) $((ax - bw / 2 - 10)) $((ay + ah / 2)) || true
            sleep 3; keep_if_asked arrange
            ksd | grep -o 'Geometry: [0-9,x ]*' > "${H_OUT}/geom-after.txt"; h_shot arranged
            if cmp -s "${H_OUT}/geom-before.txt" "${H_OUT}/geom-after.txt"; then
                # once more, slower (40 steps, a long hold at the end)
                H_DRAG_STEPS=40 H_DRAG_HOVER=1.5 H_DRAG_SHOT=arrange-drag-slow h_drag $((bx + bw / 2)) $((by + bh / 2)) $((ax - bw / 2 - 10)) $((ay + ah / 2)) || true
                sleep 3; keep_if_asked arrange-slow
                ksd | grep -o 'Geometry: [0-9,x ]*' > "${H_OUT}/geom-after.txt"; h_shot arranged-slow
            fi
            cmp -s "${H_OUT}/geom-before.txt" "${H_OUT}/geom-after.txt" && h_res FAIL-product "dragging the second display's tile with the real pointer (start and end checked against KWin's cursor, twice, the second slow) did not change the arrangement (geom-*.txt, arrange-drag*.png)" || h_res PASS "arrangement changed by dragging a tile: $(tr '\n' ' ' < "${H_OUT}/geom-after.txt")"
            # The same in dark, undone with "Go back": the drag asks like the keys do.
            if ! cmp -s "${H_OUT}/geom-before.txt" "${H_OUT}/geom-after.txt"; then
                h_theme dark; h_settings_open "kcm_${OWN}_displays"; sleep 4
                dump --app settings > "${H_OUT}/names-two-dark.txt"
                a="$(grep -P '^list item\t[^\t]*, [0-9]+ × [0-9]+\t' "${H_OUT}/names-two-dark.txt" | sed -n 1p)"
                b="$(grep -P '^list item\t[^\t]*, [0-9]+ × [0-9]+\t' "${H_OUT}/names-two-dark.txt" | sed -n 2p)"
                IFS=$'\t' read -r _ _ ax ay aw ah _ <<<"${a}"; IFS=$'\t' read -r _ _ bx by bw bh _ <<<"${b}"
                # back to the right of the first one, let go a little over it
                H_DRAG_SHOT=arrange-drag-dark h_drag $((bx + bw / 2)) $((by + bh / 2)) $((ax + aw + bw / 2 - 6)) $((ay + ah / 2 + 8)) || true
                sleep 3
                ksd | grep -o 'Geometry: [0-9,x ]*' > "${H_OUT}/geom-dark-dragged.txt"
                if h_find "Go back" --wait 8 >/dev/null 2>&1; then
                    h_still "${H_OUT}/confirm-drag-dark.png"
                    h_res PASS "dark drag: the keep-or-revert prompt is shown (confirm-drag-dark.png)"
                    H_CLICK_SETTLE=0.8 h_click "Go back" >/dev/null 2>&1 || h_press "Go back" >/dev/null 2>&1 || h_res FAIL-test "could not press Go back"
                    sleep 4
                else
                    h_res FAIL-product "dark drag: no keep-or-revert prompt (arrange-drag-dark*.png)"
                fi
                ksd | grep -o 'Geometry: [0-9,x ]*' > "${H_OUT}/geom-goback.txt"; h_shot after-goback-dark
                cmp -s "${H_OUT}/geom-after.txt" "${H_OUT}/geom-dark-dragged.txt" && h_res FAIL-product "dark drag did not move the display (geom-dark-dragged.txt)" || h_res PASS "dark drag moved the display: $(tr '\n' ' ' < "${H_OUT}/geom-dark-dragged.txt")"
                cmp -s "${H_OUT}/geom-after.txt" "${H_OUT}/geom-goback.txt" && h_res PASS "Go back put the display where it was (geom-goback.txt)" || h_res FAIL-product "Go back did not restore the arrangement: $(tr '\n' ' ' < "${H_OUT}/geom-goback.txt")"
                h_theme light
            fi
            # The keyboard way the page names: select the tile, arrow keys.
            ksd | grep -o 'Geometry: [0-9,x ]*' > "${H_OUT}/geom-kb-before.txt"
            h_settings_open "kcm_${OWN}_displays"; sleep 4
            b="$(dump --app settings | grep -P '^list item\t[^\t]*, [0-9]+ × [0-9]+\t' | sed -n 2p)"
            IFS=$'\t' read -r _ _ bx by bw bh _ <<<"${b}"
            h_click_at $((bx + bw / 2)) $((by + bh / 2)) || true
            # display 2 sits right of display 1: Left moves it towards the other side
            local k; for k in 1 2 3 4 5 6 7 8 9 10; do h_key left; sleep 0.3; done
            sleep 3; keep_if_asked arrange-keys
            ksd | grep -o 'Geometry: [0-9,x ]*' > "${H_OUT}/geom-kb-after.txt"; h_shot arranged-keys
            cmp -s "${H_OUT}/geom-kb-before.txt" "${H_OUT}/geom-kb-after.txt" && h_res FAIL-product "selecting the second display and pressing Left ten times did not move it (geom-kb-*.txt, arranged-keys.png)" || h_res PASS "arrangement changed with the arrow keys: $(tr '\n' ' ' < "${H_OUT}/geom-kb-after.txt")"
        else
            h_res FAIL-test "display tiles not found by name (names-two.txt)"
        fi
    else
        h_res FAIL-test "one output only in this VM: run with DEVVM_SECOND_DISPLAY=1 for the arrangement"
    fi
}

# ---- popups and compact Island at one mode (Tier 2) ------------------------
item_popups() {
    local mode="${DEVVM_RESOLUTION}" scale="${H_SCALE:-1}" theme
    ksd > "${H_OUT}/screen.txt"; h_shot screen-size
    local png; png="$(python3 -I -c 'import sys,struct;d=open(sys.argv[1],"rb").read(24);print("%dx%d"%struct.unpack(">II",d[16:24]))' "${H_OUT}/screen-size.png")"
    echo "wanted ${mode} scale ${scale}; screenshot ${png}; $(grep -m1 -o 'Scale: [0-9.]*' "${H_OUT}/screen.txt")" >> "${H_OUT}/result.txt"
    # QEMU's VGA card takes widths in steps of 8: 1366 becomes 1360.
    if [[ "${png}" == "${mode}" ]]; then h_res PASS "display is ${mode} at scale ${scale}"
    elif [[ "${mode}" == 1366x768 && "${png}" == 1360x768 ]]; then h_res PASS "display is 1360x768 at scale ${scale} (the VM card's nearest to 1366x768: widths in steps of 8)"
    else h_res FAIL-test "display is ${png}, not ${mode}"; fi
    python3 -I -c 'import sys;from PIL import Image;im=Image.open(sys.argv[1]).convert("L");h=im.histogram();sys.exit(0 if sum(h[30:])*100>im.size[0]*im.size[1] else 1)' "${H_OUT}/screen-size.png" \
        || h_res FAIL-test "the screenshot is blank (screen-size.png): pictures of this run show nothing"
    for theme in dark light; do
        h_theme "${theme}"
        h_key esc; sleep 1
        h_shot "${theme}-desktop"
        h_session "busctl --user call org.kde.kglobalaccel /component/${OWN}_shell org.kde.kglobalaccel.Component invokeShortcut s toggle_activity_island" >/dev/null 2>&1
        sleep 3; h_shot "${theme}-island"; dump --app shell > "${H_OUT}/${theme}-island.txt"
        local isl; isl="$(grep -P '^(frame|panel)\tActivity Island\t' "${H_OUT}/${theme}-island.txt" | tail -n1)"
        echo "${theme} island: ${isl}" >> "${H_OUT}/result.txt"
        h_key esc; sleep 1
        local n label
        for n in "Control Center" "Clipboard" "Notifications" "Application menu"; do
            label="${n}"; local opt=(--role button)
            # The date button's name holds the time: matched on the date only
            # (the minute can change between reading and clicking).
            [[ "${n}" == Notifications ]] && { label="$(dump --app shell | awk -F'\t' '$1=="button" && $2 ~ /^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) / {print $2; exit}' | awk '{print $1" "$2" "$3}')"; opt=(--role button --contains); }
            [[ "${n}" == "Application menu" ]] && { label="${OWN^}OS menu"; label="$(dump --app shell | awk -F'\t' '$1=="button" && $2 ~ /OS menu$/ {print $2; exit}')"; }
            if [[ -z "${label}" ]]; then h_res FAIL-test "${theme}: no control for ${n} in the tree"; continue; fi
            if click_or_test "${label}" "${opt[@]}"; then
                sleep 1.5; h_shot "${theme}-${n// /-}"
                dump --app shell > "${H_OUT}/${theme}-${n// /-}.txt"
                h_res PASS "${theme}: ${n} opened by a real click at ${mode}@${scale} (${theme}-${n// /-}.png)"
                h_key esc; sleep 1.5
            fi
        done
    done
    # contact sheet for the human look
    python3 -I - "${H_OUT}" <<'PY' || true
import glob, os, sys
from PIL import Image
d = sys.argv[1]
for theme in ("dark", "light"):
    files = sorted(glob.glob(os.path.join(d, theme + "-*.png")))
    if not files:
        continue
    ims = [Image.open(f).convert("RGB") for f in files]
    w = 640; h = int(ims[0].height * w / ims[0].width)
    sheet = Image.new("RGB", (w * 3, h * ((len(ims) + 2) // 3)), "white")
    for i, im in enumerate(ims):
        sheet.paste(im.resize((w, h)), ((i % 3) * w, (i // 3) * h))
    sheet.save(os.path.join(d, "sheet-%s.png" % theme))
PY
}

# ---- Users (Tier 3) ---------------------------------------------------------
users_state() { h_vm "echo '--- sddm.conf.d'; ls /etc/sddm.conf.d; cat /etc/sddm.conf.d/zz-${OWN}-autologin.conf 2>&1; echo '--- groups'; id -nG ${ISOTEST_USER}; echo '--- locker'; cat ~/.config/kscreenlockerrc 2>&1 | sed -n '1,6p'" > "${H_OUT}/state-$1.txt" 2>&1; }
users_rule() { h_vm "sudo tee /etc/polkit-1/rules.d/49-h-users.rules >/dev/null; sudo systemctl restart polkit" <<RULES
polkit.addRule(function(action, subject) {
    if ((action.id == "org.${OWN}.users.autologin" || action.id.indexOf("org.freedesktop.accounts.") == 0) && subject.user == "${ISOTEST_USER}") { return polkit.Result.YES; }
});
RULES
    sleep 3; }
item_users() {
    # The base logs the tester in by its own lines in /etc/sddm.conf or a
    # drop-in: they go (kept in /root), so the page's switch starts from off.
    h_vm "sudo grep -l -E '^User=' /etc/sddm.conf /etc/sddm.conf.d/*.conf 2>/dev/null | grep -v zz-${OWN}-autologin" > "${H_OUT}/base-autologin-files.txt" || true
    local f
    while read -r f; do
        [[ "${f}" == /* ]] || continue
        h_vm "sudo cp '${f}' /root/ && sudo sed -i -E '/^(User|Session|Relogin)=/d' '${f}' && echo edited ${f}" >> "${H_OUT}/base-autologin-files.txt"
    done < <(grep '^/' "${H_OUT}/base-autologin-files.txt")
    # A second administrator with a password, so the page allows Standard.
    local pw; pw="ad$(head -c 6 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    h_vm "sudo useradd -m -G sudo -s /bin/bash hadmin && echo 'hadmin:${pw}' | sudo chpasswd"
    users_state start
    h_settings_open "kcm_${OWN}_users"; sleep 4
    h_shot page-dark; dump --app settings > "${H_OUT}/names-page.txt"
    # account type: a prompt first
    local rc=0
    click_or_test "Standard" --role "radio button" || rc=1
    if (( ! rc )); then
        sleep 3; h_shot polkit-account-type; dump > "${H_OUT}/polkit-type.txt"
        grep -qi -E 'authenticat|password|permission' "${H_OUT}/polkit-type.txt" && h_res PASS "account type change asks for authentication (polkit-account-type.png)" || h_res FAIL-product "account type change shows no prompt (polkit-account-type.png)"
        h_key esc; sleep 4
        h_vm "id -nG ${ISOTEST_USER}" | grep -qw sudo && h_res PASS "still administrator after cancelling" || h_res FAIL-product "administrator lost without authentication"
    fi
    # automatic login: a prompt first, cancelled
    h_settings_open "kcm_${OWN}_users"; sleep 4
    if click_or_test "Log in automatically" --role "check box"; then
        sleep 3; h_shot polkit-autologin; dump > "${H_OUT}/polkit-autologin.txt"
        grep -qi -E 'authenticat|password|permission' "${H_OUT}/polkit-autologin.txt" && h_res PASS "automatic login asks for authentication" || h_res FAIL-product "automatic login shows no prompt"
        h_key esc; sleep 4
        h_vm "test -e /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && h_res FAIL-product "automatic login written without authentication" || h_res PASS "automatic login not written when cancelled"
    fi
    users_rule
    h_settings_open "kcm_${OWN}_users"; sleep 4
    if click_or_test "Log in automatically" --role "check box"; then
        sleep 5; users_state autologin-on; h_shot autologin-on
        h_vm "grep -qx 'User=${ISOTEST_USER}' /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && h_res PASS "automatic login written for the user (state-autologin-on.txt)" || h_res FAIL-product "automatic login not written after authorisation (state-autologin-on.txt)"
        click_or_test "Log in automatically" --role "check box" && { sleep 5; h_vm "test -e /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && h_res FAIL-product "automatic login not removed" || h_res PASS "automatic login removed"; }
    fi
    # account type with the rule
    h_settings_open "kcm_${OWN}_users"; sleep 4
    click_or_test "Standard" --role "radio button" && { sleep 6; users_state standard; h_shot account-standard
        h_vm "id -nG ${ISOTEST_USER}" | grep -qw sudo && h_res FAIL-product "account type did not change to Standard (state-standard.txt)" || h_res PASS "account type changed to Standard"; }
    click_or_test "Administrator" --role "radio button" && { sleep 6
        h_vm "id -nG ${ISOTEST_USER}" | grep -qw sudo && h_res PASS "account type back to Administrator" || h_res FAIL-product "account type not back to Administrator"; }
    # no password: on
    h_settings_open "kcm_${OWN}_users"; sleep 4
    if click_or_test "Use this computer without a password" --role "check box"; then
        sleep 3; h_shot nopassword-prompt; dump > "${H_OUT}/names-nopw.txt"
        grep -qP '^(push )?button\tTurn On\t' "${H_OUT}/names-nopw.txt" && click_or_test "Turn On"
        sleep 6; users_state nopassword-on; h_shot nopassword-on
        local lock; lock="$(h_vm "cat ~/.config/kscreenlockerrc")"
        h_vm "grep -qx 'User=${ISOTEST_USER}' /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && grep -q 'Autolock=false' <<<"${lock}" && grep -q 'RequirePassword=false' <<<"${lock}" \
            && h_res PASS "no password on: automatic login written, lock screen off (Autolock=false, RequirePassword=false)" || h_res FAIL-product "no password on: not both written (state-nopassword-on.txt)"
        # The lock screen: locking now shows no password field (RequirePassword=false) or does not lock.
        h_vm "loginctl lock-session $(lock_sid)"; sleep 8; h_shot nopassword-locked
        dump > "${H_OUT}/nopassword-locked.txt"
        h_vm "loginctl list-sessions --no-legend; for s in \$(loginctl list-sessions --no-legend | awk '{print \$1}'); do loginctl show-session \$s -p Type -p LockedHint; done" > "${H_OUT}/nopassword-locked-state.txt" 2>&1
        # The greeter's password field: kscreenlocker's own process, not the Settings page.
        dump --app kscreenlocker > "${H_OUT}/nopassword-greeter.txt"
        # The field's accessible node is the label "Enter Password" (its placeholder), not a text role.
        grep -i -P '^(password text|text)\t|\tEnter Password\t' "${H_OUT}/nopassword-greeter.txt" > "${H_OUT}/nopassword-locked-fields.txt" || true
        if [[ ! -s "${H_OUT}/nopassword-greeter.txt" ]]; then h_res FAIL-test "no password on: the lock screen is not in the accessibility tree (nopassword-locked.png: look)"
        else
            # Does it unlock without a password (Enter on the empty field)?
            h_key ret; sleep 5
            echo "after Enter on the empty field: LockedHint=$(h_vm "loginctl show-session $(lock_sid) -p LockedHint --value")" >> "${H_OUT}/nopassword-locked-state.txt"
            h_shot nopassword-after-enter
            grep -q 'LockedHint=no$' "${H_OUT}/nopassword-locked-state.txt" && h_res PASS "no password on: Enter on the empty field unlocks (nopassword-locked-state.txt)" || h_res FAIL-product "no password on: the lock screen stays locked without a password (nopassword-after-enter.png)"
            [[ -s "${H_OUT}/nopassword-locked-fields.txt" ]] && h_res FAIL-product "no password on: the lock screen shows a password field (nopassword-locked.png, -fields.txt)" || h_res PASS "no password on: no password field when locked (nopassword-locked.png: look; locked state in nopassword-locked-state.txt)"; fi
        h_vm "loginctl unlock-session $(lock_sid)"; sleep 4
        h_settings_open "kcm_${OWN}_users"; sleep 4
        if click_or_test "Use this computer without a password" --role "check box"; then
            sleep 6; users_state nopassword-off; h_shot nopassword-off
            lock="$(h_vm "cat ~/.config/kscreenlockerrc")"
            # back to what the base had before (state-start.txt)
            local start_lock now_lock
            start_lock="$(sed -n '/--- locker/,$p' "${H_OUT}/state-start.txt" | grep -E '^(Autolock|LockOnResume|RequirePassword)=' | sort)"
            now_lock="$(grep -E '^(Autolock|LockOnResume|RequirePassword)=' <<<"${lock}" | sort)"
            [[ "${start_lock}" == "${now_lock}" ]] && h_res PASS "no password off: lock settings back to what they were (${now_lock//$'\n'/ })" || h_res FAIL-product "no password off: lock settings '${now_lock//$'\n'/ }', before '${start_lock//$'\n'/ }' (state-*.txt)"
            h_vm "test -e /etc/sddm.conf.d/zz-${OWN}-autologin.conf" && h_res FAIL-product "no password off: automatic login still on" || h_res PASS "no password off: automatic login removed"
            h_vm "loginctl lock-session $(lock_sid)"; sleep 8; h_shot password-locked; dump > "${H_OUT}/password-locked.txt"
            dump --app kscreenlocker > "${H_OUT}/password-greeter.txt"
            grep -i -P '^(password text|text)\t|\tEnter Password\t' "${H_OUT}/password-greeter.txt" > "${H_OUT}/password-locked-fields.txt" || true
            [[ -s "${H_OUT}/password-locked-fields.txt" ]] && h_res PASS "no password off: the lock screen asks for the password (password-locked.png)" || h_res FAIL-test "lock screen password field not found in the tree (password-locked.png: look)"
            h_vm "loginctl unlock-session $(lock_sid)" || true
        fi
    fi
}

# ---- tiling on two displays (Tier 3) ---------------------------------------
item_tiling2() {
    # test-tiling.sh brings its own VM up from a base and a package folder.
    TILING_DIR="${H_WORK}/tiling" TILING_BASE="${H_BASE}" TILING_DEBS="$(cat "${H_BASE}/debs-folder.txt")" TILING_DISPLAYS=2 \
        timeout 3000 "${REPO_ROOT}/tests/vm/test-tiling.sh" > "${H_OUT}/tiling-run.log" 2>&1
    cp -r "${H_WORK}/tiling/log" "${H_OUT}/" 2>/dev/null
    grep -E '^(PASS|FAIL)' "${H_OUT}/log/steps.txt" "${H_OUT}/tiling-run.log" 2>/dev/null | sed 's/^[^:]*://' | sort -u | sed 's/^FAIL/FAIL-product/' >> "${H_OUT}/result.txt"
    grep -q '^FAIL' "${H_OUT}/result.txt" && H_FAILED=1
}

# ---- the Ring wording (Tier 2) ----------------------------------------------
item_ringwording() {
    h_vm "sudo install -d /var/lib/${OWN}; sudo cp -a /var/lib/${OWN}/update-result /var/lib/${OWN}/update-result.h 2>/dev/null; true"
    local scheme lang
    for lang in en it; do for scheme in dark light; do
        # A failure is shown once per Time= (the page then marks it seen):
        # a new time before every opening.
        h_vm "printf 'Result=no-ring\nTime=%s\n' \$(date +%s) | sudo tee /var/lib/${OWN}/update-result >/dev/null"
        h_theme "${scheme}"; h_settings_open "kcm_${OWN}_updates" "${lang}"; sleep 5
        h_shot "updates-${lang}-${scheme}"; dump --app settings > "${H_OUT}/updates-${lang}-${scheme}.txt"
    done; done
    has "a Ring could not be made first" "${H_OUT}/updates-en-dark.txt" && h_res PASS "EN: 'The last update wasn't installed: a Ring could not be made first...' shown (updates-en-*.png)" || h_res FAIL-product "EN: the no-Ring text is not on the page (updates-en-dark.txt)"
    has "non è stato possibile creare un Ring" "${H_OUT}/updates-it-dark.txt" && h_res PASS "IT: 'prima non è stato possibile creare un Ring' shown (updates-it-*.png)" || h_res FAIL-product "IT: the no-Ring text is not on the page (updates-it-dark.txt)"
    grep -qi 'saved copy\|copia del sistema' "${H_OUT}"/updates-*.txt && h_res FAIL-product "the old 'saved copy of the system' wording is still shown" || h_res PASS "the old wording is gone"
}

# ---- Bottles offline message on screen (Tier 2) -----------------------------
item_bottles() {
    # test-bottles.sh drives its own VM copy; it saves the pictures of each case.
    BT_DIR="${H_WORK}/bottles" BT_BASE="${H_BASE}" BT_DEBS="$(cat "${H_BASE}/debs-folder.txt")" \
        timeout 2400 "${REPO_ROOT}/tests/vm/test-bottles.sh" > "${H_OUT}/bottles-run.log" 2>&1
    cp -r "${H_WORK}/bottles/log" "${H_OUT}/" 2>/dev/null
    grep -E '^(PASS|FAIL)' "${H_OUT}/log/result.txt" 2>/dev/null | sed 's/^FAIL/FAIL-product/' >> "${H_OUT}/result.txt"
    grep -q '^FAIL' "${H_OUT}/result.txt" && H_FAILED=1
}

# ---- tarball installer 11b (Tier 2/3) ---------------------------------------
# Archives made by tests/install-file/make-fixtures.sh (H_FIXTURES), plus a
# newer .tar.zst of the same app and a .tar.xz of files made in the guest.
tb_open() { # file tag: the handler Files uses for the type, as Files starts it
    h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-install-file( |\$)'; true"; sleep 1
    h_session "systemd-run --user --quiet --collect --unit=h-tb-$2 ${OWN}-install-file '$1'"
    sleep 6; h_shot "tb-$2"; dump --app install > "${H_OUT}/tb-$2.txt"
}
item_tarball() {
    local fx="${H_FIXTURES:-${REPO_ROOT}/out/fixtures-install}" f
    h_vm "rm -rf ~/Downloads/tb && mkdir -p ~/Downloads/tb"
    for f in coolapp-1.2.tar.gz srcproj-0.3.tar.xz; do h_vm "cat > ~/Downloads/tb/${f}" < "${fx}/${f}"; done
    h_vm "cd /tmp && rm -rf tbx && mkdir tbx && cd tbx && tar xzf ~/Downloads/tb/coolapp-1.2.tar.gz && mv coolapp-1.2 coolapp-1.3 && echo v13 > coolapp-1.3/VERSION && tar --zstd -cf ~/Downloads/tb/coolapp-1.3.tar.zst coolapp-1.3 && mkdir photos && echo a > photos/a.txt && echo b > photos/b.txt && tar -cJf ~/Downloads/tb/photos.tar.xz photos"
    h_vm "for t in application/x-compressed-tar application/x-xz-compressed-tar application/x-zstd-compressed-tar; do printf '%s ' \$t; xdg-mime query default \$t; done" > "${H_OUT}/handlers.txt" 2>&1
    [[ "$(grep -c "${OWN}-install-file.desktop" "${H_OUT}/handlers.txt")" == 3 ]] && h_res PASS ".tar.gz, .tar.xz and .tar.zst open with the installer (handlers.txt)" || h_res FAIL-product "the archives do not all open with the installer (handlers.txt)"
    local scheme
    for scheme in dark light; do
        h_theme "${scheme}"
        h_vm "rm -rf ~/Applications/coolapp* ~/.local/share/applications/*coolapp* ~/Downloads/tb/photos"
        tb_open "/home/${ISOTEST_USER}/Downloads/tb/coolapp-1.2.tar.gz" "${scheme}-app"
        grep -qP '^(push )?button\tInstall\t' "${H_OUT}/tb-${scheme}-app.txt" && h_res PASS "${scheme}: prebuilt app archive offers Install (tb-${scheme}-app.png)" || h_res FAIL-product "${scheme}: no Install for the app archive (tb-${scheme}-app.txt)"
        click_or_test Install --app install && sleep 8
        h_shot "tb-${scheme}-app-done"
        h_vm "ls -d ~/Applications/*/ 2>/dev/null; ls ~/.local/share/applications/ | grep -i cool" > "${H_OUT}/tb-${scheme}-installed.txt" 2>&1
        grep -qi coolapp "${H_OUT}/tb-${scheme}-installed.txt" && grep -qi '\.desktop' "${H_OUT}/tb-${scheme}-installed.txt" && h_res PASS "${scheme}: unpacked into its own folder with a menu entry ($(tr '\n' ' ' < "${H_OUT}/tb-${scheme}-installed.txt"))" || h_res FAIL-product "${scheme}: no app folder or menu entry (tb-${scheme}-installed.txt)"
        h_vm "grep -h -E '^(Icon|Exec)=' ~/.local/share/applications/*ool*.desktop" > "${H_OUT}/tb-${scheme}-entry.txt" 2>&1
        tb_open "/home/${ISOTEST_USER}/Downloads/tb/coolapp-1.3.tar.zst" "${scheme}-update"
        grep -qP '^(push )?button\tUpdate\t' "${H_OUT}/tb-${scheme}-update.txt" && h_res PASS "${scheme}: a newer archive of the same app offers Update" || h_res FAIL-product "${scheme}: no Update for the newer archive (tb-${scheme}-update.txt)"
        click_or_test Update --app install && sleep 8
        h_vm "cat ~/Applications/*ool*/VERSION 2>/dev/null; ls -d ~/Applications/*ool* | wc -l" > "${H_OUT}/tb-${scheme}-updated.txt" 2>&1
        grep -qx v13 "${H_OUT}/tb-${scheme}-updated.txt" && [[ "$(tail -n1 "${H_OUT}/tb-${scheme}-updated.txt")" == 1 ]] && h_res PASS "${scheme}: Update replaced the app in place (one folder, new files)" || h_res FAIL-product "${scheme}: update not in place (tb-${scheme}-updated.txt)"
        tb_open "/home/${ISOTEST_USER}/Downloads/tb/srcproj-0.3.tar.xz" "${scheme}-source"
        has "source code of an app" "${H_OUT}/tb-${scheme}-source.txt" && h_res PASS "${scheme}: source archive explained in plain words" || h_res FAIL-product "${scheme}: no plain explanation for source code (tb-${scheme}-source.txt)"
        grep -qP '^(push )?button\tLook for [^\t]* in the Store\t' "${H_OUT}/tb-${scheme}-source.txt" && h_res PASS "${scheme}: source archive offers the Store search" || h_res FAIL-product "${scheme}: no Store search for source code"
        grep -qP '^(push )?button\t(Install|Extract here)\t' "${H_OUT}/tb-${scheme}-source.txt" && h_res FAIL-product "${scheme}: source code offers to install or extract" || h_res PASS "${scheme}: source code is never built (no Install)"
        tb_open "/home/${ISOTEST_USER}/Downloads/tb/photos.tar.xz" "${scheme}-data"
        grep -qP '^(push )?button\tExtract here\t' "${H_OUT}/tb-${scheme}-data.txt" && h_res PASS "${scheme}: archive of files offers Extract here" || h_res FAIL-product "${scheme}: no Extract here for files (tb-${scheme}-data.txt)"
        click_or_test "Extract here" --app install && sleep 5
        h_vm "test -f ~/Downloads/tb/photos/a.txt && test ! -d ~/Downloads/tb/photos/photos" && h_res PASS "${scheme}: files extracted next to the archive, one folder" || h_res FAIL-product "${scheme}: extraction wrong ($(h_vm 'find ~/Downloads/tb -maxdepth 3 | tr "\n" " "'))"
    done
    # Uninstall from Settings > Storage > Apps
    h_settings_open "kcm_${OWN}_storage"; sleep 12
    h_pointer 960 600 || true; wheel 25; sleep 2
    { h_press "Show all apps" || press_or_test "Show all apps" --hidden; } && sleep 20
    # the search field has the focus when the list opens
    h_type cool; sleep 8
    dump --app settings > "${H_OUT}/tb-storage.txt"; h_shot tb-storage
    if grep -qi -P '\tUninstall [^\t]*cool' "${H_OUT}/tb-storage.txt"; then
        local label; label="$(grep -i -oP '\t\KUninstall [^\t]*cool[^\t]*' "${H_OUT}/tb-storage.txt" | head -n1)"
        h_res PASS "the archive app is listed in Storage with '${label}'"
        press_or_test "${label}" && sleep 2 && press_or_test Uninstall --last && sleep 8
        h_vm "ls -d ~/Applications/*ool* 2>/dev/null | grep -c . ; ls ~/.local/share/Trash/files 2>/dev/null" > "${H_OUT}/tb-uninstalled.txt" 2>&1
        [[ "$(head -n1 "${H_OUT}/tb-uninstalled.txt")" == 0 ]] && h_res PASS "uninstalled from Storage (tb-uninstalled.txt)" || h_res FAIL-product "still in ~/Applications after Uninstall (tb-uninstalled.txt)"
    else
        h_res FAIL-product "the archive app is not listed in Storage > Apps with an Uninstall (tb-storage.txt)"
    fi
}

# ---- WebKit helper crash filter (Tier 3) ------------------------------------
# A stand-in helper (tests/vm/harness/fixtures/helper-crash.cpp, built into
# H_WEBKIT_FIXTURES) aborts in WTF::RunLoop::TimerBase's destructor at exit:
# no crash offer, a journal line. The same binary aborting in main, and the
# same teardown under another program name, must still be offered.
wk_crash() { # program-path tag [arg]
    h_session "dbus-monitor --session \"interface='org.freedesktop.Notifications',member='Notify'\" > /tmp/h-notify-$2.txt 2>&1 & echo \$! > /tmp/h-notify-$2.pid"
    sleep 2
    h_session "since=\$(date '+%F %T'); echo \"\${since}\" > /tmp/h-since-$2; ulimit -c unlimited; $1 ${3:-} ; true" >/dev/null 2>&1
    sleep 15
    h_session "kill \$(cat /tmp/h-notify-$2.pid); cat /tmp/h-notify-$2.txt" > "${H_OUT}/notify-$2.txt" 2>&1
    h_session "journalctl --user --since \"\$(cat /tmp/h-since-$2)\" --no-pager -o cat | grep -a -i -E 'crash|offering|quit unexpectedly' | tail -n 10; coredumpctl list --no-pager 2>/dev/null | tail -n 2; pid=\$(coredumpctl list --no-pager --no-legend 2>/dev/null | awk -v e=$1 '\$NF==e || \$(NF-1)==e {p=\$5} END{print p}'); coredumpctl info --no-pager \${pid} 2>/dev/null | grep -a -E 'TimerBase|main|abort|exit' | head -n 8" > "${H_OUT}/journal-$2.txt" 2>&1
    h_shot "after-$2"
}
item_webkit() {
    local fx="${H_WEBKIT_FIXTURES:-${REPO_ROOT}/out/fixtures-webkit}"
    h_vm "mkdir -p ~/wk/webkit2gtk-4.1 && cat > ~/wk/webkit2gtk-4.1/WebKitWebProcess && chmod 755 ~/wk/webkit2gtk-4.1/WebKitWebProcess" < "${fx}/WebKitWebProcess"
    h_vm "cat > ~/wk/webkit-teardown-other && chmod 755 ~/wk/webkit-teardown-other" < "${fx}/webkit-teardown-other"
    h_session "kwriteconfig6 --file ${OWN}rc --group CrashReports --key Offer true"
    h_vm "pgrep -a -u ${ISOTEST_USER} -f '${OWN}-crashreport' || true" > "${H_OUT}/monitor.txt"
    [[ -s "${H_OUT}/monitor.txt" ]] && h_res PASS "the crash monitor runs ($(head -c 120 "${H_OUT}/monitor.txt"))" || h_res FAIL-test "the crash monitor is not running (monitor.txt)"
    wk_crash "/home/${ISOTEST_USER}/wk/webkit2gtk-4.1/WebKitWebProcess" teardown
    grep -q 'TimerBase' "${H_OUT}/journal-teardown.txt" || h_res FAIL-test "teardown: the core dump's trace does not show TimerBase (journal-teardown.txt)"
    grep -q 'quit unexpectedly' "${H_OUT}/notify-teardown.txt" && h_res FAIL-product "teardown abort of WebKitWebProcess still offered a crash report (notify-teardown.txt)" || h_res PASS "teardown abort of WebKitWebProcess: no crash offer"
    grep -q 'not offering a report for WebKitWebProcess' "${H_OUT}/journal-teardown.txt" && h_res PASS "teardown abort logged in the journal" || h_res FAIL-product "no journal line for the filtered helper crash (journal-teardown.txt)"
    wk_crash "/home/${ISOTEST_USER}/wk/webkit2gtk-4.1/WebKitWebProcess" running main
    grep -q 'quit unexpectedly' "${H_OUT}/notify-running.txt" && h_res PASS "WebKitWebProcess aborting while it runs is still offered (notify-running.txt)" || h_res FAIL-product "a helper crash outside the teardown is not offered (notify-running.txt)"
    wk_crash "/home/${ISOTEST_USER}/wk/webkit-teardown-other" other
    grep -q 'quit unexpectedly' "${H_OUT}/notify-other.txt" && h_res PASS "the same teardown in another program is still offered" || h_res FAIL-product "a non-helper program's crash is not offered (notify-other.txt)"
}

# ---- Storage: a USB stick under /media, drive names (Tier 3) ---------------
# Run with DEVVM_USB_DISKS=<a copy of out/fixtures-usb/stick.img> (FAT, label
# NIGHTSTICK).
item_storageusb() {
    local dev _
    for _ in $(seq 20); do dev="$(h_vm "lsblk -rno PATH,LABEL | awk '\$2==\"NIGHTSTICK\"{print \$1; exit}'")"; [[ -n "${dev}" ]] && break; sleep 2; done
    [[ -n "${dev}" ]] || { h_res FAIL-test "no USB stick in the guest (run with DEVVM_USB_DISKS)"; return; }
    # As if the person plugged it in at the desktop: udisks mounts it under
    # /media for them. The SSH command is not in the seat's session, so a test
    # rule lets udisks' mount through for the test user.
    h_vm "sudo tee /etc/polkit-1/rules.d/49-h-usb.rules >/dev/null; sudo systemctl restart polkit" <<RULES
polkit.addRule(function(action, subject) {
    if (action.id.indexOf("org.freedesktop.udisks2.filesystem-mount") == 0 && subject.user == "${ISOTEST_USER}") { return polkit.Result.YES; }
});
RULES
    sleep 3
    h_session "udisksctl mount --no-user-interaction -b ${dev}" > "${H_OUT}/mount.txt" 2>&1
    h_vm "findmnt -no TARGET ${dev}; lsblk -o NAME,LABEL,RM,TRAN,MOUNTPOINT" >> "${H_OUT}/mount.txt" 2>&1
    local mounted=0
    grep -q '^/media/' "${H_OUT}/mount.txt" && mounted=1
    (( mounted )) && h_res PASS "stick mounted under /media ($(grep -m1 '^/media/' "${H_OUT}/mount.txt"))" || { h_res FAIL-test "stick not mounted under /media (mount.txt): the rest has no product verdict"; return; }
    local scheme
    for scheme in dark light; do
        h_theme "${scheme}"; h_settings_open "kcm_${OWN}_storage"; sleep 12
        h_shot "storage-usb-${scheme}"; dump --app settings > "${H_OUT}/storage-usb-${scheme}.txt"
    done
    local t="${H_OUT}/storage-usb-dark.txt"
    grep -q -i 'NIGHTSTICK' "${t}" && h_res PASS "the stick is listed by its name" || h_res FAIL-product "the stick is not listed by its label (storage-usb-dark.txt)"
    grep -qP '\tOpen in Files\t' "${t}" && h_res PASS "Open in Files offered" || h_res FAIL-product "no Open in Files for the stick"
    grep -qP '\t(Safely remove|Eject)\t' "${t}" && h_res PASS "Safely remove/Eject offered" || h_res FAIL-product "no Safely remove/Eject for the stick"
    grep -qP '\tFormat [^\t]*NIGHTSTICK|\tFormat…\t' "${t}" && h_res PASS "Format offered for the stick ($(grep -oP '\tFormat [^\t]*' "${t}" | head -n1 | tr -d '\t'))" || h_res FAIL-product "no Format for the stick"
    grep -P '^(heading|label|list item|static|section|panel)\t' "${t}" | cut -f2 | grep -n -E '\b(vd[a-z][0-9]*|sd[a-z][0-9]*|nvme[0-9]n[0-9](p[0-9]+)?|/dev/)' > "${H_OUT}/raw-device-names.txt" || true
    [[ ! -s "${H_OUT}/raw-device-names.txt" ]] && h_res PASS "no device name (vda, sdb, /dev/...) in any title on the page" || h_res FAIL-product "device names shown: $(tr '\n' ' ' < "${H_OUT}/raw-device-names.txt" | head -c 200)"
    grep -q -P '^[^\t]*\tSystem disk, read-only here|System disk, read-only here' "${t}" && h_res PASS "system disk shown read-only, no Format for it" || h_res FAIL-product "system disk line missing"
    grep -qP '\tFormat [^\t]*(System|vda)' "${t}" && h_res FAIL-product "Format offered for the system disk" || true
    # Safely remove by a real click: the stick leaves /media.
    if click_or_test "Safely remove" --app settings || click_or_test "Eject" --app settings; then
        sleep 6; h_shot storage-usb-removed
        h_vm "findmnt -no TARGET ${dev} || echo not-mounted" > "${H_OUT}/after-remove.txt" 2>&1
        grep -q not-mounted "${H_OUT}/after-remove.txt" && h_res PASS "Safely remove unmounted the stick" || h_res FAIL-product "the stick is still mounted after Safely remove (after-remove.txt)"
    fi
}

# ---- desktop: a file dragged from Files with Ctrl is copied (Tier 2) --------
item_ctrlcopy() {
    h_vm "rm -rf ~/dragsrc ~/Desktop/*; mkdir -p ~/dragsrc ~/Desktop/DropFolder && echo copy > ~/dragsrc/ctrlcopy.txt && echo move > ~/dragsrc/plainmove.txt && echo d > ~/Desktop/fromdesk.txt"
    sleep 6; h_shot desktop-icons; dump --app shell | grep -P '^list item\t' > "${H_OUT}/desktop-icons.txt"
    echo "desktop icons in the tree: $(cut -f2 "${H_OUT}/desktop-icons.txt" | tr '\n' ',')" >> "${H_OUT}/result.txt"
    h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; true"; sleep 1
    h_session "systemd-run --user --quiet --collect --unit=h-drag dolphin --new-window /home/${ISOTEST_USER}/dragsrc"; sleep 10
    local src folder
    folder="$(h_find DropFolder --app shell --wait 10)" || { h_res FAIL-test "the DropFolder icon is not on the desktop (desktop-icons.png/.txt)"; return; }
    # Files -> a desktop folder, Ctrl held: a copy
    src="$(h_find ctrlcopy.txt --app dolphin --wait 10)" || { h_res FAIL-test "ctrlcopy.txt not found in Files"; return; }
    # shellcheck disable=SC2046
    H_DRAG_MOD=ctrl H_DRAG_SHOT=ctrl-drag-hover h_drag $(h_center "${src}") $(h_center "${folder}") || { h_res FAIL-test "Ctrl drag could not be done (harness.log)"; return; }
    sleep 6; h_shot ctrl-dropped
    h_vm "ls ~/Desktop/DropFolder/ctrlcopy.txt ~/dragsrc/ctrlcopy.txt" > "${H_OUT}/ctrl-copy.txt" 2>&1
    [[ "$(grep -c 'ctrlcopy.txt$' "${H_OUT}/ctrl-copy.txt")" == 2 ]] && h_res PASS "Files -> desktop folder with Ctrl: copied (both places hold it; ctrl-drag-hover.png)" || h_res FAIL-product "Files -> desktop folder with Ctrl did not copy ($(tr '\n' ' ' < "${H_OUT}/ctrl-copy.txt"); ctrl-drag-hover.png)"
    # Files -> the same folder, no key: a move
    src="$(h_find plainmove.txt --app dolphin --wait 10)" && {
        # shellcheck disable=SC2046
        H_DRAG_SHOT=plain-drag-hover h_drag $(h_center "${src}") $(h_center "${folder}"); sleep 6
        h_vm "ls ~/Desktop/DropFolder/plainmove.txt ~/dragsrc/plainmove.txt" > "${H_OUT}/plain-move.txt" 2>&1
        grep -q 'DropFolder/plainmove.txt$' "${H_OUT}/plain-move.txt" && ! grep -q '^/home/[^ ]*/dragsrc/plainmove.txt$' "${H_OUT}/plain-move.txt" && h_res PASS "Files -> desktop folder without a key: moved" || h_res FAIL-product "Files -> desktop folder without a key did not move ($(tr '\n' ' ' < "${H_OUT}/plain-move.txt"))"
    }
    # A desktop icon -> Files with Ctrl: a copy
    local dsk fx fy fw fh
    dsk="$(h_find fromdesk.txt --app shell --wait 10)" || dsk=""
    read -r fx fy fw fh <<<"$(h_find dragsrc --role frame --app dolphin --wait 5)"
    if [[ -n "${dsk}" && -n "${fw}" ]]; then
        # shellcheck disable=SC2046
        H_DRAG_MOD=ctrl H_DRAG_SHOT=desk-ctrl-drag-hover h_drag $(h_center "${dsk}") $((fx + fw * 3 / 4)) $((fy + fh - 80)) || true
        sleep 6; h_shot desk-ctrl-dropped
        h_vm "ls ~/Desktop/fromdesk.txt ~/dragsrc/fromdesk.txt" > "${H_OUT}/desk-ctrl-copy.txt" 2>&1
        [[ "$(grep -c 'fromdesk.txt$' "${H_OUT}/desk-ctrl-copy.txt")" == 2 ]] && h_res PASS "desktop icon -> Files with Ctrl: copied" || h_res FAIL-product "desktop icon -> Files with Ctrl did not copy ($(tr '\n' ' ' < "${H_OUT}/desk-ctrl-copy.txt"); desk-ctrl-drag-hover.png)"
    else
        h_res FAIL-test "fromdesk.txt or the Files window not found"
    fi
}

# ---- frames: tiling (1 minute) and the taskbar's first attach, virgl --------
# tests/perf/frames.sh drives its own VM: here on an overlay of the base.
item_frames() {
    rm -rf "${H_WORK}/fvm"; install -d "${H_WORK}/fvm"
    qemu-img create -q -f qcow2 -F qcow2 -b "$(realpath "${H_BASE}/disk.qcow2")" "${H_WORK}/fvm/disk.qcow2"
    cp "${H_BASE}/efivars.fd" "${H_WORK}/fvm/"; [[ ! -r "${H_BASE}/known_hosts" ]] || cp "${H_BASE}/known_hosts" "${H_WORK}/fvm/"
    chmod 644 "${H_WORK}"/fvm/*
    PERF_STEPS="${H_FRAMES_STEPS:-taskbar tiling}" DEVVM_GPU=virgl timeout 2400 "${REPO_ROOT}/tests/perf/frames.sh" vm "${H_WORK}/fvm" "${H_OUT}/frames" > "${H_OUT}/frames-run.log" 2>&1
    rm -f "${H_WORK}/fvm/disk.qcow2"
    [[ -s "${H_OUT}/frames/frames.json" ]] || { h_res FAIL-test "frames.sh wrote no frames.json (frames-run.log)"; return; }
    python3 -I - "${H_OUT}/frames/frames.json" >> "${H_OUT}/frames-verdict.txt" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
for output, rows in (d.get("outputs") or {}).items():
    for r in rows:
        print("%s\t%s\t%s" % (r.get("animation"), r.get("dropped"), json.dumps({"output": output, **{k: r.get(k) for k in ("frames", "p50_ms", "p99_ms", "max_ms", "first_frame_ms", "refresh_ms")}})))
PY
    local name dropped rest
    while IFS=$'\t' read -r name dropped rest; do
        [[ "${name}" == taskbar* || "${name}" == tiling* ]] || continue
        if [[ "${dropped}" == 0 ]]; then h_res PASS "frames ${name}: 0 dropped on virgl ${rest}"
        elif [[ "${dropped}" =~ ^[0-9]+$ ]]; then h_res FAIL-product "frames ${name}: ${dropped} dropped on virgl ${rest}"
        else h_res FAIL-test "frames ${name}: no dropped count (${rest})"; fi
    done < "${H_OUT}/frames-verdict.txt"
    grep -q . "${H_OUT}/frames-verdict.txt" || h_res FAIL-test "frames.json not understood (frames-verdict.txt)"
}

# ---- Rings (Tier 3, VM_SIZE=big): tests/vm/test-rings.sh on the base --------
item_rings() {
    local debs=() f
    rm -f "${OUT_DIR}/test/rings/report.txt"
    for f in "$(cat "${H_BASE}/debs-folder.txt")"/*.deb; do [[ "${f}" == *-dbgsym_* ]] || debs+=("${f}"); done
    RINGTEST_DISK="$(realpath "${H_BASE}/disk.qcow2")" RINGTEST_DEBS="${debs[*]}" RINGTEST_TRACE=1 \
        timeout 5400 "${REPO_ROOT}/tests/vm/test-rings.sh" ${H_RING_CASES:-manual boot retention broken} > "${H_OUT}/rings-run.log" 2>&1
    local d="${OUT_DIR}/test/rings"
    cp "${d}/report.txt" "${H_OUT}/" 2>/dev/null
    for f in "${d}"/*/case.log "${d}"/*/apt.log "${d}"/*/rings-result.txt "${d}"/*/restore-journal.txt; do
        [[ -r "${f}" ]] && cp "${f}" "${H_OUT}/$(basename "$(dirname "${f}")")-$(basename "${f}")"
    done
    local line
    while read -r line; do
        case "${line}" in
            ok*) h_res PASS "rings ${line#ok }" ;;
            FAIL*) h_res FAIL-product "rings ${line#FAIL } (copy of case.log in this folder: look whether a check or the test stopped it)" ;;
        esac
    done < "${H_OUT}/report.txt"
    [[ -s "${H_OUT}/report.txt" ]] || h_res FAIL-test "test-rings.sh wrote no report (rings-run.log)"
}

# ---- Bottles: the no-internet message on screen (Tier 2) --------------------
# No internet for the guest while SSH keeps working: no default route and no
# name service (SSH comes over the local subnet from QEMU's forward).
item_bottlesnet() {
    h_vm "flatpak remotes --columns=name,url; ip route" > "${H_OUT}/before.txt" 2>&1
    h_vm "sudo ip route del default; sudo nft add table inet hoff; sudo nft 'add chain inet hoff out { type filter hook output priority 0 ; }'; sudo nft add rule inet hoff out udp dport 53 drop; sudo nft add rule inet hoff out tcp dport 53 drop; getent hosts dl.flathub.org || echo no-name" > "${H_OUT}/offline.txt" 2>&1
    grep -q no-name "${H_OUT}/offline.txt" && h_res PASS "the guest is offline (no route, no name service; SSH kept)" || { h_res FAIL-test "the guest still resolves names (offline.txt)"; return; }
    local lang loc scheme
    for lang in en it; do for scheme in dark light; do
        loc=en_US.UTF-8; [[ "${lang}" == it ]] && loc=it_IT.UTF-8
        h_theme "${scheme}"
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-windows-app( |\$)'; printf 'MZ' > /tmp/test.exe; systemd-run --user --quiet --collect --property=KillMode=process --unit=h-win-${lang}-${scheme} --setenv=LANGUAGE=${lang} --setenv=LANG=${loc} --setenv=LC_MESSAGES=${loc} ${OWN}-windows-app /tmp/test.exe"
        sleep 6
        local get; get="$(dump --app windows | grep -oP '^(push )?button\t\KGet Bottles[^\t]*|^(push )?button\t\KScarica Bottles[^\t]*|^(push )?button\t\KOttieni Bottles[^\t]*' | head -n1)"
        if [[ -z "${get}" ]]; then dump --app windows > "${H_OUT}/no-get-${lang}-${scheme}.txt"; h_res FAIL-test "${lang} ${scheme}: no Get Bottles button found (no-get-${lang}-${scheme}.txt)"; continue; fi
        click_or_test "${get}" --app windows || continue
        sleep 12; h_shot "offline-${lang}-${scheme}"; dump --app windows > "${H_OUT}/offline-${lang}-${scheme}.txt"
        if [[ "${lang}" == en ]]; then
            has "There is no internet connection, so Bottles could not be downloaded." "${H_OUT}/offline-${lang}-${scheme}.txt" && h_res PASS "en ${scheme}: the no-internet message is on screen (offline-en-${scheme}.png)" || h_res FAIL-product "en ${scheme}: no no-internet message (offline-en-${scheme}.txt/.png)"
        else
            grep -qi 'internet' "${H_OUT}/offline-${lang}-${scheme}.txt" && h_res PASS "it ${scheme}: the message names the missing internet in Italian ($(grep -i -o '[^	]*internet[^	]*' "${H_OUT}/offline-${lang}-${scheme}.txt" | head -n1 | head -c 140))" || h_res FAIL-product "it ${scheme}: no Italian no-internet message (offline-it-${scheme}.txt/.png)"
        fi
    done; done
}

# ---- why KWin writes no frame log (diagnostic for frames.sh) ----------------
item_framesdiag() {
    h_vm "echo '--- first boot'; cat /proc/cmdline; loginctl show-session \$(loginctl list-sessions --no-legend | awk '{print \$1; exit}') -p Type; ls /dev/dri; sudo journalctl -b --no-pager -o cat | grep -a 'selvara-drivers' | head" > "${H_OUT}/diag-first-boot.txt" 2>&1
    h_vm "mkdir -p ~/.config/plasma-workspace/env; echo 'export KWIN_LOG_PERFORMANCE_DATA=1' > ~/.config/plasma-workspace/env/kwin-perf.sh; rm -f ~/'kwin perf statistics '*.csv"
    # How long until boot-ok marks this start good (a restart before that
    # makes the next start Safe Graphics).
    local w=0
    while (( w < 200 )) && h_vm "sudo grub-editenv /boot/efi/EFI/${OWN}/grubenv list 2>/dev/null | grep -qx boot_pending=1"; do sleep 5; w=$((w + 5)); done
    echo "boot_pending cleared ${w} s after the check began (about $((w + 45)) s after the session started)" >> "${H_OUT}/result.txt"
    h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    sleep 25
    local _; for _ in $(seq 90); do h_vm true 2>/dev/null && break; sleep 5; done
    h_wait_session || { h_res FAIL-test "no session after the reboot"; return; }
    sleep 30
    h_session "echo '--- user env'; systemctl --user show-environment | grep -i kwin; echo '--- kwin processes'; ps -eo pid,user,args | grep -i '[k]win'; echo '--- session'; loginctl show-session \$(loginctl list-sessions --no-legend | awk '\$3==\"${ISOTEST_USER}\" {print \$1; exit}') -p Type -p Desktop; for p in \$(pgrep -f kwin_wayland); do echo \"pid \$p\"; tr '\\0' '\\n' < /proc/\$p/environ | grep -i -E '^KWIN'; done; echo '--- glxinfo'; (eglinfo 2>/dev/null || true) | grep -i -m3 renderer; echo '--- csv'; find ~ -maxdepth 3 -iname '*perf*statistic*'; echo '--- kwin cmdline'; pgrep -a -u ${ISOTEST_USER} kwin_wayland; echo '--- env dir'; ls -la ~/.config/plasma-workspace/env; echo '--- journal'; journalctl --user -b -o cat --no-pager | grep -i -E 'perf|statistic' | head" > "${H_OUT}/diag.txt" 2>&1
    h_vm "echo '--- cmdline'; cat /proc/cmdline; echo '--- grubenv'; sudo grub-editenv list 2>&1; echo '--- previous boot'; sudo journalctl -b -1 --no-pager -o short-precise | grep -a -i -E 'selvara-drivers|safe graphics|kwin_wayland.*(fail|crash|abort)|sddm.*(fail|error)' | tail -n 30; echo '--- this boot, drivers'; sudo journalctl -b --no-pager -o cat | grep -a 'selvara-drivers' | head -n 20" > "${H_OUT}/diag-boot.txt" 2>&1
    h_vm "echo '--- sddm'; grep -rh -E '^(Session|User)=' /etc/sddm.conf /etc/sddm.conf.d/ 2>/dev/null; echo '--- journal (why X11)'; sudo journalctl -b --no-pager -o short-precise | grep -a -i -E 'gpu-check|safe graphics|fallback|x11 session|plasmax11|wayland.*(fail|not)|kwin_wayland.*(error|fail)|selvara.*session' | head -n 40; echo '--- /var/lib/${OWN}'; sudo ls -la /var/lib/${OWN}/ 2>&1 | head -30; echo '--- drm'; ls /dev/dri; cat /sys/class/drm/card*/device/uevent 2>/dev/null | grep DRIVER" > "${H_OUT}/diag-session.txt" 2>&1
    h_shot desktop-virgl
    grep -q 'Type=x11' "${H_OUT}/diag.txt" && h_res FAIL-product "on virgl, after a restart made once boot-ok marked the start good, the session is X11 (diag.txt, diag-boot.txt)"
    grep -q 'kwin perf statistics' "${H_OUT}/diag.txt" && h_res PASS "KWin writes its frame log (diag.txt)" || h_res FAIL-test "KWin wrote no frame log (diag.txt)"
}

# ---- lock screen: unlock with the password while the computer is busy -------
lock_sid() { h_vm "loginctl list-sessions --no-legend | awk '\$3==\"${ISOTEST_USER}\" {print \$1}' | while read -r s; do [ \"\$(loginctl show-session \$s -p Type --value)\" = wayland ] && echo \$s; done | head -n1"; }
locked() { h_vm "loginctl show-session $1 -p LockedHint --value"; }
item_lockunlock() {
    local pw sid i n="${H_LOCK_ROUNDS:-6}" waited ready
    pw="lk$(head -c 5 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    h_vm "echo '${ISOTEST_USER}:${pw}' | sudo chpasswd"
    sid="$(lock_sid)"; [[ -n "${sid}" ]] || { h_res FAIL-test "no Wayland session found"; return; }
    # Load: two busy loops and a disk writer, as during the gate's soak.
    h_vm "nohup sh -c 'while :; do :; done' >/dev/null 2>&1 & nohup sh -c 'while :; do :; done' >/dev/null 2>&1 & nohup sh -c 'while :; do dd if=/dev/zero of=/var/tmp/h-load bs=1M count=200 conv=fsync 2>/dev/null; done' >/dev/null 2>&1 &"
    sleep 5
    for ((i = 1; i <= n; i++)); do
        h_vm "loginctl lock-session ${sid}"
        waited=0; ready=0
        while (( waited < 30 )); do
            sleep 1; waited=$((waited + 1))
            [[ "$(locked "${sid}")" == yes ]] || continue
            # the greeter's password field is there and has the focus
            if dump --app kscreenlocker | grep -q -P '\tEnter Password\t|^(password text|text)\t'; then ready=1; break; fi
        done
        h_still "${H_OUT}/round-${i}-locked.png"
        if (( ! ready )); then
            dump --app kscreenlocker > "${H_OUT}/round-${i}-greeter.txt"
            if [[ "$(locked "${sid}")" != yes ]]; then
                h_res FAIL-test "round ${i}: the session did not lock in 30 s (round-${i}-locked.png)"; continue
            fi
            echo "NOTE round ${i}: the greeter's password field is not in the accessibility tree; typed as a person would, after 30 s locked" >> "${H_OUT}/result.txt"
            h_key shift; sleep 1.5
        fi
        h_type "${pw}"; h_key ret
        waited=0
        while (( waited < 20 )) && [[ "$(locked "${sid}")" == yes ]]; do sleep 1; waited=$((waited + 1)); done
        if [[ "$(locked "${sid}")" == no ]]; then
            h_res PASS "round ${i} under load: the password typed in the focused field unlocked in ${waited} s"
        else
            h_still "${H_OUT}/round-${i}-still-locked.png"
            dump --app kscreenlocker > "${H_OUT}/round-${i}-after-typing.txt"
            h_res FAIL-product "round ${i} under load: the right password typed into the focused field did not unlock within 20 s (round-${i}-still-locked.png, round-${i}-after-typing.txt)"
            h_vm "loginctl unlock-session ${sid}" >/dev/null 2>&1; sleep 3
        fi
        sleep 4
    done
    h_vm "pkill -u ${ISOTEST_USER} -f 'while :; do' ; rm -f /var/tmp/h-load; true"
}

# ---- Files stays in the dock after a soak ------------------------------------
item_filesdock() {
    local i n="${H_SOAK_CYCLES:-15}" r
    dump --app shell | grep -P '^button\tFiles\t' > "${H_OUT}/dock-before.txt"
    [[ -s "${H_OUT}/dock-before.txt" ]] || { h_res FAIL-test "Files not in the dock before the soak (dock-before.txt)"; return; }
    for ((i = 1; i <= n; i++)); do
        click_or_test Files --role button --app shell >/dev/null 2>&1; sleep 4
        h_key ctrl-q; sleep 2
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; true"
        h_session "busctl --user call org.kde.kglobalaccel /component/${OWN}_shell org.kde.kglobalaccel.Component invokeShortcut s toggle_activity_island" >/dev/null 2>&1; sleep 1; h_key esc
        H_FIND_WAIT=3 h_click "Control Center" --role button --app shell >/dev/null 2>&1; sleep 1; h_key esc; sleep 1
        h_session "systemd-run --user --quiet --collect --unit=h-soak-${i} ${OWN}-settings kcm_${OWN}_storage" ; sleep 4
        h_settings_stop
        r="$(dump --app shell | grep -c -P '^button\tFiles\t')"
        echo "cycle ${i}: Files buttons in the dock: ${r}" >> "${H_OUT}/soak.txt"
        if [[ "${r}" == 0 ]]; then h_shot "dock-cycle-${i}"; fi
    done
    h_shot dock-after
    dump --app shell > "${H_OUT}/dock-after.txt"
    grep -q -P '^button\tFiles\t' "${H_OUT}/dock-after.txt" && ! grep -q ': 0$' "${H_OUT}/soak.txt" \
        && h_res PASS "Files stayed in the dock through ${n} cycles of opening and closing it, Settings, the Island and Control Center (soak.txt, dock-after.png)" \
        || h_res FAIL-product "Files missing from the dock during or after the soak (soak.txt, dock-*.png)"
}

# ---- dragging files between Files and the desktop, every key (n3c-desk) -----
# Files -> a desktop folder: no key moves (same disk), Ctrl copies, Shift
# moves, Ctrl+Shift and Alt make a link, no key from another disk copies.
# A desktop icon -> Files: Ctrl copies, Shift moves, Ctrl+Shift makes a link,
# no key is Files' own choice (its menu). A desktop icon -> an empty place
# on the desktop and onto a desktop folder.
dd_files() { # folder: Files shows it, alone
    h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; systemctl --user stop h-drag.service 2>/dev/null; true"; sleep 2
    h_session "systemd-run --user --quiet --collect --unit=h-drag dolphin --new-window $1"; sleep 10
}
dd_check() { # name, shell test in the guest, what it proves
    if h_vm "$2" >/dev/null 2>&1; then h_res PASS "$1: $3"; else
        h_vm "ls -la ~/Desktop ~/Desktop/DropFolder ~/dragsrc /run/user/\$(id -u)/xvol 2>&1" > "${H_OUT}/$(echo "$1" | tr ' >/' '___')-state.txt" 2>&1
        h_res FAIL-product "$1: not $3 ($(echo "$1" | tr ' >/' '___')-state.txt)"; fi
}
item_desktopdrag() {
    h_vm "rm -rf ~/dragsrc ~/Desktop/* /run/user/\$(id -u)/xvol; mkdir -p ~/dragsrc ~/Desktop/DropFolder /run/user/\$(id -u)/xvol
        for n in a-plain b-ctrl c-shift d-ctrlshift e-alt; do echo \$n > ~/dragsrc/\$n.txt; done
        echo f > /run/user/\$(id -u)/xvol/f-othervolume.txt
        for n in dk-ctrl dk-shift dk-link dk-plain dk-place dk-into; do echo \$n > ~/Desktop/\$n.txt; done"
    h_vm "findmnt -no SOURCE,FSTYPE -T /run/user/\$(id -u)/xvol; findmnt -no SOURCE,FSTYPE -T ~/Desktop" > "${H_OUT}/volumes.txt" 2>&1
    h_vm "grep -A3 -i 'MouseBindings' ~/.config/kwinrc /etc/xdg/kwinrc 2>/dev/null; kreadconfig6 --file kwinrc --group MouseBindings --key CommandAllKey" > "${H_OUT}/kwin-mod-key.txt" 2>&1
    sleep 6; h_shot desktop-icons
    local folder src name keys expect
    folder="$(h_find DropFolder --app shell --wait 10)" || { h_res FAIL-test "the DropFolder icon is not on the desktop (desktop-icons.png)"; return; }
    dd_files "/home/${ISOTEST_USER}/dragsrc"
    for spec in "a-plain::test -f ~/Desktop/DropFolder/a-plain.txt -a ! -e ~/dragsrc/a-plain.txt -a ! -L ~/Desktop/DropFolder/a-plain.txt::moved" \
                "b-ctrl:ctrl:test -f ~/Desktop/DropFolder/b-ctrl.txt -a -f ~/dragsrc/b-ctrl.txt -a ! -L ~/Desktop/DropFolder/b-ctrl.txt::copied" \
                "c-shift:shift:test -f ~/Desktop/DropFolder/c-shift.txt -a ! -e ~/dragsrc/c-shift.txt::moved" \
                "d-ctrlshift:ctrl shift:test -L ~/Desktop/DropFolder/d-ctrlshift.txt -a -f ~/dragsrc/d-ctrlshift.txt::linked" \
                "e-alt:alt:test -L ~/Desktop/DropFolder/e-alt.txt -a -f ~/dragsrc/e-alt.txt::linked"; do
        name="${spec%%:*}"; keys="$(cut -d: -f2 <<<"${spec}")"; expect="${spec##*::}"
        src="$(h_find "${name}.txt" --app dolphin --wait 10)" || { h_res FAIL-test "${name}.txt not found in Files"; continue; }
        # shellcheck disable=SC2046
        H_DRAG_MOD_LATE=1 H_DRAG_MOD="${keys}" H_DRAG_SHOT="files-${name}-hover" h_drag $(h_center "${src}") $(h_center "${folder}") || { h_res FAIL-test "Files -> desktop ${name}: the drag could not be done (harness.log)"; continue; }
        sleep 5
        dd_check "Files -> desktop folder, keys '${keys:-none}' (${name})" "$(sed 's/^[^:]*:[^:]*://; s/::[^:]*$//' <<<"${spec}")" "${expect} (files-${name}-hover.png)"
    done
    dd_files "/run/user/\$(id -u)/xvol"
    if src="$(h_find f-othervolume.txt --app dolphin --wait 10)"; then
        # shellcheck disable=SC2046
        H_DRAG_SHOT=files-f-othervolume-hover h_drag $(h_center "${src}") $(h_center "${folder}") && sleep 5
        dd_check "Files -> desktop folder from another disk, no key" "test -f ~/Desktop/DropFolder/f-othervolume.txt -a -f /run/user/\$(id -u)/xvol/f-othervolume.txt" "copied (volumes.txt, files-f-othervolume-hover.png)"
    else
        h_res FAIL-test "f-othervolume.txt not found in Files"
    fi
    dd_files "/home/${ISOTEST_USER}/dragsrc"
    local fx fy fw fh dsk
    read -r fx fy fw fh <<<"$(h_find dragsrc --role frame --app dolphin --wait 5)"
    [[ -n "${fw}" ]] || { h_res FAIL-test "the Files window was not found"; return; }
    for spec in "dk-ctrl:ctrl:test -f ~/Desktop/dk-ctrl.txt -a -f ~/dragsrc/dk-ctrl.txt -a ! -L ~/dragsrc/dk-ctrl.txt::copied" \
                "dk-shift:shift:test ! -e ~/Desktop/dk-shift.txt -a -f ~/dragsrc/dk-shift.txt::moved"; do
        name="${spec%%:*}"; keys="$(cut -d: -f2 <<<"${spec}")"; expect="${spec##*::}"
        dsk="$(h_find "${name}.txt" --app shell --wait 10)" || { h_res FAIL-test "${name}.txt not on the desktop"; continue; }
        # shellcheck disable=SC2046
        H_DRAG_MOD_LATE=1 H_DRAG_MOD="${keys}" H_DRAG_SHOT="desk-${name}-hover" h_drag $(h_center "${dsk}") $((fx + fw * 3 / 4)) $((fy + fh - 80)) || { h_res FAIL-test "desktop -> Files ${name}: the drag could not be done (harness.log)"; continue; }
        sleep 5; h_shot "desk-${name}-dropped"
        dd_check "desktop icon -> Files, keys '${keys}' (${name})" "$(sed 's/^[^:]*:[^:]*://; s/::[^:]*$//' <<<"${spec}")" "${expect} (desk-${name}-hover.png)"
    done
    # Ctrl+Shift: Wayland has no link action between two programs, so what
    # Files does is recorded, not judged.
    if dsk="$(h_find dk-link.txt --app shell --wait 10)"; then
        # shellcheck disable=SC2046
        H_DRAG_MOD_LATE=1 H_DRAG_MOD="ctrl shift" H_DRAG_SHOT=desk-dk-link-hover h_drag $(h_center "${dsk}") $((fx + fw * 3 / 4)) $((fy + fh - 80)); sleep 5
        echo "NOTE desktop icon -> Files, Ctrl+Shift: $(h_vm 'for f in ~/Desktop/dk-link.txt ~/dragsrc/dk-link.txt; do if [ -L "$f" ]; then echo "$f link"; elif [ -e "$f" ]; then echo "$f file"; else echo "$f absent"; fi; done' | tr '\n' ' ') (desk-dk-link-hover.png)" >> "${H_OUT}/result.txt"
    fi
    # No key: Files asks (KIO's drop menu), as for a drag between two Files windows.
    if dsk="$(h_find dk-plain.txt --app shell --wait 10)"; then
        # shellcheck disable=SC2046
        H_DRAG_SHOT=desk-dk-plain-hover h_drag $(h_center "${dsk}") $((fx + fw * 3 / 4)) $((fy + fh - 80))
        sleep 3; h_shot desk-dk-plain-menu; dump --app dolphin > "${H_OUT}/desk-dk-plain-menu.txt"
        # The menu is a window of its own, outside the accessibility dump:
        # nothing is carried out until it is answered, and the picture shows it.
        dd_check "desktop icon -> Files, no key (dk-plain)" "test -f ~/Desktop/dk-plain.txt -a ! -e ~/dragsrc/dk-plain.txt" "left to Files, which asks Move Here / Copy Here / Link Here as for any drag between two programs (desk-dk-plain-menu.png)"
        h_key esc; sleep 1
    else
        h_res FAIL-test "dk-plain.txt not on the desktop"
    fi
    h_session "systemctl --user stop h-drag.service 2>/dev/null; pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; true"; sleep 2
    # A desktop icon to an empty place three cells down: it takes that cell.
    local x y w h x2 y2 w2 h2
    read -r x y w h <<<"$(h_find dk-place.txt --app shell --wait 10)"
    if [[ -n "${w}" ]]; then
        H_DRAG_SHOT=desk-place-hover h_drag $((x + w / 2)) $((y + h / 2)) $((x + w / 2)) $((y + h / 2 + 3 * 104)); sleep 3
        read -r x2 y2 w2 h2 <<<"$(h_find dk-place.txt --app shell --wait 10)"
        h_shot desk-place-dropped
        if [[ -n "${y2}" ]] && (( y2 - y > 250 && y2 - y < 370 )) && h_vm "test -f ~/Desktop/dk-place.txt"; then
            h_res PASS "desktop icon -> empty place: it took the cell three rows down (y ${y} -> ${y2}; desk-place-dropped.png)"
        else
            h_res FAIL-product "desktop icon -> empty place: y ${y} -> ${y2:-gone} (desk-place-dropped.png)"
        fi
    else h_res FAIL-test "dk-place.txt not on the desktop"; fi
    if dsk="$(h_find dk-into.txt --app shell --wait 10)" && folder="$(h_find DropFolder --app shell --wait 10)"; then
        # shellcheck disable=SC2046
        H_DRAG_SHOT=desk-into-hover h_drag $(h_center "${dsk}") $(h_center "${folder}"); sleep 4
        dd_check "desktop icon -> desktop folder, no key" "test -f ~/Desktop/DropFolder/dk-into.txt -a ! -e ~/Desktop/dk-into.txt" "moved (desk-into-hover.png)"
    else
        h_res FAIL-test "dk-into.txt or DropFolder not on the desktop"
    fi
    h_vm "ls -la ~/Desktop ~/Desktop/DropFolder ~/dragsrc" > "${H_OUT}/final-state.txt" 2>&1
    h_vm "journalctl --user -b -o cat --no-pager | grep -a -i -E 'DesktopIcons|desktopfiles|qml.*(error|TypeError)' | tail -n 40" > "${H_OUT}/shell-journal.txt" 2>&1
}

# ---- the start check: Safe Graphics only after a start that failed (n3c-desk) --
# ADR-0570 and ADR-0840. Each start is judged from outside: the kernel
# command line (nomodeset is Safe Graphics), the session type, and pictures
# of the screen taken every second while GRUB runs (the menu shows only
# after a failed start).
# Where the start flag is: GRUB's block on the EFI partition (UEFI), or
# /boot/grub/grubenv (BIOS, ADR-0841).
BC_ENVFILE="/boot/efi/EFI/${H_OWN}/grubenv"
bc_pending() { h_vm "sudo grub-editenv ${BC_ENVFILE} list 2>/dev/null | sed -n 's/^boot_pending=//p'"; }
bc_state() { # name
    h_vm "echo '--- cmdline'; cat /proc/cmdline; echo '--- start flag (${BC_ENVFILE})'; sudo grub-editenv ${BC_ENVFILE} list; echo '--- /boot/grub/grubenv'; sudo grub-editenv /boot/grub/grubenv list 2>&1; echo '--- sessions'; for s in \$(loginctl list-sessions --no-legend | awk '{print \$1}'); do loginctl show-session \$s -p Name -p Class -p Type -p State; done; echo '--- note'; ls -la /run/user/*/${H_OWN}-desktop-started 2>&1; echo '--- boot-ok, this start'; sudo journalctl -b -u ${H_OWN}-boot-ok --no-pager -o short-precise; echo '--- boot-ok, previous start'; sudo journalctl -b -1 -u ${H_OWN}-boot-ok --no-pager -o short-precise 2>&1 | tail -n 20; echo '--- power key, previous start'; sudo journalctl -b -1 -o cat MESSAGE_ID=b72ea4a2881545a0b50e200e55b9b071 MESSAGE_ID=3e0117101eb243c1b9a50db3494ab10b 2>&1 | tail -n 3" > "${H_OUT}/$1-state.txt" 2>&1
}
bc_session_type() { h_vm "for s in \$(loginctl list-sessions --no-legend | awk '\$3==\"${ISOTEST_USER}\" {print \$1}'); do loginctl show-session \$s -p Type --value; done | grep -E 'wayland|x11' | head -n1"; }
bc_age() { # seconds since the user's graphical session started
    h_vm "for s in \$(loginctl list-sessions --no-legend | awk '\$3==\"${ISOTEST_USER}\" {print \$1}'); do t=\$(loginctl show-session \$s -p Type --value); case \$t in wayland|x11) ps -o etimes= -p \$(loginctl show-session \$s -p Leader --value) | tr -d ' '; exit;; esac; done"
}
bc_wait_ssh() { local _; for _ in $(seq 120); do h_vm true 2>/dev/null && return 0; sleep 3; done; return 1; }
# Pictures every second from the moment the guest stops answering (or at
# once with "now") for 30 s: the GRUB menu, when it comes, is in them.
bc_watch_boot() { # name [now]
    local _ i
    if [[ "${2:-}" != now ]]; then
        for _ in $(seq 60); do h_vm true 2>/dev/null || break; sleep 1; done
    fi
    for i in $(seq -w 1 30); do h_still "${H_OUT}/$1-boot-${i}.png"; sleep 1; done
    bc_wait_ssh || return 1
}
# The start after a restart: normal (Wayland, no nomodeset) or Safe Graphics.
bc_judge() { # name expected(normal|safe)
    local cmd type
    h_wait_session 60 || true
    sleep 5
    cmd="$(h_vm 'cat /proc/cmdline')"; type="$(bc_session_type)"
    bc_state "$1-next"
    h_shot "$1-desktop"
    if [[ "$2" == normal ]]; then
        if ! grep -qw nomodeset <<<"${cmd}" && [[ "${type}" == wayland ]]; then
            h_res PASS "$1: the next start is the normal one (Wayland, no nomodeset; $1-next-state.txt, $1-boot-*.png, $1-desktop.png)"
        else
            h_res FAIL-product "$1: the next start is not the normal one (session '${type}', cmdline '${cmd}'; $1-next-state.txt, $1-boot-*.png)"
        fi
    else
        if grep -qw nomodeset <<<"${cmd}"; then
            h_res PASS "$1: the next start is Safe Graphics (nomodeset, session '${type:-none}'), after the boot menu ($1-boot-*.png, $1-next-state.txt)"
        else
            h_res FAIL-product "$1: the next start is not Safe Graphics (cmdline '${cmd}'; $1-boot-*.png, $1-next-state.txt)"
        fi
    fi
}
bc_restart_at() { # name seconds-after-login
    local age p
    h_wait_session 60 || { h_res FAIL-test "$1: no session to restart from"; return 1; }
    for _ in $(seq 200); do
        age="$(bc_age)"; [[ -n "${age}" ]] && (( age >= $2 )) && break; sleep 0.5
    done
    p="$(bc_pending)"
    bc_state "$1-before"
    echo "$1: restart ${age} s after the session started, boot_pending was ${p} then" >> "${H_OUT}/result.txt"
    h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_watch_boot "$1" || { h_res FAIL-test "$1: the guest did not come back"; return 1; }
}
item_bootcheck() {
    local normal
    bc_state start
    echo "boot_pending at the first check: $(bc_pending)" >> "${H_OUT}/result.txt"
    # A restart 10, 30 and 90 s after the session started.
    for t in 10 30 90; do
        bc_restart_at "restart-${t}s" "${t}" && bc_judge "restart-${t}s" normal
    done
    # A one-time choice (grub-reboot) after a start that failed: honoured.
    normal="$(h_vm "sudo grep -o \"menuentry_id_option '[^']*'\" /boot/grub/grub.cfg | head -n1 | cut -d\"'\" -f2")"
    echo "grub-reboot entry: ${normal}" >> "${H_OUT}/result.txt"
    h_vm "sudo grub-editenv /boot/efi/EFI/${H_OWN}/grubenv set boot_pending=1 && sudo grub-reboot '${normal}'"
    bc_state grubreboot-before
    # A forced restart (a clean one would mark the start good): the
    # environment files are written to the disk first, as any restart does.
    h_vm "sync" >/dev/null 2>&1
    h_qmp system_reset >/dev/null
    bc_watch_boot grubreboot now && bc_judge grubreboot normal
    # GRUB cannot clear next_entry on Btrfs (other-system): clear it here.
    h_vm "sudo grub-editenv /boot/grub/grubenv unset next_entry"
    # A real failure, the shell does not start: a forced restart gives the
    # menu with Safe Graphics. Then a clean restart from that session is a
    # good start again.
    h_wait_session 60 || true
    h_vm "sudo chmod a-x /usr/bin/${H_OWN}-shell && sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_wait_ssh; sleep 60
    bc_state noshell-before
    echo "no shell: boot_pending $(bc_pending) after 60 s of a session without the desktop" >> "${H_OUT}/result.txt"
    h_shot noshell-screen
    h_qmp system_reset >/dev/null
    bc_watch_boot noshell now && bc_judge noshell safe
    h_vm "sudo chmod a+x /usr/bin/${H_OWN}-shell"; sleep 5
    bc_state cleanafter-before
    h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_watch_boot cleanafter && bc_judge cleanafter normal
    # A real failure, KWin does not start (no session at all): the power
    # button, then the next start gives the menu with Safe Graphics, which
    # reaches the desktop on X11; restored, the start after is normal.
    h_wait_session 60 || true
    h_vm "sudo mv /usr/bin/kwin_wayland /usr/bin/kwin_wayland.off && printf '#!/bin/sh\nexit 1\n' | sudo tee /usr/bin/kwin_wayland >/dev/null && sudo chmod 755 /usr/bin/kwin_wayland && sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_wait_ssh; sleep 60
    bc_state nokwin-before
    echo "no KWin: boot_pending $(bc_pending) after 60 s" >> "${H_OUT}/result.txt"
    h_shot nokwin-screen
    h_qmp system_powerdown >/dev/null
    local w=0; while h_vm true 2>/dev/null && (( w < 120 )); do sleep 2; w=$((w + 2)); done
    sleep 15
    echo "no KWin: the guest stopped answering ${w} s after the power button (the next start's journal of the previous one is in nokwin-next-state.txt)" >> "${H_OUT}/result.txt"
    h_qmp quit >/dev/null 2>&1 || true; sleep 2; "${H_DEVVM}" stop >/dev/null 2>&1 || true
    "${H_DEVVM}" start >> "${H_LOG}" 2>&1 || { h_res FAIL-test "the guest did not start again"; return; }
    bc_watch_boot nokwin now && bc_judge nokwin safe
    h_vm "sudo mv -f /usr/bin/kwin_wayland.off /usr/bin/kwin_wayland"; sleep 3
    h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_watch_boot restored && bc_judge restored normal
}
# The same disk started with BIOS (SeaBIOS): restarts soon after login stay
# normal starts.
item_bootbios() {
    export DEVVM_INSTANCE=bios
    rm -rf "${H_WORK}/vm"; install -d "${H_WORK}/vm"
    qemu-img create -q -f qcow2 -F qcow2 -b "$(realpath "${H_BASE}/disk.qcow2")" "${H_WORK}/vm/disk.qcow2"
    [[ ! -r "${H_BASE}/known_hosts" ]] || cp "${H_BASE}/known_hosts" "${H_WORK}/vm/"
    chmod 644 "${H_WORK}"/vm/*
    "${H_DEVVM}" start >> "${H_LOG}" 2>&1 || { h_res FAIL-test "the BIOS guest did not start"; return; }
    bc_watch_boot bios-first now || { h_res FAIL-test "no SSH from the BIOS guest"; return; }
    h_wait_session 100 || { h_shot bios-no-session; h_res FAIL-test "no session on the BIOS start"; return; }
    h_vm "test -d /sys/firmware/efi && echo uefi || echo bios" > "${H_OUT}/firmware.txt"
    if grep -qx bios "${H_OUT}/firmware.txt"; then h_res PASS "the guest runs on BIOS (firmware.txt)"; else h_res FAIL-test "the guest is not on BIOS (firmware.txt)"; fi
    bc_judge bios-first normal
    for t in 10 90; do
        bc_restart_at "bios-restart-${t}s" "${t}" && bc_judge "bios-restart-${t}s" normal
    done
}

# Restarts timed inside the guest (SSH answers only some seconds after the
# session starts): a unit of the next start restarts the computer once the
# session has run for N seconds, then removes itself.
bc_arm_guest_restart() { # seconds
    h_vm "sudo tee /usr/local/sbin/bc-restart-at >/dev/null" <<SCRIPT
#!/bin/sh
while :; do
    for s in \$(loginctl list-sessions --no-legend | awk '\$3=="${ISOTEST_USER}" {print \$1}'); do
        case "\$(loginctl show-session \$s -p Type --value)" in wayland|x11) ;; *) continue ;; esac
        age=\$(ps -o etimes= -p \$(loginctl show-session \$s -p Leader --value) | tr -d ' ')
        if [ -n "\$age" ] && [ "\$age" -ge $1 ]; then
            echo "restart \$age s after the session started, boot_pending \$(grub-editenv ${BC_ENVFILE} list | sed -n 's/^boot_pending=//p'), note \$(ls /run/user/*/${H_OWN}-desktop-started 2>/dev/null | wc -l)" > /var/log/bc-restart.txt
            systemctl disable bc-restart.service
            systemctl reboot
            exit 0
        fi
    done
    sleep 0.2
done
SCRIPT
    h_vm "sudo chmod 755 /usr/local/sbin/bc-restart-at && printf '[Unit]\nAfter=multi-user.target\n[Service]\nExecStart=/usr/local/sbin/bc-restart-at\n[Install]\nWantedBy=multi-user.target\n' | sudo tee /etc/systemd/system/bc-restart.service >/dev/null && sudo systemctl daemon-reload && sudo systemctl enable bc-restart.service" >/dev/null 2>&1
}
item_bootearly() {
    for t in 5 10; do
        bc_arm_guest_restart "${t}"
        h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
        # The start that restarts itself, then the start after it.
        bc_watch_boot "early-${t}s-first" || { h_res FAIL-test "early-${t}s: the guest did not come back"; continue; }
        local _; for _ in $(seq 60); do h_vm "test ! -e /etc/systemd/system/multi-user.target.wants/bc-restart.service" 2>/dev/null && break; sleep 2; done
        bc_watch_boot "early-${t}s" || { h_res FAIL-test "early-${t}s: the guest did not come back"; continue; }
        echo "early-${t}s: $(h_vm 'cat /var/log/bc-restart.txt')" >> "${H_OUT}/result.txt"
        bc_judge "early-${t}s" normal
    done
}

# A VM held open for manual inspection (H_HOLD seconds, default 2400).
item_hold() {
    echo "held: DEVVM_SLOT=${DEVVM_SLOT} DEVVM_VM_DIR=${DEVVM_VM_DIR}" >> "${H_OUT}/result.txt"
    sleep "${H_HOLD:-2400}"
    H_COMPLETED=1
}

# Only the one-time choice after a failed start (part of item_bootcheck).
item_bootgrub() {
    local normal
    normal="$(h_vm "sudo grep -o \"menuentry_id_option '[^']*'\" /boot/grub/grub.cfg | head -n1 | cut -d\"'\" -f2")"
    echo "grub-reboot entry: ${normal}" >> "${H_OUT}/result.txt"
    h_vm "sudo grub-editenv /boot/efi/EFI/${H_OWN}/grubenv set boot_pending=1 && sudo grub-reboot '${normal}'"
    bc_state grubreboot-before
    h_vm "sync" >/dev/null 2>&1
    h_qmp system_reset >/dev/null
    bc_watch_boot grubreboot now && bc_judge grubreboot normal
    # The same failed start without a one-time choice: the menu, Safe Graphics.
    h_vm "sudo grub-editenv /boot/grub/grubenv unset next_entry && sudo grub-editenv /boot/efi/EFI/${H_OWN}/grubenv set boot_pending=1 && sync"
    h_qmp system_reset >/dev/null
    bc_watch_boot pendingonly now && bc_judge pendingonly safe
}

# ---- "Use this computer without a password" and the lock screen ------------
# On, off and on again, each followed by a restart: with the option on the
# lock screen shows an Unlock button and no field, and the first key opens
# it; with it off the field is back, an empty Enter does not open it and the
# password does.
nopw_greeter() { # tag: the lock screen as the screen reader sees it, and a picture, without any input
    h_still "${H_OUT}/$1.png"
    dump --app kscreenlocker > "${H_OUT}/$1-greeter.txt"
}
nopw_lock() { # tag: locks through logind and waits for the greeter
    local sid w=0; sid="$(lock_sid)"
    h_vm "loginctl lock-session ${sid}"
    while (( w < 30 )); do
        sleep 1; w=$((w + 1))
        [[ "$(locked "${sid}")" == yes ]] || continue
        dump --app kscreenlocker | grep -q -P '\t(Unlock|Enter Password)\t' && break
    done
    sleep 2
    nopw_greeter "$1"
}
nopw_expect_open() { # tag: no field, an Unlock button, the first key unlocks
    local sid w=0; sid="$(lock_sid)"
    nopw_lock "$1"
    [[ "$(locked "${sid}")" == yes ]] && h_res PASS "$1: the session locks" || h_res FAIL-product "$1: the session did not lock"
    if grep -q -P '\tEnter Password\t|^(password text|text)\t' "${H_OUT}/$1-greeter.txt"; then
        h_res FAIL-product "$1: the lock screen shows a password field ($1.png, $1-greeter.txt)"
    elif grep -q -P '^(push )?button\tUnlock\t' "${H_OUT}/$1-greeter.txt"; then
        h_res PASS "$1: Unlock button, no password field ($1.png, $1-greeter.txt)"
    else
        h_res FAIL-test "$1: neither the field nor the Unlock button in the tree ($1-greeter.txt; look at $1.png)"
    fi
    h_key shift
    while (( w < 10 )) && [[ "$(locked "${sid}")" == yes ]]; do sleep 1; w=$((w + 1)); done
    [[ "$(locked "${sid}")" == no ]] && h_res PASS "$1: one key unlocked in ${w} s" || { h_still "${H_OUT}/$1-after-key.png"; h_res FAIL-product "$1: still locked 10 s after a key ($1-after-key.png)"; h_vm "loginctl unlock-session ${sid}"; }
    sleep 3
}
nopw_expect_password() { # tag pw
    local sid w=0; sid="$(lock_sid)"
    nopw_lock "$1"
    grep -q -P '\tEnter Password\t' "${H_OUT}/$1-greeter.txt" && h_res PASS "$1: the lock screen asks for the password ($1.png)" || h_res FAIL-product "$1: no password field ($1.png, $1-greeter.txt)"
    h_key ret; sleep 4
    [[ "$(locked "${sid}")" == yes ]] && h_res PASS "$1: an empty Enter leaves it locked" || h_res FAIL-product "$1: an empty Enter unlocked a lock with a password"
    h_key shift; sleep 3
    [[ "$(locked "${sid}")" == yes ]] && h_res PASS "$1: a key leaves it locked" || h_res FAIL-product "$1: a key unlocked a lock with a password"
    h_type "$2"; h_key ret
    while (( w < 20 )) && [[ "$(locked "${sid}")" == yes ]]; do sleep 1; w=$((w + 1)); done
    [[ "$(locked "${sid}")" == no ]] && h_res PASS "$1: the password unlocked in ${w} s" || { h_still "${H_OUT}/$1-still-locked.png"; h_res FAIL-product "$1: the password did not unlock ($1-still-locked.png)"; h_vm "loginctl unlock-session ${sid}"; }
    sleep 3
}
nopw_switch() { # tag: flips the switch on the Users page (with the Turn On question when it comes)
    h_settings_open "kcm_${OWN}_users"; sleep 4
    click_or_test "Use this computer without a password" --role "check box" || return 1
    sleep 3; dump > "${H_OUT}/$1-names.txt"
    grep -qP '^(push )?button\tTurn On\t' "${H_OUT}/$1-names.txt" && { h_shot "$1-question"; click_or_test "Turn On"; }
    sleep 6; users_state "$1"; h_shot "$1"
    h_settings_stop
}
nopw_restart() { # tag
    local w=0
    # boot-ok marks the start good first (a restart before that makes the next start Safe Graphics)
    while (( w < 200 )) && h_vm "sudo grub-editenv /boot/efi/EFI/${OWN}/grubenv list 2>/dev/null | grep -qx boot_pending=1"; do sleep 5; w=$((w + 5)); done
    h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    sleep 25
    local _; for _ in $(seq 90); do h_vm true 2>/dev/null && break; sleep 5; done
    h_wait_session || { h_shot "$1-no-session"; h_res FAIL-test "$1: no session after the restart"; return 1; }
    sleep 30
    h_helpers
    h_vm "cat ~/.config/kscreenlockerrc; echo '--- sddm'; grep -rh -E '^(User|Session)=' /etc/sddm.conf /etc/sddm.conf.d/ 2>/dev/null" > "${H_OUT}/$1-state.txt" 2>&1
    echo "$1: restarted (boot_pending cleared after ${w} s)" >> "${H_OUT}/result.txt"
}
item_usersnopw() {
    local pw f; pw="np$(head -c 5 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    h_vm "echo '${ISOTEST_USER}:${pw}' | sudo chpasswd"
    # The base logs the tester in by its own lines: kept aside, so the page's
    # switch is what turns automatic login on; put back for the restart with
    # the option off (the check is the lock screen, not the login screen).
    h_vm "sudo grep -l -E '^User=' /etc/sddm.conf /etc/sddm.conf.d/*.conf 2>/dev/null | grep -v zz-${OWN}-autologin" > "${H_OUT}/base-autologin-files.txt" || true
    while read -r f; do
        [[ "${f}" == /* ]] || continue
        h_vm "sudo cp '${f}' /root/h-autologin.conf && echo '${f}' | sudo tee /root/h-autologin.path >/dev/null && sudo sed -i -E '/^(User|Session|Relogin)=/d' '${f}'"
    done < <(grep '^/' "${H_OUT}/base-autologin-files.txt")
    users_rule
    users_state start
    nopw_expect_password before "${pw}"
    nopw_switch on1 || return
    grep -q 'RequirePassword=false' "${H_OUT}/state-on1.txt" && h_res PASS "on: RequirePassword=false written (state-on1.txt)" || h_res FAIL-product "on: RequirePassword=false not written (state-on1.txt)"
    nopw_expect_open on1-locked
    nopw_restart on1-restart || return
    nopw_expect_open on1-restart-locked
    nopw_switch off || return
    grep -q 'RequirePassword=false' "${H_OUT}/state-off.txt" && h_res FAIL-product "off: RequirePassword=false still written (state-off.txt)" || h_res PASS "off: RequirePassword back (state-off.txt)"
    nopw_expect_password off-locked "${pw}"
    h_vm "sudo test -r /root/h-autologin.path && sudo cp /root/h-autologin.conf \"\$(sudo cat /root/h-autologin.path)\"; true"
    nopw_restart off-restart || return
    nopw_expect_password off-restart-locked "${pw}"
    # the base's lines go again, so the page turns automatic login on
    h_vm "sudo test -r /root/h-autologin.path && sudo sed -i -E '/^(User|Session|Relogin)=/d' \"\$(sudo cat /root/h-autologin.path)\"; true"
    nopw_switch on2 || return
    nopw_expect_open on2-locked
    nopw_restart on2-restart || return
    nopw_expect_open on2-restart-locked
}

# A BIOS system: the prepared base (installed with UEFI, the only installed
# disks there are) made BIOS-only on its overlay, as the installer lays out a
# BIOS computer (ADR-0199: no EFI partition, /boot on Btrfs): a BIOS boot
# partition with GRUB for i386-pc, the EFI partition no longer mounted.
# Then restarts 10, 30 and 90 s after login, and two real failures.
item_biosboot() {
    h_vm "sudo apt-get install -y -qq grub-pc-bin" > "${H_OUT}/convert.txt" 2>&1 || { h_res FAIL-test "grub-pc-bin could not be installed (convert.txt)"; return; }
    h_vm "set -e; echo '2048,2048,21686148-6449-6E6F-744E-656564454649' | sudo sfdisk --no-reread --append /dev/vda; sudo partx -a /dev/vda || true; sudo grub-install --target=i386-pc /dev/vda; sudo umount /boot/efi; sudo sed -i '\\|/boot/efi|d' /etc/fstab; sudo systemctl daemon-reload; sudo sfdisk -l /dev/vda; sync" >> "${H_OUT}/convert.txt" 2>&1 || { h_res FAIL-test "the disk could not be made BIOS-only (convert.txt)"; return; }
    h_vm "sudo systemctl poweroff" >/dev/null 2>&1 || true
    local _; for _ in $(seq 40); do h_vm true 2>/dev/null || break; sleep 2; done
    sleep 10; h_qmp quit >/dev/null 2>&1 || true; sleep 2; "${H_DEVVM}" stop >/dev/null 2>&1 || true
    export DEVVM_INSTANCE=bios
    BC_ENVFILE=/boot/grub/grubenv
    "${H_DEVVM}" start >> "${H_LOG}" 2>&1 || { h_res FAIL-test "the BIOS start failed"; return; }
    bc_watch_boot bios-first now || { h_res FAIL-test "no SSH on the BIOS start"; return; }
    h_wait_session 100 || true
    h_vm "test -d /sys/firmware/efi && echo uefi || echo bios; findmnt /boot/efi >/dev/null && echo esp-mounted || echo no-esp; sudo update-grub 2>&1 | tail -n 3; sudo sed -n '/BEGIN .*09_${H_OWN}_bootcheck/,/END .*09_${H_OWN}_bootcheck/p' /boot/grub/grub.cfg; systemctl is-active ${H_OWN}-boot-ok; dpkg-query -W ${H_OWN}-base ${H_OWN}-shell" > "${H_OUT}/bios-setup.txt" 2>&1
    if grep -qx bios "${H_OUT}/bios-setup.txt" && grep -qx no-esp "${H_OUT}/bios-setup.txt" && grep -q 'boot_pending' "${H_OUT}/bios-setup.txt"; then
        h_res PASS "BIOS system: started by SeaBIOS, no EFI partition, the BIOS check in grub.cfg (bios-setup.txt)"
    else
        h_res FAIL-test "not a BIOS system with the BIOS check (bios-setup.txt)"; return
    fi
    sleep 20; bc_state bios-settled
    echo "BIOS: boot_pending $(bc_pending) with the desktop shown" >> "${H_OUT}/result.txt"
    for t in 10 30 90; do
        bc_arm_guest_restart "${t}"
        h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
        bc_watch_boot "bios-${t}s-first" || { h_res FAIL-test "bios-${t}s: the guest did not come back"; continue; }
        for _ in $(seq 60); do h_vm "test ! -e /etc/systemd/system/multi-user.target.wants/bc-restart.service" 2>/dev/null && break; sleep 2; done
        bc_watch_boot "bios-${t}s" || { h_res FAIL-test "bios-${t}s: the guest did not come back"; continue; }
        echo "bios-${t}s: $(h_vm 'cat /var/log/bc-restart.txt')" >> "${H_OUT}/result.txt"
        bc_judge "bios-${t}s" normal
    done
    # Real failures: the shell does not start, then a forced restart.
    h_wait_session 60 || true
    h_vm "sudo chmod a-x /usr/bin/${H_OWN}-shell && sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_watch_boot bios-noshell-pre; sleep 60
    bc_state bios-noshell-before
    echo "BIOS no shell: boot_pending $(bc_pending) after 60 s" >> "${H_OUT}/result.txt"
    h_vm "sync" >/dev/null 2>&1; h_qmp system_reset >/dev/null
    bc_watch_boot bios-noshell now && bc_judge bios-noshell safe
    h_vm "sudo chmod a+x /usr/bin/${H_OWN}-shell"; sleep 5
    h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_watch_boot bios-cleanafter && bc_judge bios-cleanafter normal
    # KWin does not start (no session at all): the power button.
    h_wait_session 60 || true
    h_vm "sudo mv /usr/bin/kwin_wayland /usr/bin/kwin_wayland.off && printf '#!/bin/sh\nexit 1\n' | sudo tee /usr/bin/kwin_wayland >/dev/null && sudo chmod 755 /usr/bin/kwin_wayland && sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_watch_boot bios-nokwin-pre; sleep 60
    bc_state bios-nokwin-before
    echo "BIOS no KWin: boot_pending $(bc_pending) after 60 s" >> "${H_OUT}/result.txt"
    h_qmp system_powerdown >/dev/null
    local w=0; while h_vm true 2>/dev/null && (( w < 120 )); do sleep 2; w=$((w + 2)); done
    sleep 15; h_qmp quit >/dev/null 2>&1 || true; sleep 2; "${H_DEVVM}" stop >/dev/null 2>&1 || true
    "${H_DEVVM}" start >> "${H_LOG}" 2>&1 || { h_res FAIL-test "the BIOS guest did not start again"; return; }
    bc_watch_boot bios-nokwin now && bc_judge bios-nokwin safe
    h_vm "sudo mv -f /usr/bin/kwin_wayland.off /usr/bin/kwin_wayland"; sleep 3
    h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
    bc_watch_boot bios-restored && bc_judge bios-restored normal
}

# ---- older test scripts, run on the prepared base, results mapped ----------
# wrapped NAME RESULTFILE CMD...: runs CMD (which drives its own VM in this
# slot), copies its log folder and maps its PASS/ok and FAIL lines.
wrapped() {
    local name="$1" res="$2"; shift 2
    timeout "${H_WRAP_TIMEOUT:-3000}" "$@" > "${H_OUT}/${name}-run.log" 2>&1
    echo "exit $?" >> "${H_OUT}/${name}-run.log"
    local d; d="$(dirname "${res}")"
    [[ -d "${d}" ]] && cp -r "${d}" "${H_OUT}/${name}-log" 2>/dev/null
    if [[ ! -s "${res}" ]]; then h_res FAIL-test "${name}: the script wrote no result (${name}-run.log)"; return; fi
    local line
    while IFS= read -r line; do
        case "${line}" in
            PASS*|ok\ *|"ok  "*) h_res PASS "${name}: ${line#* }" ;;
            FAIL*) h_res FAIL-product "${name}: ${line#* } (${name}-log)" ;;
        esac
    done < <(sed -E 's/^\[?[0-9]{2}:[0-9]{2}:[0-9]{2}\]? +//' "${res}" | grep -E '^(PASS|FAIL|ok )' | sed 's/^FAIL-product /FAIL /')
}
debs_folder() { cat "${H_BASE}/debs-folder.txt"; }
item_tiling1() {
    wrapped tiling "${H_WORK}/tiling/log/steps.txt" env TILING_DIR="${H_WORK}/tiling" TILING_BASE="${H_BASE}" TILING_DEBS="$(debs_folder)" TILING_DISPLAYS=1 \
        "${REPO_ROOT}/tests/vm/test-tiling.sh"
}
item_sleep() {
    # 5 cycles on two displays, the first wake included, no long sleep;
    # every display photographed at each wake (the script's screenshot rule).
    wrapped sleep "${H_WORK}/sleep/results.txt" env SLP_BASE="${H_BASE}" SLP_DEBS="" SLP_CYCLES="${H_SLP_CYCLES:-5}" \
        SLP_LONG_MINUTES=0 SLP_OUT="${H_WORK}/sleep" DEVVM_SECOND_DISPLAY=1 "${REPO_ROOT}/tests/vm/test-sleep-cycles.sh"
    grep -E 'summary|cycles' "${H_WORK}/sleep/results.txt" 2>/dev/null | tail -n 3 >> "${H_OUT}/result.txt"
}
item_notify() {
    wrapped notify "${H_WORK}/notify/log/result.txt" env NOTIFY_DIR="${H_WORK}/notify" NOTIFY_BASE="${H_BASE}" \
        NOTIFY_DEBS="$(ls "$(debs_folder)"/${OWN}-shell_*.deb)" "${REPO_ROOT}/tests/vm/test-notify-raise.sh"
}
item_widgets() {
    wrapped widgets "${H_WORK}/widgets/log/result.txt" env W_DIR="${H_WORK}/widgets" W_BASE="${H_BASE}" W_DEBS="$(debs_folder)" \
        "${REPO_ROOT}/tests/vm/test-widgets.sh"
}
item_trash() {
    wrapped trash "${H_WORK}/trash/log/result.txt" env TR_DIR="${H_WORK}/trash" TR_BASE="${H_BASE}" \
        TR_DEB="$(ls "$(debs_folder)"/${OWN}-shell_*.deb)" "${REPO_ROOT}/tests/vm/test-ds2-trash.sh"
}

# ---- update 2.2.2 -> the set through Settings > Software Update ------------
# H_BASE: the 2.2.2 base with only the test environment (empty package
# folder); H_UPD_DEBS: the set. The set is a local repository on the guest
# (file:, trusted for the test), the update is started from the page like
# a person, the system restarts by itself; then the versions (dpkg's log),
# the result file, What's new shown once, and test-sddm-login.sh (logout,
# login, lock, unlock through PAM) on the updated disk.
upd_manifest() {
    local deb
    for deb in "${H_UPD_DEBS:?H_UPD_DEBS}"/*.deb; do
        [[ "${deb}" == *-dbgsym_* ]] && continue
        eval "$(sed -n '/^deb_id()/,/^}/p' "${H_HERE}/capture-base.sh")"
        deb_id "${deb}"
    done
}
item_update() {
    upd_manifest > "${H_OUT}/manifest.txt"
    h_vm "sudo rm -rf /srv/upd && sudo install -d -o ${ISOTEST_USER} /srv/upd"
    local deb; for deb in "${H_UPD_DEBS}"/*.deb; do h_vm "cat > /srv/upd/$(basename "${deb}")" < "${deb}"; done
    h_vm "cd /srv/upd && apt-ftparchive packages . > Packages && echo 'deb [trusted=yes] file:/srv/upd ./' | sudo tee /etc/apt/sources.list.d/h-upd.list >/dev/null && sudo apt-get update -q && apt list --upgradable 2>/dev/null | tail -n +2" > "${H_OUT}/upgradable.txt" 2>&1
    grep -q "${OWN}-base" "${H_OUT}/upgradable.txt" && h_res PASS "the set is offered as an update ($(grep -c . "${H_OUT}/upgradable.txt") lines, upgradable.txt)" || { h_res FAIL-test "the set is not offered (upgradable.txt)"; return; }
    h_vm "grep ^VERSION= /etc/os-release; dpkg-query -W ${OWN}-base ${OWN}-shell" > "${H_OUT}/before.txt" 2>&1
    h_settings_open "kcm_${OWN}_updates"; sleep 6
    h_press "Check Now" >/dev/null 2>&1 || true
    local _; for _ in $(seq 40); do h_find "Restart and Update" --role button >/dev/null 2>&1 && break; h_find "Restart and Update" >/dev/null 2>&1 && break; sleep 4; done
    h_shot updates-page; dump --app settings > "${H_OUT}/updates-page.txt"
    click_or_test "Restart and Update" || return
    sleep 3; h_shot updates-confirm; dump > "${H_OUT}/updates-confirm.txt"
    h_find "Restart and Update" --last >/dev/null 2>&1 && { h_press "Restart and Update" --last >/dev/null 2>&1 || click_or_test "Restart and Update" --last; }
    # The guest goes down, installs while offline, starts again.
    for _ in $(seq 60); do h_vm true >/dev/null 2>&1 || break; sleep 5; done
    "${H_DEVVM}" frames "${H_OUT}/offline-update-frames" 20 3 >/dev/null 2>&1 &
    sleep 60
    for _ in $(seq 180); do h_vm true 2>/dev/null && break; sleep 5; done
    h_wait_session 200 || { h_shot no-session-after-update; h_res FAIL-product "no session after the update's restart (no-session-after-update.png)"; return; }
    sleep 20; h_helpers
    h_vm "grep ^VERSION= /etc/os-release; cat /var/lib/${OWN}/update-result; dpkg-query -W -f='\${Package}\t\${Version}\t\${Status}\n'" > "${H_OUT}/after.txt" 2>&1
    h_vm "zgrep -h ' status installed ${OWN}-' /var/log/dpkg.log* | sort" > "${H_OUT}/dpkg-installed.txt" 2>&1
    local pkg ver bad=0
    h_vm "cat /proc/cmdline; loginctl show-session \$(loginctl list-sessions --no-legend | awk '\$3==\"${ISOTEST_USER}\" {print \$1; exit}') -p Type; sudo journalctl -b -1 -o cat --no-pager | grep -a -i -E 'offline-update|boot-ok|boot_pending' | tail -n 15; apt-cache policy xdg-desktop-portal" > "${H_OUT}/after-boot.txt" 2>&1
    grep -qw nomodeset "${H_OUT}/after-boot.txt" && h_res FAIL-product "the start after the update is Safe Graphics (nomodeset; after-boot.txt, whatsnew-first-login.png)" || h_res PASS "the start after the update is a normal one (after-boot.txt)"
    awk -F'\t' 'NR==FNR{want[$1]=$2;next} ($1 in want){seen[$1]=1; if ($2!=want[$1] || $3!="install ok installed") print $1" got "$2" want "want[$1]} END{for(p in want) if(!(p in seen)) print p" missing"}' "${H_OUT}/manifest.txt" "${H_OUT}/after.txt" > "${H_OUT}/version-mismatch.txt"
    [[ -s "${H_OUT}/version-mismatch.txt" ]] && bad=1
    (( ! bad )) && h_res PASS "every package of the set installed at its version through the updater ($(grep -c . "${H_OUT}/manifest.txt") packages)" || h_res FAIL-product "packages not at the set's version after the update (version-mismatch.txt)"
    for pkg in base shell; do
        ver="$(awk -F'\t' -v p="${OWN}-${pkg}" '$1==p{print $2}' "${H_OUT}/manifest.txt")"
        grep -q "status installed ${OWN}-${pkg}:[a-z0-9]* ${ver}$" "${H_OUT}/dpkg-installed.txt" && echo "install log: ${OWN}-${pkg} ${ver} installed (dpkg.log)" >> "${H_OUT}/result.txt" || h_res FAIL-test "dpkg.log has no ${OWN}-${pkg} ${ver}"
    done
    grep -q '^Result=installed' "${H_OUT}/after.txt" && h_res PASS "update result: installed ($(grep -m1 ^VERSION= "${H_OUT}/after.txt"))" || h_res FAIL-product "update result is not 'installed' (after.txt)"
    if [[ "${H_UPD_SECOND_START:-0}" == 1 ]]; then
        # What's new at the first normal start (the start right after the
        # update is the Safe Graphics one): a clean restart once the start
        # is marked good, then the same check.
        local w=0; while (( w < 200 )) && h_vm "sudo grub-editenv /boot/efi/EFI/${OWN}/grubenv list 2>/dev/null | grep -qx boot_pending=1"; do sleep 5; w=$((w + 5)); done
        h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
        sleep 25; for _ in $(seq 90); do h_vm true 2>/dev/null && break; sleep 5; done
        h_wait_session 200 || { h_res FAIL-test "no session after the clean restart"; return; }
        sleep 15; h_helpers
        h_vm "cat /proc/cmdline; loginctl show-session \$(loginctl list-sessions --no-legend | awk '\$3==\"${ISOTEST_USER}\" {print \$1; exit}') -p Type" > "${H_OUT}/second-start.txt" 2>&1
        grep -qw nomodeset "${H_OUT}/second-start.txt" && h_res FAIL-product "the second start after the update is Safe Graphics too (second-start.txt)" || h_res PASS "the second start after the update is normal (second-start.txt)"
    fi
    # What's new: once, at the first login after the update.
    local wn=0
    for _ in $(seq 30); do h_ui windows 2>/dev/null | grep -q "\"cls\": \"${OWN}-welcome\"" && { wn=1; break; }; sleep 2; done
    h_shot whatsnew-first-login; dump --app welcome > "${H_OUT}/whatsnew.txt"
    (( wn )) && h_res PASS "What's new shown at the first login after the update (whatsnew-first-login.png)" || h_res FAIL-product "What's new not shown after the update (whatsnew-first-login.png)"
    h_key esc; sleep 3
    h_session "systemctl --user restart ${OWN}-shell.service"; sleep 25
    h_ui windows 2>/dev/null | grep -q "\"cls\": \"${OWN}-welcome\"" && h_res FAIL-product "What's new back after a shell restart" || h_res PASS "What's new not shown again after a shell restart"
    # The login screen and the lock screen on the updated disk.
    h_vm "sync; sudo systemctl poweroff" >/dev/null 2>&1 || true
    for _ in $(seq 40); do h_vm true >/dev/null 2>&1 || break; sleep 2; done
    sleep 8; h_qmp quit >/dev/null 2>&1 || true; sleep 2; "${H_DEVVM}" stop >/dev/null 2>&1 || true
    wrapped sddm-login "${H_WORK}/login/result.txt" env L_DIR="${H_WORK}" "${REPO_ROOT}/tests/vm/test-sddm-login.sh"
}

# ---- Welcome never reopens; a new user sees it once --------------------------
welcome_open() { h_ui windows 2>/dev/null | grep -q "\"cls\": \"${OWN}-welcome\""; }
item_welcome() {
    local i
    for i in 1 2 3; do
        h_session "systemctl --user restart ${OWN}-shell.service"; sleep 30
        h_shot "after-shell-restart-${i}"
        welcome_open && h_res FAIL-product "Welcome open after shell restart ${i} (after-shell-restart-${i}.png)" || h_res PASS "Welcome not open after shell restart ${i}"
    done
    # A new user: Welcome once at the first login, not after Skip and a restart.
    local pw; pw="nu$(head -c 5 /dev/urandom | od -An -tx1 | tr -d ' \n')"
    h_vm "sudo useradd -m -s /bin/bash newbie && echo 'newbie:${pw}' | sudo chpasswd && sudo install -d -o newbie -g newbie /home/newbie/.config/environment.d && printf 'QT_LINUX_ACCESSIBILITY_ALWAYS_ON=1\n' | sudo tee /home/newbie/.config/environment.d/90-a11y.conf >/dev/null && sudo chown newbie: /home/newbie/.config/environment.d/90-a11y.conf"
    h_vm "sudo sed -i -E 's/^User=.*/User=newbie/' /etc/sddm.conf; grep -E '^User=' /etc/sddm.conf"
    nb() { h_vm "uid=\$(id -u newbie); sudo -u newbie env XDG_RUNTIME_DIR=/run/user/\$uid WAYLAND_DISPLAY=wayland-0 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$uid/bus $*"; }
    local round
    for round in first second; do
        h_vm "sudo systemctl reboot" >/dev/null 2>&1 || true
        sleep 25; local _; for _ in $(seq 90); do h_vm true 2>/dev/null && break; sleep 5; done
        for _ in $(seq 60); do h_vm "pgrep -u newbie -f '^/usr/bin/${OWN}-shell'" >/dev/null 2>&1 && break; sleep 3; done
        sleep 30
        nb "python3 -I ${H_UI}/ui.py windows" > "${H_OUT}/newbie-${round}-windows.json" 2>&1
        h_shot "newbie-${round}-login"
        if [[ "${round}" == first ]]; then
            grep -q "\"cls\": \"${OWN}-welcome\"" "${H_OUT}/newbie-${round}-windows.json" && h_res PASS "new user: Welcome at the first login (newbie-first-login.png)" || h_res FAIL-product "new user: no Welcome at the first login (newbie-first-login.png)"
            nb "python3 -I ${H_UI}/ui.py press 'Skip and Use Defaults' --wait 10" >> "${H_LOG}" 2>&1 || h_res FAIL-test "could not press Skip and Use Defaults for the new user"
            sleep 5
        else
            grep -q "\"cls\": \"${OWN}-welcome\"" "${H_OUT}/newbie-${round}-windows.json" && h_res FAIL-product "new user: Welcome again at the second login (newbie-second-login.png)" || h_res PASS "new user: no Welcome at the second login"
        fi
    done
    h_vm "sudo sed -i -E 's/^User=.*/User=${ISOTEST_USER}/' /etc/sddm.conf"
}

# ---- Settings comes to the front for a page asked again -----------------------
settings_front() { # tag page-word
    sleep 4
    h_ui windows > "${H_OUT}/$1-windows.json" 2>/dev/null
    python3 -I -c '
import json, sys
ws = json.load(open(sys.argv[3]))
act = [w for w in ws if w.get("active")]
s = [w for w in ws if w.get("cls") == sys.argv[1]]
ok = bool(act) and act[0].get("cls") == sys.argv[1] and sys.argv[2].lower() in act[0].get("caption", "").lower()
print("active: %s | settings windows: %d" % (act[0].get("caption") if act else None, len(s)))
sys.exit(0 if ok else 1)' "${OWN}-settings" "$2" "${H_OUT}/$1-windows.json"
}
item_settingsfront() {
    local scheme r
    for scheme in dark light; do
        h_theme "${scheme}"
        # 1. asked again from the command line while Files covers it
        h_settings_open "kcm_${OWN}_users"; sleep 3
        h_session "systemd-run --user --quiet --collect --unit=h-cover-${scheme} dolphin --new-window /home/${ISOTEST_USER}"; sleep 8
        h_session "systemd-run --user --quiet --collect --unit=h-again-${scheme} ${OWN}-settings kcm_${OWN}_storage"
        r="$(settings_front "${scheme}-again" Storage)" && h_res PASS "${scheme}: a second launch for Storage brings Settings to the front on Storage (${r})" || h_res FAIL-product "${scheme}: second launch: ${r} (${scheme}-again-windows.json)"
        h_shot "${scheme}-again"
        # 2. from the dock's update button (a notification's place)
        if h_find "Security Update" --app shell --role button >/dev/null 2>&1; then
            h_session "systemd-run --user --quiet --collect --unit=h-cover2-${scheme} dolphin --new-window /home/${ISOTEST_USER}"; sleep 6
            click_or_test "Security Update" --app shell --role button && {
                r="$(settings_front "${scheme}-notification" Update)" && h_res PASS "${scheme}: the Security Update button brings Settings to the front on Software Update (${r})" || h_res FAIL-product "${scheme}: Security Update button: ${r}"
                h_shot "${scheme}-notification"; }
        fi
        # 3. Welcome > Accounts > Open Accounts
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-welcome( |\$)'; systemd-run --user --quiet --collect --unit=h-welcome-${scheme} ${OWN}-welcome"; sleep 8
        # Forward to the Accounts step (its heading), whatever comes before it.
        local k; for k in $(seq 15); do dump --app welcome | grep -q -P '^(heading|label)\tAccounts\t' && break; h_press Continue --app welcome >/dev/null 2>&1 || break; sleep 2; done
        h_shot "${scheme}-welcome-accounts"; dump --app welcome > "${H_OUT}/${scheme}-welcome-accounts.txt"
        grep -q -P '\tOpen Accounts\t' "${H_OUT}/${scheme}-welcome-accounts.txt" || echo "NOTE ${scheme}: the Accounts step shows no Open Accounts button: $(grep -o -P '\t[^\t]*Settings > Accounts[^\t]*' "${H_OUT}/${scheme}-welcome-accounts.txt" | head -n1 | head -c 160)" >> "${H_OUT}/result.txt"
        if click_or_test "Open Accounts" --app welcome; then
            r="$(settings_front "${scheme}-welcome" Accounts)" && h_res PASS "${scheme}: Welcome's Open Accounts brings Settings to the front on Accounts (${r})" || h_res FAIL-product "${scheme}: Open Accounts: ${r} (${scheme}-welcome-windows.json)"
            h_shot "${scheme}-welcome-settings"
        fi
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?${OWN}-welcome( |\$)'; true"
        # 4. Spotlight search for a page
        h_session "systemd-run --user --quiet --collect --unit=h-cover3-${scheme} dolphin --new-window /home/${ISOTEST_USER}"; sleep 6
        h_key alt-spc; sleep 2; h_type bluetooth; sleep 3; h_shot "${scheme}-search"; h_key ret
        r="$(settings_front "${scheme}-search" Bluetooth)" && h_res PASS "${scheme}: Spotlight's Bluetooth result brings Settings to the front on Bluetooth (${r})" || h_res FAIL-product "${scheme}: search: ${r} (${scheme}-search.png)"
        h_shot "${scheme}-search-settings"
        h_settings_stop; h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; true"
    done
}

# ---- `<id>-shell --version` leaves no core dump --------------------------------
item_shellversion() {
    local before after
    before="$(h_vm "coredumpctl list --no-pager --no-legend 2>/dev/null | grep -c . || true")"
    h_session "${OWN}-shell --version; echo exit=\$?" > "${H_OUT}/version.txt" 2>&1
    h_vm "${OWN}-shell --version; echo exit=\$?" >> "${H_OUT}/version.txt" 2>&1
    sleep 5
    after="$(h_vm "coredumpctl list --no-pager --no-legend 2>/dev/null | grep -c . || true")"
    h_vm "coredumpctl list --no-pager 2>/dev/null | tail -n 5" > "${H_OUT}/coredumps.txt" 2>&1
    grep -q 'exit=0' "${H_OUT}/version.txt" && h_res PASS "${OWN}-shell --version answers ($(head -n1 "${H_OUT}/version.txt"))" || h_res FAIL-product "${OWN}-shell --version failed (version.txt)"
    [[ "${before}" == "${after}" ]] && h_res PASS "no core dump from ${OWN}-shell --version (in the session and over SSH without one; coredumps.txt)" || h_res FAIL-product "a core dump after ${OWN}-shell --version (coredumps.txt)"
}

# ---- Trash drop target: the desktop's Trash and the dock's ------------------
item_trashdrop() {
    h_session "kwriteconfig6 --file ${OWN}rc --group Desktop --key ShowTrash --notify true"
    h_vm "rm -rf ~/Desktop/* ~/tdrag; mkdir -p ~/tdrag ~/Desktop/Into; echo a > ~/tdrag/to-desk-trash.txt; echo b > ~/tdrag/to-dock-trash.txt; echo c > ~/Desktop/icon-to-trash.txt; echo d > ~/tdrag/to-folder.txt"
    sleep 6; h_shot desktop; dump --app shell | grep -P '^list item\t' > "${H_OUT}/desktop-icons.txt"
    h_session "systemd-run --user --quiet --collect --unit=h-tdrag dolphin --new-window /home/${ISOTEST_USER}/tdrag"; sleep 10
    local t src
    trash_has() { h_vm "test -e ~/.local/share/Trash/files/$1 && grep -q '^Path=.*$1' ~/.local/share/Trash/info/$1.trashinfo"; }
    # Files -> the desktop's Trash
    if t="$(h_find Trash --app shell --role 'list item' --wait 10)"; then
        src="$(h_find to-desk-trash.txt --app dolphin --wait 10)" && {
            # shellcheck disable=SC2046
            H_DRAG_SHOT=desk-trash-hover h_drag $(h_center "${src}") $(h_center "${t}"); sleep 4
            trash_has to-desk-trash.txt && h_res PASS "Files -> the desktop's Trash: in the Trash with its original path (desk-trash-hover.png)" || h_res FAIL-product "Files -> the desktop's Trash: not in the Trash (desk-trash-hover.png)"
            h_key ctrl-z; sleep 4
            h_vm "test -e ~/tdrag/to-desk-trash.txt" && h_res PASS "Ctrl+Z put it back" || h_res FAIL-product "Ctrl+Z did not put it back"
        }
        # a desktop icon -> the desktop's Trash
        src="$(h_find icon-to-trash.txt --app shell --wait 10)" && {
            # shellcheck disable=SC2046
            H_DRAG_SHOT=icon-trash-hover h_drag $(h_center "${src}") $(h_center "${t}"); sleep 4
            trash_has icon-to-trash.txt && h_res PASS "desktop icon -> the desktop's Trash: in the Trash (icon-trash-hover.png)" || h_res FAIL-product "desktop icon -> the desktop's Trash: not in the Trash (icon-trash-hover.png)"
        }
    else
        h_res FAIL-product "no Trash icon on the desktop with ShowTrash on (desktop.png, desktop-icons.txt)"
    fi
    # Files -> the dock's Trash
    src="$(h_find to-dock-trash.txt --app dolphin --wait 10)" && {
        # shellcheck disable=SC2046
        H_DRAG_SHOT=dock-trash-hover h_drag $(h_center "${src}") $(h_center "$(h_find Trash --app shell --role button)"); sleep 4
        trash_has to-dock-trash.txt && h_res PASS "Files -> the dock's Trash: in the Trash (dock-trash-hover.png)" || h_res FAIL-product "Files -> the dock's Trash: not in the Trash (dock-trash-hover.png)"
    }
    # Files -> a desktop folder (the target highlights, the icons stay)
    src="$(h_find to-folder.txt --app dolphin --wait 10)" && {
        # shellcheck disable=SC2046
        H_DRAG_SHOT=folder-hover h_drag $(h_center "${src}") $(h_center "$(h_find Into --app shell)"); sleep 4
        h_vm "test -e ~/Desktop/Into/to-folder.txt" && h_res PASS "Files -> a desktop folder: moved into it (folder-hover.png)" || h_res FAIL-product "Files -> a desktop folder: not there (folder-hover.png)"
    }
    h_shot after
}

# ---- every shell panel opens and closes, light and dark ----------------------
# open: picture changes and a panel appears; close (Escape): the picture is
# back to the desktop's (within a small margin) and the panel is gone.
panel_cycle() { # theme name open-command...
    local theme="$1" name="$2"; shift 2
    local tag="${theme}-${name// /-}"
    h_pointer 960 600 >/dev/null 2>&1 || true; sleep 1
    h_still "${H_WORK}/base.png"
    local wins0; wins0="$(h_ui windows 2>/dev/null | python3 -I -c 'import json,sys;print(len(json.load(sys.stdin)))')"
    "$@" >/dev/null 2>&1
    sleep 2.5
    h_still "${H_OUT}/${tag}-open.png"; dump --app shell > "${H_OUT}/${tag}-open.txt"
    local wins1; wins1="$(h_ui windows 2>/dev/null | python3 -I -c 'import json,sys;print(len(json.load(sys.stdin)))')"
    if h_pixels_differ "${H_WORK}/base.png" "${H_OUT}/${tag}-open.png" 3000; then
        h_res PASS "${theme}: ${name} opens (${tag}-open.png; surfaces ${wins0} -> ${wins1})"
    else
        h_res FAIL-product "${theme}: ${name} did not open: the picture did not change (${tag}-open.png)"; return
    fi
    h_key esc; sleep 2
    h_pointer 960 600 >/dev/null 2>&1 || true; sleep 1
    h_still "${H_OUT}/${tag}-closed.png"
    if h_pixels_differ "${H_WORK}/base.png" "${H_OUT}/${tag}-closed.png" 3000; then
        h_res FAIL-product "${theme}: ${name} still on screen after Escape (${tag}-closed.png)"
    else
        h_res PASS "${theme}: ${name} closes with Escape"
    fi
}
item_shellpanels() {
    local theme
    for theme in dark light; do
        h_theme "${theme}"; h_key esc; sleep 2
        panel_cycle "${theme}" Spotlight h_key alt-spc
        panel_cycle "${theme}" Launcher h_click Applications --app shell --role button
        panel_cycle "${theme}" "Control Center" h_click "Control Center" --app shell --role button
        panel_cycle "${theme}" Clipboard h_click Clipboard --app shell --role button
        local date; date="$(dump --app shell | awk -F'\t' '$1=="button" && $2 ~ /^(Mon|Tue|Wed|Thu|Fri|Sat|Sun) / {print $2; exit}' | awk '{print $1" "$2" "$3}')"
        panel_cycle "${theme}" "Calendar and notification history" h_click "${date}" --app shell --role button --contains
        local menu; menu="$(dump --app shell | awk -F'\t' '$1=="button" && $2 ~ /OS menu$/ {print $2; exit}')"
        panel_cycle "${theme}" "App menu" h_click "${menu}" --app shell --role button
        panel_cycle "${theme}" "Island (expanded)" h_session "busctl --user call org.kde.kglobalaccel /component/${OWN}_shell org.kde.kglobalaccel.Component invokeShortcut s toggle_activity_island"
        # A notification: the banner shows, then it is in the history.
        h_session "notify-send -a 'Harness' 'Hello from the harness' 'body text'"; sleep 2
        h_shot "${theme}-banner"; dump --app shell > "${H_OUT}/${theme}-banner.txt"
        grep -q 'Hello from the harness' "${H_OUT}/${theme}-banner.txt" && h_res PASS "${theme}: a notification banner shows (${theme}-banner.png)" || h_res FAIL-product "${theme}: no notification banner (${theme}-banner.png)"
        sleep 8
        h_click "${date}" --app shell --role button --contains >/dev/null 2>&1; sleep 2
        h_shot "${theme}-history"; dump --app shell > "${H_OUT}/${theme}-history.txt"
        grep -q 'Hello from the harness' "${H_OUT}/${theme}-history.txt" && h_res PASS "${theme}: the notification is in the history (${theme}-history.png)" || h_res FAIL-product "${theme}: the notification is not in the history (${theme}-history.png)"
        h_key esc; sleep 1
    done
}

# ---- the dock: Security Update entry, previews, minimize and restore ---------
item_dock() {
    local theme r
    for theme in dark light; do
        h_theme "${theme}"
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?(dolphin|${OWN}-settings)( |\$)'; true"; sleep 2
        h_session "systemd-run --user --quiet --collect --unit=h-dock-${theme} dolphin --new-window /home/${ISOTEST_USER}"; sleep 8
        if h_find "Security Update" --app shell --role button >/dev/null 2>&1; then
            click_or_test "Security Update" --app shell --role button && {
                r="$(settings_front "${theme}-security-update" Update)" && h_res PASS "${theme}: the dock's Security Update entry opens Software Update in front (${r})" || h_res FAIL-product "${theme}: Security Update entry: ${r} (${theme}-security-update-windows.json)"
                h_shot "${theme}-security-update"; }
        else
            h_res FAIL-test "${theme}: no Security Update entry in the dock on this system"
        fi
        h_settings_stop
        # preview on hover
        local f x y w hh; f="$(h_find Files --app shell --role button)" && read -r x y w hh <<<"${f}"
        h_pointer 960 500 >/dev/null 2>&1; sleep 1; h_still "${H_WORK}/nohover.png"
        h_pointer $((x + w / 2)) $((y + hh / 2)) >/dev/null 2>&1; sleep 2.5
        h_still "${H_OUT}/${theme}-preview.png"; dump --app shell > "${H_OUT}/${theme}-preview.txt"
        h_pixels_differ "${H_WORK}/nohover.png" "${H_OUT}/${theme}-preview.png" 8000 && h_res PASS "${theme}: hovering Files in the dock shows its window preview (${theme}-preview.png)" || h_res FAIL-product "${theme}: no preview on hover (${theme}-preview.png)"
        # minimize, then restore from the dock
        h_ui windows > /dev/null 2>&1
        h_session "printf '%s' 'for (const w of workspace.windowList()) { if (w.resourceClass == \"org.kde.dolphin\") w.minimized = true; }' > /tmp/h-min.js; i=\$(busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting loadScript ss /tmp/h-min.js hmin | awk '{print \$2}'); busctl --user call org.kde.KWin /Scripting/Script\$i org.kde.kwin.Script run; sleep 1; busctl --user call org.kde.KWin /Scripting org.kde.kwin.Scripting unloadScript s hmin" >/dev/null 2>&1
        sleep 2; h_ui windows > "${H_OUT}/${theme}-minimized.json"
        win_is() { python3 -I -c 'import json,sys
w=[x for x in json.load(open(sys.argv[1])) if x.get("cls")=="org.kde.dolphin"]
sys.exit(0 if w and eval(sys.argv[2], {}, {"w": w[0]}) else 1)' "$@"; }
        win_is "${H_OUT}/${theme}-minimized.json" 'w["minimized"]' || h_res FAIL-test "${theme}: Files could not be minimized for the check"
        h_shot "${theme}-minimized"
        click_or_test Files --app shell --role button && {
            sleep 2; h_ui windows > "${H_OUT}/${theme}-restored.json"; h_shot "${theme}-restored"
            win_is "${H_OUT}/${theme}-restored.json" 'w["active"] and not w["minimized"]' && h_res PASS "${theme}: a click on Files in the dock restores the minimized window, active" || h_res FAIL-product "${theme}: the dock click did not restore Files (${theme}-restored.json)"; }
        h_session "pkill -u ${ISOTEST_USER} -f '^(/usr/bin/)?dolphin( |\$)'; true"
    done
}
