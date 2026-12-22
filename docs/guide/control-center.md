---
title: Control Center
category: getting-started
keywords: [control center, wi-fi, bluetooth, volume, brightness, focus, night light, low power]
settings_page: kcm_{id}_topbar
related: [top-bar.md, wifi.md, bluetooth.md, power-profiles.md]
---

# Control Center

The Control Center is the panel of switches you reach from the top right of the screen. Most changes you make in a day start here.

## Open it

1. Click the Control Center button at the right end of the top bar. It is the one with two switches.
2. Click anywhere outside the panel, or press Escape, to close it.

## What is inside

1. Wi-Fi and Bluetooth: click a tile to turn it on or off; click the arrow on the tile to choose a network or a device.
2. Airplane mode turns every radio off at once.
3. The brightness and the volume sliders set the screen and the speakers.
4. The light and dark tile changes the whole look of the system at once.
5. Focus stops notifications from interrupting you and can let chosen people through.
6. Low Power and the power profile tile decide between saving the battery and full speed; see [Power profiles and battery](power-profiles.md).
7. Night Light warms the colors in the evening.
8. Screen recording and Drop appear here when you need them.

## Put it in your order

1. Scroll to the bottom of the panel and open its edit mode.
2. Drag the tiles you use most to the top.
3. Remove the tiles you never touch.
4. Pin a tile to the top bar when you want it one click away.

{{screenshot: control-center-topbar-settings}}

## Good to know

1. Every tile does the same as the page in Settings it belongs to, so you can use either.
2. The sliders answer the arrow keys: click one and press the arrows for small steps.
3. Turning Wi-Fi or Bluetooth off from here is the same as turning it off in Settings, and it stays off after a restart.

## If something goes wrong

If a tile does nothing, or the panel does not open, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The panel opens with a click on the Control Center button in the bar, and
# the harness needs that step before the panel itself can be captured.
open kcm_{id}_topbar
expect "Show in the Top Bar"
screenshot control-center-topbar-settings
```
