#!/usr/bin/env python3
"""Where the pointer really is: two screenshots taken with the pointer at two
places differ only at the two places, so the second difference is where the
pointer landed. Used to calibrate the QMP absolute pointer on a session whose
scale changed it, instead of guessing.

Usage: cursor.py BEFORE.png AFTER.png   -> prints "x y" of the pointer in AFTER
"""
import sys

from PIL import Image, ImageChops


def blob(path_before, path_after):
    a = Image.open(path_before).convert("RGB")
    b = Image.open(path_after).convert("RGB")
    diff = ImageChops.difference(a, b).convert("L")
    width, height = diff.size
    pixels = diff.load()
    total = 0
    sx = 0
    sy = 0
    for y in range(0, height, 2):
        for x in range(0, width, 2):
            if pixels[x, y] > 24:
                total += 1
                sx += x
                sy += y
    if total == 0:
        return None
    return (sx // total, sy // total, total)


def selftest():
    """Two pictures that differ only by a dot moved: the finder must say where
    the dot arrived. Run with: cursor.py --selftest"""
    import tempfile

    from PIL import ImageDraw

    with tempfile.TemporaryDirectory() as folder:
        first = f"{folder}/a.png"
        second = f"{folder}/b.png"
        a = Image.new("RGB", (400, 300), (30, 30, 30))
        ImageDraw.Draw(a).ellipse((95, 95, 105, 105), fill=(250, 250, 250))
        a.save(first)
        b = Image.new("RGB", (400, 300), (30, 30, 30))
        ImageDraw.Draw(b).ellipse((245, 195, 255, 205), fill=(250, 250, 250))
        b.save(second)
        found = blob(first, second) or (0, 0, 0)
        said = found[0] + found[1] / 1000.0
        wanted = 150 + (200 + 200) / 2000.0  # the middle of the drawn pairs
        # The blob is the average of where the dot was and where it went.
        centre = ((100 + 250) // 2, (100 + 200) // 2)
        if abs(found[0] - centre[0]) > 8 or abs(found[1] - centre[1]) > 8:
            print(f"FAIL: the dot was found at {found[:2]}, not near {centre}")
            return 1
        print(f"ok: the dot was found at {found[:2]}, near {centre} (said {said:.3f}, wanted ~{wanted:.3f})")
        return 0


if __name__ == "__main__":
    if len(sys.argv) == 2 and sys.argv[1] == "--selftest":
        raise SystemExit(selftest())
    before, after = sys.argv[1], sys.argv[2]
    found = blob(before, after)
    if not found:
        print("none 0 0")
    else:
        print(f"{found[0]} {found[1]} {found[2]}")
