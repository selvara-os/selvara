/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

.pragma library

// Places windows side by side without overlap in an area, keeping their
// proportions and, as far as rows allow, their order on the screen: the
// windows are split into rows from the top of the screen down, each row
// ordered from left to right. Every count of rows is tried and the one
// that shows the windows largest wins. Windows are never enlarged.
//
// windows: [{ key, x, y, width, height }] in screen coordinates.
// Returns { key: { x, y, width, height } } in area coordinates.
function arrange(windows, areaWidth, areaHeight, gap) {
    const result = {};
    const count = windows.length;
    if (count === 0 || areaWidth <= 0 || areaHeight <= 0) {
        return result;
    }

    const byTop = windows.slice().sort((a, b) => (a.y + a.height / 2) - (b.y + b.height / 2));
    let best = null;

    for (let rows = 1; rows <= count; ++rows) {
        const split = [];
        let start = 0;
        for (let r = 0; r < rows; ++r) {
            const size = Math.floor(count / rows) + (r < count % rows ? 1 : 0);
            split.push(byTop.slice(start, start + size).sort((a, b) => (a.x + a.width / 2) - (b.x + b.width / 2)));
            start += size;
        }

        let scale = 1;
        let heights = 0;
        for (const row of split) {
            const widths = row.reduce((sum, w) => sum + Math.max(1, w.width), 0);
            scale = Math.min(scale, (areaWidth - gap * (row.length - 1)) / widths);
            heights += row.reduce((tallest, w) => Math.max(tallest, Math.max(1, w.height)), 0);
        }
        scale = Math.min(scale, (areaHeight - gap * (rows - 1)) / heights);
        if (scale <= 0) {
            continue;
        }
        if (best === null || scale > best.scale + 1e-6) {
            best = { scale: scale, split: split };
        }
    }
    if (best === null) {
        return result;
    }

    const scale = best.scale;
    const rowHeights = best.split.map(row => row.reduce((tallest, w) => Math.max(tallest, w.height * scale), 0));
    const total = rowHeights.reduce((sum, h) => sum + h, 0) + gap * (best.split.length - 1);
    let top = (areaHeight - total) / 2;

    best.split.forEach((row, r) => {
        const width = row.reduce((sum, w) => sum + w.width * scale, 0) + gap * (row.length - 1);
        let left = (areaWidth - width) / 2;
        for (const w of row) {
            const cellWidth = w.width * scale;
            const cellHeight = w.height * scale;
            result[w.key] = {
                x: Math.round(left),
                y: Math.round(top + (rowHeights[r] - cellHeight) / 2),
                width: Math.round(cellWidth),
                height: Math.round(cellHeight),
            };
            left += cellWidth + gap;
        }
        top += rowHeights[r] + gap;
    });
    return result;
}
