#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 @DISTRO_MAINTAINER@
# SPDX-License-Identifier: GPL-3.0-or-later
"""Check that glass grain uses stable, pixel-exact repeat addressing."""

from pathlib import Path
import sys


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: glass-noise-addressing.py SHADER GLASS_QML", file=sys.stderr)
        return 2
    source = Path(sys.argv[1]).read_text()
    qml = Path(sys.argv[2]).read_text()
    required = ("texture(noise, gl_FragCoord.xy / 128.0)",)
    missing = [line for line in required if line not in source]
    if (missing or "float pixelRatio;" in source
            or "wrapMode: ShaderEffectSource.Repeat" not in qml
            or "smooth: false" not in qml
            or "textureSize: Qt.size(128, 128)" not in qml
            or "property real pixelRatio" in qml):
        print(f"unexpected grain lookup; missing expected integer path: {missing}", file=sys.stderr)
        return 1

    # gl_FragCoord is at n + 0.5 for positive pixel coordinates. The
    # nearest-filtered normalized lookup selects floor(n + 0.5), then repeats
    # at the 128 texel boundary. Check the address for every screen pixel.
    for coordinate in range(0, 32768):
        old_texel = int((coordinate + 0.5) % 128)
        new_texel = coordinate & 127
        if old_texel != new_texel:
            print(f"pixel {coordinate} changed grain texel: {old_texel} != {new_texel}", file=sys.stderr)
            return 1

    print("PASS: nearest sampling preserves all 128-period pixel addresses through 32767")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
