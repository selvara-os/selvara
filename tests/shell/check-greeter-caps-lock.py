#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
"""Keep the shared Caps Lock notice connected to each screen's real API."""

from pathlib import Path
import sys

root = Path(__file__).resolve().parents[2]
artwork = root / "packages/distro-artwork"
prompt = (artwork / "greeter/UserPrompt.qml").read_text()
login = (artwork / "sddm/Main.qml").read_text()
lock = (artwork / "lockscreen/contents/lockscreen/LockScreen.qml").read_text()
strings = (artwork / "greeter/translations.js").read_text()
control = (artwork / "debian/control").read_text()

checks = {
    "shared prompt exposes an accessible status label":
        "Accessible.name: prompt.capsLockText" in prompt,
    "shared prompt follows reduced motion":
        "enabled: Tokens.motion.enabled" in prompt and "Tokens.motion.fast" in prompt,
    "SDDM reads its documented keyboard state":
        "capsLockOn: keyboard.capsLock" in login,
    "lock screen reads Plasma's Caps Lock state":
        "import org.kde.plasma.private.keyboardindicator as KeyboardIndicator" in lock
        and "key: Qt.Key_CapsLock" in lock
        and "capsLockOn: capsLockState.locked" in lock,
    "screen text is translated in Italian and the other greeter locales":
        strings.count('"Caps Lock is on"') == 4
        and '"Bloc Maiusc attivo"' in login
        and '"Bloc Maiusc attivo"' in lock,
    "artwork declares the QML provider package":
        "plasma-workspace" in next(line for line in control.splitlines() if line.startswith("Depends:")),
}

failed = [name for name, passed in checks.items() if not passed]
for name, passed in checks.items():
    print(f'{"PASS" if passed else "FAIL"}: {name}')
if failed:
    sys.exit(1)
