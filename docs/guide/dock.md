---
title: The Dock
category: getting-started
keywords: [dock, icons, apps, magnification, trash, downloads, badges, volume]
settings_page: kcm_{id}_dock
related: [desktop.md, island.md, window-tiling.md]
---

# The Dock

The Dock is the row of icons at the bottom of the screen. It opens apps, shows which ones are running and holds the files you use most.

{{screenshot: dock-on-screen}}

## Open and follow apps

1. Click an icon to open the app. A dot under the icon stays there while the app is open.
2. Hover an icon to see the name of the app above the Dock and a small preview of its windows.
3. Right-click an icon to see every window of that app, to keep it in the Dock or to quit it.
4. Look at the badge on an icon: a number means the app has something for you, such as waiting messages.

## Change what is in the Dock

1. Open the grid of all apps from the first icon on the left.
2. Drag an app from the grid onto the Dock and drop it where you want it.
3. Drag an icon up and out of the Dock to remove it from the Dock only; the app stays on the computer.
4. Drag a folder, such as Downloads, onto the right part of the Dock to keep it there.
5. Drag a file onto an icon to open that file with that app.

## Sound, from the Dock

1. Scroll up or down over an icon: only that app gets louder or quieter, and a small bar shows the level above the icon.
2. Click the icon with the middle button to mute that app and click again to unmute it.
3. A small dark badge on an icon means the app is playing sound; it freezes when the app pauses.

## Make the Dock fit you

1. Open Settings, then Dock & Launcher.
2. Turn on "Automatically hide and show the Dock" to keep the screen free; the Dock returns when the pointer reaches the bottom edge.
3. Choose the size, the magnification and the place of the Dock: bottom, left or right.
4. Choose how close, minimize and zoom look in the window buttons, and what a double-click on a title bar does.

{{screenshot: dock-settings}}

## If something goes wrong

If an icon does nothing, or the Dock does not appear, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
wait 3
screenshot dock-on-screen
open kcm_{id}_dock
expect "Dock look"
screenshot dock-settings
```
