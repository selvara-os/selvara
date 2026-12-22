---
title: Power profiles and battery
category: system
keywords: [power, battery, energy saving, performance, balanced, charge limit, health]
settings_page: kcm_powerdevilprofilesconfig
related: [appearance.md, control-center.md, external-displays.md]
---

# Power profiles and battery

One setting decides how much the computer holds back to save energy and how much it gives for speed. You choose it; Selvara never changes it behind your back.

{{screenshot: power-profiles}}

## Choose a profile

1. Open Settings, then Power, or use the Control Center tile.
2. Pick one:
   - **Energy Saving**: the screen dims sooner, the processor holds back, the animations get shorter and Glass turns off, because you asked for it.
   - **Balanced**: the default. Full speed when you need it, quiet when you do not.
   - **Performance**: the processor, the graphics card and the screen refresh rate go to their maximum. It uses more battery; on battery the page says so.
3. Close the window: the change applies at once, without a restart.
4. The profile you pick stays after a restart. Nothing switches it on its own when the battery runs low; you get a notification instead.

## Read the battery

1. Click the battery symbol in the top bar to see how much is left and how long it will last at the current pace.
2. Open Settings, then Battery, to read Battery health: how much of its original capacity the battery still holds.
3. Read the list of what used the most energy today, with the share of each app.
4. Turn on the charge limit if you keep the computer plugged in all day; the battery then stops at the level you choose and lasts longer.

{{screenshot: battery-page}}

## Small things that help

1. Turn the brightness down in the Control Center; the screen is usually the largest drain.
2. Close apps you are not using, or let the desktop show you which ones are heavy in Settings, then Battery.
3. Turn off Bluetooth and Wi-Fi when you are not using them.
4. Use Energy Saving on a plane or in a lesson, and Performance only while gaming or rendering.

## If something goes wrong

If the computer becomes slow for no reason, or the battery drains very fast, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_powerdevilprofilesconfig
wait 4
screenshot power-profiles
open kcm_{id}_battery
expect "Battery health"
screenshot battery-page
```
