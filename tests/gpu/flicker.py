#!/usr/bin/env python3
"""Looks for flicker in a recording: single frames that differ from both
neighbours while the neighbours agree with each other (A, B, A), in any
small area of the picture, and frames that are mostly black. Prints the suspects with their time.

Usage: flicker.py VIDEO [THRESHOLD]
"""
import subprocess
import sys

W, H = 192, 108


def frames(path):
    cmd = ["ffmpeg", "-v", "error", "-i", path, "-vf", f"scale={W}:{H}",
           "-pix_fmt", "gray", "-f", "rawvideo", "-"]
    data = subprocess.run(cmd, check=True, capture_output=True).stdout
    size = W * H
    return [data[i:i + size] for i in range(0, len(data) - size + 1, size)]


BLOCK = 12


def diff(a, b):
    """Largest mean difference over the BLOCK x BLOCK tiles of two frames,
    so flicker of a small area (a panel, an icon) is not averaged away."""
    worst = 0.0
    for by in range(0, H, BLOCK):
        for bx in range(0, W, BLOCK):
            total = 0
            for y in range(by, by + BLOCK):
                row = y * W
                ra = a[row + bx:row + bx + BLOCK]
                rb = b[row + bx:row + bx + BLOCK]
                total += sum(abs(p - q) for p, q in zip(ra, rb))
            worst = max(worst, total / (BLOCK * BLOCK))
    return worst


def main():
    path = sys.argv[1]
    threshold = float(sys.argv[2]) if len(sys.argv) > 2 else 10.0
    fps = float(subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-show_entries",
         "stream=r_frame_rate", "-of", "csv=p=0", path],
        check=True, capture_output=True, text=True).stdout.strip().split("/")[0])
    fs = frames(path)
    suspects = 0
    black = 0
    for i in range(1, len(fs) - 1):
        mean = sum(fs[i]) / len(fs[i])
        if mean < 2 and sum(fs[i - 1]) / len(fs[i - 1]) > 8:
            black += 1
            print(f"{i / fps:7.3f}s frame {i}: black frame")
        d_prev = diff(fs[i], fs[i - 1])
        d_next = diff(fs[i], fs[i + 1])
        d_skip = diff(fs[i - 1], fs[i + 1])
        if d_prev > threshold and d_next > threshold and d_skip < min(d_prev, d_next) * 0.25:
            suspects += 1
            print(f"{i / fps:7.3f}s frame {i}: differs from both neighbours "
                  f"({d_prev:.1f}, {d_next:.1f}) which agree ({d_skip:.1f})")
    print(f"{len(fs)} frames, {suspects} flicker suspects, {black} black frames")
    return 1 if suspects or black else 0


if __name__ == "__main__":
    sys.exit(main())
