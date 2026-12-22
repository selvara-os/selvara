---
title: The Top Bar
category: getting-started
keywords: [top bar, menu bar, clock, battery, icons, sound, menu of the app]
settings_page: kcm_{id}_topbar
related: [control-center.md, island.md, spotlight.md]
---

# The Top Bar

The bar across the top of the screen has two jobs: it shows the menus of the app in use and it keeps the state of the computer in sight.

{{screenshot: top-bar-on-screen}}

## The left side

1. Click the name of the app to open its menus. A menu can also be opened with the keyboard from the app itself.
2. Watch the name change as you click from one app to another: the bar always names the app whose window is in front.

## The right side

1. Click the clock to see the notifications you missed; click one to open the app it came from.
2. Click the speaker to set the volume and the sound output.
3. Click Wi-Fi or Bluetooth to pick a network or a device without opening Settings.
4. Click the battery to see how much is left and how long it will last.
5. Click the Control Center button to reach the switches, the brightness and more.
6. Use the clipboard button to reach the last things you copied.

## Choose what the bar shows

1. Open Settings, then Top Bar.
2. Turn items on or off: Wi-Fi, Bluetooth, battery percentage, clipboard, processor load, memory use, temperature.
3. Choose whether the bar and the Dock show on every display or only on the one with the window in front.
4. Decide where the app menus appear: in the top bar or in the window of the app.
5. Turn the Activity Island on or off, and choose whether it is always in sight.

{{screenshot: top-bar-settings}}

## Good to know

1. The clock shows the date when you click it, and the notifications you missed above it.
2. An app can hide the bar for a full-screen video; move the pointer to the top edge and it comes back.
3. The items you turn on here also appear in the Control Center, so the two always agree.

## If something goes wrong

If the bar disappears, or an item does nothing, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
wait 3
screenshot top-bar-on-screen
open kcm_{id}_topbar
expect "Show in the Top Bar"
screenshot top-bar-settings
```
