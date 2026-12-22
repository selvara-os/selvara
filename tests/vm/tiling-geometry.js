// SPDX-FileCopyrightText: 2026 Davide
// SPDX-License-Identifier: GPL-3.0-or-later
// Loaded by tests/vm/test-tiling.sh: one JSON line in KWin's journal with
// the terminal windows, the active one and the free area of every screen.
const out = {step: "@STEP@", windows: [], areas: []};
for (const w of workspace.windowList()) {
    if (w.resourceClass !== "Alacritty" || w.deleted) {
        continue;
    }
    const g = w.frameGeometry;
    out.windows.push({id: String(w.internalId), caption: w.caption, x: g.x, y: g.y, width: g.width, height: g.height,
                      active: w.active, output: w.output.name});
}
for (const s of workspace.screens) {
    const a = workspace.clientArea(KWin.MaximizeArea, s, workspace.currentDesktop);
    out.areas.push({output: s.name, x: a.x, y: a.y, width: a.width, height: a.height});
}
console.warn("TILINGTEST " + JSON.stringify(out));
