---
title: Your desktop at a glance
category: getting-started
keywords: [desktop, wallpaper, top bar, dock, windows, first steps, where to start]
settings_page: kcm_landingpage
related: [dock.md, top-bar.md, widgets.md, troubleshooting.md]
---

# Your desktop at a glance

Your desktop has three parts: the bar across the top, the row of icons at the bottom, and the windows in between. Everything you do starts from one of them.

{{screenshot: desktop-overview}}

## What is where

1. Look at the top left of the bar: it shows the name of the app in use and its menus.
2. Look at the top right: the clock, the sound, Wi-Fi, the battery and the Control Center live there.
3. Look at the middle of the bar: the Activity Island shows what is playing and what just happened.
4. Look at the bottom: the Dock holds your apps, the Downloads folder and the Trash.

## Open an app

1. Click its icon in the Dock. A small dot under the icon means the app is already open.
2. Or press Meta+Space, type the name of the app and press Enter. That is Spotlight.
3. Or click the first icon on the left of the Dock to open the grid of every app you have.

## Move between windows

1. Click a window to bring it to the front.
2. Press Alt+Tab to jump to the window you used before this one.
3. Press Meta+W to see every window and every desktop at once, then click the one you want. That is Panorama.

## Put your own things on the desktop

1. Drag a file from the Files app onto the desktop to keep a copy there.
2. Right-click an empty part of the desktop to change the wallpaper, add a widget or open a new window.
3. Drag a file onto an app icon in the Dock to open that file with that app.

## Make it yours

1. Open Settings, then Appearance, to choose light or dark and the accent color.
2. Open Settings, then Dock & Launcher, to move the Dock, hide it or change its size.
3. Open Settings, then Wallpaper, to put your own picture behind the windows.

{{screenshot: desktop-appearance-page}}

Nothing you change here needs a restart: the desktop follows at once.

## If something goes wrong

If the screen stays black, or a window does not answer, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
wait 3
screenshot desktop-overview
open kcm_{id}_appearance
expect "Light or dark"
screenshot desktop-appearance-page
```
