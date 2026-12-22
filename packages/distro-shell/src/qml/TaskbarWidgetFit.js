// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later

// How the taskbar's widgets fit in the room the applications and the status
// items leave: whole, then compact from the last one, then moved into the
// overflow from the last one. Plain numbers in and out, along the bar.
//
// items: [{ full, compact }], lengths; room: what is free; gap: between two
// items; more: the length of the overflow's button; comfort: the part of the
// room left empty as long as a compact widget is enough for it.
// Returns one of "full", "compact" or "overflow" for each item.
.pragma library

function used(items, modes, gap, more) {
    let length = 0;
    let shown = 0;
    let hidden = false;
    for (let i = 0; i < items.length; ++i) {
        if (modes[i] === "overflow") {
            hidden = true;
            continue;
        }
        length += items[i][modes[i]];
        ++shown;
    }
    if (hidden) {
        length += more;
        ++shown;
    }
    return length + gap * Math.max(0, shown - 1);
}

function fit(items, room, gap, more, comfort = 0) {
    const modes = items.map(() => "full");
    for (const smaller of ["compact", "overflow"]) {
        const most = smaller === "compact" ? room - comfort : room;
        for (let i = items.length - 1; i >= 0 && used(items, modes, gap, more) > most; --i)
            modes[i] = smaller;
    }
    return modes;
}
