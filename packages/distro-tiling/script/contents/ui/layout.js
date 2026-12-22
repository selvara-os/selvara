/*
    SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
    SPDX-License-Identifier: GPL-3.0-or-later
*/

// The tiling layout, without KWin: a binary tree per screen and desktop.
// A leaf holds one window (by key); a split divides its rectangle side by
// side (horizontal) or one above the other, at ratio. A new window splits
// the tile it opens from along its longer side, the way Hyprland's
// dwindle layout does. Everything here is plain JavaScript, so the tests
// in autotests/tst_layout.qml run it outside KWin.

.pragma library

const minRatio = 0.15;
const maxRatio = 0.85;

function createTree() {
    return { root: null };
}

function leaf(key, parent) {
    return { key: key, parent: parent };
}

function isLeaf(node) {
    return node !== null && node.key !== undefined;
}

function leaves(tree) {
    const out = [];
    const walk = node => {
        if (node === null) {
            return;
        }
        if (isLeaf(node)) {
            out.push(node);
        } else {
            walk(node.first);
            walk(node.second);
        }
    };
    walk(tree.root);
    return out;
}

function keys(tree) {
    return leaves(tree).map(node => node.key);
}

function findLeaf(tree, key) {
    return leaves(tree).find(node => node.key === key) || null;
}

function contains(tree, key) {
    return findLeaf(tree, key) !== null;
}

// The rectangle of every node, from the area the tree fills and the gap
// between tiles and around them.
// mins (optional, key -> {width, height}) are the smallest sizes windows
// accept: a split moves away from its ratio to honour them when both
// sides can be satisfied, without changing the stored ratio.
function nodeRects(tree, area, gap, mins) {
    const rects = new Map();
    const firstLengthOf = (node, total, along) => {
        let length = Math.round(total * node.ratio);
        if (mins !== undefined) {
            const low = minSize(node.first, mins, gap)[along];
            const high = total - minSize(node.second, mins, gap)[along];
            if (low <= high) {
                length = Math.min(high, Math.max(low, length));
            }
        }
        return length;
    };
    const place = (node, r) => {
        if (node === null) {
            return;
        }
        rects.set(node, r);
        if (isLeaf(node)) {
            return;
        }
        if (node.horizontal) {
            const firstWidth = firstLengthOf(node, r.width - gap, "width");
            place(node.first, { x: r.x, y: r.y, width: firstWidth, height: r.height });
            place(node.second, { x: r.x + firstWidth + gap, y: r.y, width: r.width - gap - firstWidth, height: r.height });
        } else {
            const firstHeight = firstLengthOf(node, r.height - gap, "height");
            place(node.first, { x: r.x, y: r.y, width: r.width, height: firstHeight });
            place(node.second, { x: r.x, y: r.y + firstHeight + gap, width: r.width, height: r.height - gap - firstHeight });
        }
    };
    place(tree.root, {
        x: Math.round(area.x + gap),
        y: Math.round(area.y + gap),
        width: Math.round(area.width - 2 * gap),
        height: Math.round(area.height - 2 * gap),
    });
    return rects;
}

// The smallest size a subtree can take with the windows' minimum sizes.
function minSize(node, mins, gap) {
    if (node === null) {
        return { width: 0, height: 0 };
    }
    if (isLeaf(node)) {
        const m = mins.get(node.key);
        return m === undefined ? { width: 0, height: 0 } : { width: m.width, height: m.height };
    }
    const a = minSize(node.first, mins, gap);
    const b = minSize(node.second, mins, gap);
    return node.horizontal
        ? { width: a.width + gap + b.width, height: Math.max(a.height, b.height) }
        : { width: Math.max(a.width, b.width), height: a.height + gap + b.height };
}

// Whether every window of the tree can have its minimum size in area.
function fits(tree, area, gap, mins) {
    const need = minSize(tree.root, mins, gap);
    const spare = isLeaf(tree.root) ? 0 : 2 * gap;
    return need.width <= area.width - spare && need.height <= area.height - spare;
}

