---
title: Graphics and hardware drivers
category: system
keywords: [drivers, graphics card, nvidia, intel, amd, firmware, rollback, performance]
settings_page: kcm_{id}_drivers
related: [updates.md, rings.md, troubleshooting.md]
---

# Graphics and hardware drivers

A driver is the part of the system that talks to a piece of hardware. Selvara chooses a working one by itself, and offers a different one only when it adds something you need.

{{screenshot: drivers-page}}

## See what is in use

1. Open Settings, then System Drivers.
2. Read the row of each graphics card: the name of the card and the driver in use.
3. "Built into the system" means the driver that came with Selvara and needs nothing from you.
4. Read below each card whether a newer tested driver is available, and what it brings.

## Install a driver

1. Press Install on the driver you want.
2. Read the window: what the driver is, why it may help, how much it downloads and under which licence it comes.
3. Confirm, then type your password.
4. Selvara saves a Ring of the system first, so you can come back; see [Rings: go back in time](rings.md).
5. Wait for the bar to finish, then restart when asked.
6. If the screen is worse afterwards, open the page again and press Go back to the previous drivers.

## Device software

1. Scroll to the device software section, called firmware, for parts such as a fingerprint reader, a docking station or a network card.
2. It is off by default because it checks an outside service; turn it on only if you want those updates.
3. Read the list, then press Install on the one you want. It is the same one-click path as above, with a Ring first.

## Driver updates and the tested versions

1. Driver updates arrive through Software Update as a Quick Fix, only after the version has been tested on Selvara.
2. Selvara checks for them once a day with the other updates, and never installs one by itself.
3. On a laptop with two graphics cards, the desktop uses the one that saves energy and the other one starts for games and heavy apps; choose that per app in Settings, then Graphics.

## If something goes wrong

If the screen stays black after a driver change, or the computer starts in Compatibility Mode, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_drivers
expect "Driver in use"
screenshot drivers-page
```
