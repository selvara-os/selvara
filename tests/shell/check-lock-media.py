#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""The lock screen reads the current player: only Mpris2Model has it."""

import sys
from pathlib import Path

text = (Path(__file__).resolve().parents[2] / "packages/distro-artwork/lockscreen/contents/lockscreen/MediaControls.qml").read_text()
if "model.currentPlayer" in text and "Mpris.Mpris2Model {" not in text:
    print("model.currentPlayer needs Mpris.Mpris2Model")
    sys.exit(1)
print("lock screen media: ok")