// The rectangle of each window: key -> {x, y, width, height}. One window
// alone fills the area without gaps (smart gaps). options.outer is the
// gap to the screen edges (gap when absent), options.mins the minimum
// sizes, options.monocle gives every window the whole area.
function windowRects(tree, area, gap, options) {
    const o = options || {};
    const outer = o.outer === undefined ? gap : o.outer;
    const out = new Map();
    if (tree.root !== null && (o.monocle || isLeaf(tree.root))) {
        const edge = isLeaf(tree.root) ? 0 : outer;
        leaves(tree).forEach(node => out.set(node.key, {
            x: Math.round(area.x + edge),
            y: Math.round(area.y + edge),
            width: Math.round(area.width - 2 * edge),
            height: Math.round(area.height - 2 * edge),
        }));
        return out;
    }
    const inner = { x: area.x + outer - gap, y: area.y + outer - gap, width: area.width - 2 * (outer - gap), height: area.height - 2 * (outer - gap) };
    nodeRects(tree, inner, gap, o.mins).forEach((rect, node) => {
        if (isLeaf(node)) {
            out.set(node.key, rect);
        }
    });
    return out;
}

// Turns the split that holds key from side by side to stacked, or back.
function toggleSplit(tree, key) {
    const node = findLeaf(tree, key);
    if (node === null || node.parent === null) {
        return false;
    }
    node.parent.horizontal = !node.parent.horizontal;
    return true;
}

// The key after (step 1) or before (step -1) key, around the tree.
function cycle(tree, key, step) {
    const all = keys(tree);
    const i = all.indexOf(key);
    if (i < 0 || all.length < 2) {
        return null;
    }
    return all[(i + step + all.length) % all.length];
}

function replaceChild(tree, parent, oldChild, newChild) {
    newChild.parent = parent;
    if (parent === null) {
        tree.root = newChild;
    } else if (parent.first === oldChild) {
        parent.first = newChild;
    } else {
        parent.second = newChild;
    }
}

// Adds key next to the window target (the last tile when target is not in
// the tree), splitting that tile along its longer side; the new window
// takes the right or lower half.
function insert(tree, key, target, area, gap) {
    if (contains(tree, key)) {
        return;
    }
    if (tree.root === null) {
        tree.root = leaf(key, null);
        return;
    }
    let at = target !== undefined && target !== null ? findLeaf(tree, target) : null;
    if (at === null) {
        const all = leaves(tree);
        at = all[all.length - 1];
    }
    const rect = nodeRects(tree, area, gap).get(at);
    const split = {
        horizontal: rect === undefined || rect.width >= rect.height,
        ratio: 0.5,
        first: null,
        second: null,
        parent: at.parent,
    };
    replaceChild(tree, at.parent, at, split);
    split.first = at;
    at.parent = split;
    split.second = leaf(key, split);
}

// Takes key out; its sibling takes the place of their split.
function remove(tree, key) {
    const node = findLeaf(tree, key);
    if (node === null) {
        return false;
    }
    const parent = node.parent;
    if (parent === null) {
        tree.root = null;
        return true;
    }
    const sibling = parent.first === node ? parent.second : parent.first;
    replaceChild(tree, parent.parent, parent, sibling);
    return true;
}

// Puts key along one whole side of the screen ("left", "right", "up",
// "down"), the other windows sharing the rest.
function tileSide(tree, key, side) {
    remove(tree, key);
    const own = leaf(key, null);
    if (tree.root === null) {
        tree.root = own;
        return;
    }
    const rest = tree.root;
    const split = {
        horizontal: side === "left" || side === "right",
        ratio: 0.5,
        first: null,
        second: null,
        parent: null,
    };
    const ownFirst = side === "left" || side === "up";
    split.first = ownFirst ? own : rest;
    split.second = ownFirst ? rest : own;
    own.parent = split;
    rest.parent = split;
    tree.root = split;
}

// Swaps two windows, in one tree or in two.
function swap(treeA, keyA, treeB, keyB) {
    const a = findLeaf(treeA, keyA);
    const b = findLeaf(treeB, keyB);
    if (a === null || b === null) {
        return false;
    }
    a.key = keyB;
    b.key = keyA;
    return true;
}

function clampRatio(ratio) {
    return Math.min(maxRatio, Math.max(minRatio, ratio));
}

function ancestorSplit(node, horizontal) {
    let child = node;
    let parent = node.parent;
    while (parent !== null) {
        if (parent.horizontal === horizontal) {
            return { split: parent, inFirst: parent.first === child };
        }
        child = parent;
        parent = parent.parent;
    }
    return null;
}

