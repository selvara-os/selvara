// SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
// SPDX-License-Identifier: GPL-3.0-or-later
//
// Tests of the tiling layout (script/contents/ui/layout.js) in the same
// JavaScript engine KWin runs it in:
//   QT_FORCE_STDERR_LOGGING=1 QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml autotests/tst_layout.qml
// It prints PASS or FAIL per test and exits with 1 on any failure.

import QtQml

import "../script/contents/ui/layout.js" as L

QtObject {
    function run() {
        const assert = {
            ok: (value, message) => {
                if (!value) {
                    throw new Error(message || "expected true");
                }
            },
            strictEqual: (a, b) => {
                if (a !== b) {
                    throw new Error("expected " + JSON.stringify(b) + ", got " + JSON.stringify(a));
                }
            },
            deepStrictEqual: (a, b) => {
                if (JSON.stringify(a) !== JSON.stringify(b)) {
                    throw new Error("expected " + JSON.stringify(b) + ", got " + JSON.stringify(a));
                }
            },
        };
        const merge = (a, b) => {
            const out = new Map(a);
            b.forEach((value, key) => out.set(key, value));
            return out;
        };
        const area = { x: 0, y: 40, width: 1920, height: 1000 };
        const gap = 8;
        let failures = 0;

        function test(name, body) {
            try {
                body();
                console.log("PASS " + name);
            } catch (error) {
                failures += 1;
                console.log("FAIL " + name + ": " + error.message);
            }
        }

        function noOverlap(rects) {
            const list = Array.from(rects.values());
            for (let i = 0; i < list.length; ++i) {
                for (let j = i + 1; j < list.length; ++j) {
                    const a = list[i];
                    const b = list[j];
                    const overlapX = Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x);
                    const overlapY = Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y);
                    assert.ok(overlapX <= 0 || overlapY <= 0, "tiles overlap: " + JSON.stringify(a) + " " + JSON.stringify(b));
                }
            }
        }

        function inside(rects) {
            rects.forEach(r => {
                assert.ok(r.x >= area.x + gap && r.y >= area.y + gap, "tile outside the area: " + JSON.stringify(r));
                assert.ok(r.x + r.width <= area.x + area.width - gap && r.y + r.height <= area.y + area.height - gap, "tile outside the area: " + JSON.stringify(r));
            });
        }

        test("one window alone fills the area, no gaps", () => {
            const tree = L.createTree();
            L.insert(tree, "a", null, area, gap);
            assert.deepStrictEqual(L.windowRects(tree, area, gap).get("a"), area);
        });

        test("two windows side by side with one gap between", () => {
            const tree = L.createTree();
            L.insert(tree, "a", null, area, gap);
            L.insert(tree, "b", "a", area, gap);
            const rects = L.windowRects(tree, area, gap);
            const a = rects.get("a");
            const b = rects.get("b");
            assert.strictEqual(a.y, b.y);
            assert.strictEqual(b.x - (a.x + a.width), gap);
            assert.strictEqual(a.width + b.width + gap, 1904);
        });

        test("four windows: dwindle, no overlap, inside the area", () => {
            const tree = L.createTree();
            ["a", "b", "c", "d"].forEach((key, i, all) => L.insert(tree, key, i > 0 ? all[i - 1] : null, area, gap));
            const rects = L.windowRects(tree, area, gap);
            assert.strictEqual(rects.size, 4);
            noOverlap(rects);
            inside(rects);
            // b opened from a splits side by side, c from b splits b one above
            // the other.
            assert.ok(rects.get("c").y > rects.get("b").y);
            assert.strictEqual(rects.get("c").x, rects.get("b").x);
        });

        test("removing a window gives its place to the sibling", () => {
            const tree = L.createTree();
            ["a", "b", "c"].forEach((key, i, all) => L.insert(tree, key, i > 0 ? all[i - 1] : null, area, gap));
            L.remove(tree, "c");
            const rects = L.windowRects(tree, area, gap);
            assert.strictEqual(rects.get("b").height, 984);
            L.remove(tree, "a");
            assert.deepStrictEqual(L.windowRects(tree, area, gap).get("b"), area);
            L.remove(tree, "b");
            assert.strictEqual(tree.root, null);
        });

        test("tile to a side takes the whole side", () => {
            const tree = L.createTree();
            ["a", "b", "c"].forEach((key, i, all) => L.insert(tree, key, i > 0 ? all[i - 1] : null, area, gap));
            L.tileSide(tree, "c", "left");
            let rects = L.windowRects(tree, area, gap);
            assert.strictEqual(rects.get("c").x, 8);
            assert.strictEqual(rects.get("c").height, 984);
            L.tileSide(tree, "a", "down");
            rects = L.windowRects(tree, area, gap);
            assert.strictEqual(rects.get("a").width, 1904);
            assert.strictEqual(rects.get("a").y + rects.get("a").height, 1032);
            noOverlap(rects);
            assert.deepStrictEqual(L.keys(tree).sort(), ["a", "b", "c"]);
        });

        test("focus neighbours by direction", () => {
            const tree = L.createTree();
            ["a", "b", "c", "d"].forEach((key, i, all) => L.insert(tree, key, i > 0 ? all[i - 1] : null, area, gap));
            const rects = L.windowRects(tree, area, gap);
            assert.strictEqual(L.neighbour(rects, "a", "right"), "b");
            assert.strictEqual(L.neighbour(rects, "b", "left"), "a");
            assert.strictEqual(L.neighbour(rects, "b", "down"), "c");
            assert.strictEqual(L.neighbour(rects, "c", "up"), "b");
            assert.strictEqual(L.neighbour(rects, "a", "left"), null);
        });

        test("neighbours across two screens", () => {
            const left = L.createTree();
            const right = L.createTree();
            const second = { x: 1920, y: 0, width: 1280, height: 1024 };
            L.insert(left, "a", null, area, gap);
            L.insert(left, "b", "a", area, gap);
            L.insert(right, "c", null, second, gap);
            const rects = merge(L.windowRects(left, area, gap), L.windowRects(right, second, gap));
            assert.strictEqual(L.neighbour(rects, "b", "right"), "c");
            assert.strictEqual(L.neighbour(rects, "c", "left"), "b");
            assert.ok(L.swap(left, "b", right, "c"));
            assert.deepStrictEqual(L.keys(left), ["a", "c"]);
            assert.deepStrictEqual(L.keys(right), ["b"]);
        });

        test("resize moves the shared edge and stays within limits", () => {
            const tree = L.createTree();
            L.insert(tree, "a", null, area, gap);
            L.insert(tree, "b", "a", area, gap);
            const before = L.windowRects(tree, area, gap).get("a").width;
            assert.ok(L.resize(tree, "a", "wider", 0.05));
            assert.ok(L.windowRects(tree, area, gap).get("a").width > before);
            assert.ok(L.resize(tree, "b", "wider", 0.05));
            assert.strictEqual(L.windowRects(tree, area, gap).get("a").width, before);
            for (let i = 0; i < 40; ++i) {
                L.resize(tree, "a", "narrower", 0.05);
            }
            assert.ok(L.windowRects(tree, area, gap).get("a").width >= Math.floor(0.15 * (1904 - gap)));
            assert.strictEqual(L.resize(tree, "a", "taller", 0.05), false);
        });

        test("resize with the pointer sets the ratio", () => {
            const tree = L.createTree();
            L.insert(tree, "a", null, area, gap);
            L.insert(tree, "b", "a", area, gap);
            const a = L.windowRects(tree, area, gap).get("a");
            L.resizeTo(tree, "a", { x: a.x, y: a.y, width: 1200, height: a.height }, area, gap);
            const after = L.windowRects(tree, area, gap);
            assert.ok(Math.abs(after.get("a").width - 1200) <= 1, "width " + after.get("a").width);
            noOverlap(after);
        });

        test("key at a point", () => {
            const tree = L.createTree();
            L.insert(tree, "a", null, area, gap);
            L.insert(tree, "b", "a", area, gap);
            const rects = L.windowRects(tree, area, gap);
            assert.strictEqual(L.keyAt(rects, 1500, 500, null), "b");
            assert.strictEqual(L.keyAt(rects, 1500, 500, "b"), null);
            assert.strictEqual(L.keyAt(rects, 100, 500, null), "a");
        });

        function pair() {
            const tree = L.createTree();
            L.insert(tree, "a", null, area, gap);
            L.insert(tree, "b", "a", area, gap);
            return tree;
        }

        test("the split turns", () => {
            const tree = pair();
            assert.ok(L.toggleSplit(tree, "a"));
            const rects = L.windowRects(tree, area, gap);
            assert.strictEqual(rects.get("a").width, 1904);
            assert.ok(rects.get("b").y > rects.get("a").y);
            noOverlap(rects);
        });

        test("outer gap apart from the inner one", () => {
            const rects = L.windowRects(pair(), area, gap, { outer: 20 });
            assert.strictEqual(rects.get("a").x, 20);
            assert.strictEqual(rects.get("b").x - rects.get("a").x - rects.get("a").width, gap);
            assert.strictEqual(rects.get("b").x + rects.get("b").width, 1900);
        });

        test("one at a time gives each the whole area", () => {
            const rects = L.windowRects(pair(), area, gap, { monocle: true });
            assert.deepStrictEqual(rects.get("a"), rects.get("b"));
            assert.strictEqual(rects.get("a").width, 1904);
            assert.strictEqual(L.cycle(pair(), "b", 1), "a");
            assert.strictEqual(L.cycle(pair(), "a", -1), "b");
        });

        test("smallest sizes move the split, without changing its ratio", () => {
            const tree = pair();
            const mins = new Map([["b", { width: 1400, height: 200 }]]);
            const rects = L.windowRects(tree, area, gap, { mins: mins });
            assert.strictEqual(rects.get("b").width, 1400);
            noOverlap(rects);
            assert.strictEqual(tree.root.ratio, 0.5);
            assert.ok(L.fits(tree, area, gap, mins));
            mins.set("a", { width: 700, height: 200 });
            assert.ok(!L.fits(tree, area, gap, mins));
        });

        test("rapid insert and remove keep a sound tree", () => {
            const tree = L.createTree();
            for (let i = 0; i < 200; ++i) {
                L.insert(tree, "w" + i, "w" + (i - 1), area, gap);
                if (i % 3 !== 0) {
                    L.remove(tree, "w" + Math.floor(i / 2));
                }
                if (L.keys(tree).length > 6) {
                    L.remove(tree, L.keys(tree)[0]);
                }
                noOverlap(L.windowRects(tree, area, gap));
            }
        });

        if (failures > 0) {
            console.log(failures + " failed");
            return 1;
        }
        console.log("all passed");
        return 0;
    }

    Component.onCompleted: Qt.exit(run())
}
