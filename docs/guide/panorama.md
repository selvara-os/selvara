---
title: Panorama: every window and desktop
category: getting-started
keywords: [panorama, overview, windows, desktops, mission control, find window]
settings_page: kcm_kwin_virtualdesktops
related: [window-tiling.md, desktop.md, top-bar.md]
---

# Panorama: every window and desktop

Panorama pulls every open window into one view, so you never have to hunt for one behind another. It also shows your desktops side by side.

{{screenshot: panorama-shortcut}}

## Open and use it

1. Press Meta+W, or swipe up with three or four fingers on the touchpad.
2. Look at the windows drawn at their real size, and at the row of desktops above them.
3. Click the window you want: the view closes and that window comes to the front.
4. Or press the arrow keys to move between windows and Enter to open one.
5. Press Escape to close Panorama without changing anything.

## Move a window to another desktop

1. Open Panorama.
2. Drag the window onto the desktop you want at the top of the view.
3. Drop it there: the window moves to that desktop and Panorama stays open until you close it.

## Work with desktops

1. Swipe left or right with three or four fingers to move to the next desktop; the windows slide with your fingers.
2. Or use the desktop shortcuts listed in Settings, then Keyboard Shortcuts.
3. Open Settings, then Desktops, to add a desktop, remove one or give it a name.
4. Keep the windows of one job on one desktop: Panorama then shows them together.

## See the desktop alone

1. Press the Show Desktop shortcut, or use the hot corner if you turned one on.
2. Click an empty part of the desktop to bring all the windows back, or open an app from the Dock: the windows return and the app opens with them.

## Good to know

1. Panorama shows the windows of the desktop you are on; move to another desktop to see the others.
2. A window that is minimized appears in the view too, and comes back when you click it.
3. Pressing Escape leaves everything as it was, including the window that was in front.

## If something goes wrong

If Panorama shows nothing, or a window cannot be found at all, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# Panorama opens from the keyboard, and the harness needs that step before
# the overview itself can be captured.
open kcm_{id}_shortcuts
expect "Panorama"
screenshot panorama-shortcut
```