// Makes the tile of key wider, narrower, taller or shorter by step (a
// part of the split it belongs to), moving the edge it shares with its
// neighbour. Returns false when nothing can move.
function resize(tree, key, how, step) {
    const node = findLeaf(tree, key);
    if (node === null) {
        return false;
    }
    const horizontal = how === "wider" || how === "narrower";
    const found = ancestorSplit(node, horizontal);
    if (found === null) {
        return false;
    }
    const grow = how === "wider" || how === "taller";
    const delta = (grow === found.inFirst) ? step : -step;
    const ratio = clampRatio(found.split.ratio + delta);
    if (ratio === found.split.ratio) {
        return false;
    }
    found.split.ratio = ratio;
    return true;
}

// After the user resized a tiled window with the pointer: moves the edges
// it shares with its neighbours to where the window now ends.
function resizeTo(tree, key, rect, area, gap) {
    const node = findLeaf(tree, key);
    if (node === null) {
        return false;
    }
    const rects = nodeRects(tree, area, gap);
    let changed = false;
    for (const horizontal of [true, false]) {
        const found = ancestorSplit(node, horizontal);
        if (found === null) {
            continue;
        }
        const r = rects.get(found.split);
        const length = (horizontal ? r.width : r.height) - gap;
        if (length <= 0) {
            continue;
        }
        let firstLength;
        if (found.inFirst) {
            firstLength = horizontal ? rect.x + rect.width - r.x : rect.y + rect.height - r.y;
        } else {
            firstLength = horizontal ? rect.x - gap - r.x : rect.y - gap - r.y;
        }
        const ratio = clampRatio(firstLength / length);
        if (Math.abs(ratio - found.split.ratio) > 0.001) {
            found.split.ratio = ratio;
            changed = true;
        }
    }
    return changed;
}

// The rectangle nearest to rects.get(from) in a direction ("left",
// "right", "up", "down") among rects (key -> rect, from any screen), or
// null. A candidate must lie on that side and overlap on the other axis;
// without overlap the nearest one on that side is taken.
function neighbour(rects, from, direction) {
    const r = rects.get(from);
    if (r === undefined) {
        return null;
    }
    const cx = r.x + r.width / 2;
    const cy = r.y + r.height / 2;
    let best = null;
    let bestScore = Infinity;
    rects.forEach((c, key) => {
        if (key === from) {
            return;
        }
        let distance;
        let overlap;
        switch (direction) {
        case "left":
            distance = r.x - (c.x + c.width);
            overlap = Math.min(r.y + r.height, c.y + c.height) - Math.max(r.y, c.y);
            break;
        case "right":
            distance = c.x - (r.x + r.width);
            overlap = Math.min(r.y + r.height, c.y + c.height) - Math.max(r.y, c.y);
            break;
        case "up":
            distance = r.y - (c.y + c.height);
            overlap = Math.min(r.x + r.width, c.x + c.width) - Math.max(r.x, c.x);
            break;
        default:
            distance = c.y - (r.y + r.height);
            overlap = Math.min(r.x + r.width, c.x + c.width) - Math.max(r.x, c.x);
            break;
        }
        // Tiles touch or stand a gap apart; a small negative distance is
        // still the next one along.
        if (distance < -r.width / 4 && (direction === "left" || direction === "right")) {
            return;
        }
        if (distance < -r.height / 4 && (direction === "up" || direction === "down")) {
            return;
        }
        const ccx = c.x + c.width / 2;
        const ccy = c.y + c.height / 2;
        const along = direction === "left" ? cx - ccx : direction === "right" ? ccx - cx : direction === "up" ? cy - ccy : ccy - cy;
        if (along <= 0) {
            return;
        }
        const across = direction === "left" || direction === "right" ? Math.abs(ccy - cy) : Math.abs(ccx - cx);
        // Overlapping candidates first, then the nearest centre.
        const score = (overlap > 0 ? 0 : 1e6) + Math.max(0, distance) * 4 + across;
        if (score < bestScore) {
            bestScore = score;
            best = key;
        }
    });
    return best;
}

// The key whose rectangle holds the point, or null.
function keyAt(rects, x, y, except) {
    let found = null;
    rects.forEach((c, key) => {
        if (key !== except && x >= c.x && x < c.x + c.width && y >= c.y && y < c.y + c.height) {
            found = key;
        }
    });
    return found;
}
