---
title: Tile and snap windows
category: getting-started
keywords: [tiling, snapping, windows, halves, quarters, thirds, automatic tiling, keyboard]
settings_page: kcm_{id}_dock
related: [panorama.md, shortcut-schemes.md, external-displays.md]
---

# Tile and snap windows

Two windows side by side fill a screen better than one. Selvara places them for you: drag a window to an edge and it takes half the screen.

## Snap with the pointer

1. Drag a window by its title bar to the left or right edge of the screen.
2. Let go when a shaded preview shows the half you want: the window fills it.
3. Drag a window to a corner to take a quarter of the screen.
4. Drag a window back to the middle, or to the top edge, to make it full size again.

## Snap from the window menu

1. Hover the zoom button of the window, the green one.
2. Choose a half, a quarter or a third of the screen from the menu that appears.
3. Watch the preview before you let go: it shows exactly where the window will sit.

## Automatic tiling, if you want it

1. Open Settings, then Dock & Launcher, or use the Control Center tile, and turn on automatic tiling.
2. Every new window takes its place in a grid and never overlaps another.
3. Move a window to swap it with its neighbour; drag its edge to make it larger or smaller.
4. Turn it off again whenever you want windows to float as usual.

## With the keyboard

1. Use the window shortcuts to move the focused window to the left or right half, to a corner, or to full screen.
2. Use the focus shortcuts to jump between tiled windows without the mouse.
3. The exact key combinations follow your scheme: Super with the Linux shortcuts, Cmd with the macOS ones. They are all listed in Settings, then Keyboard Shortcuts.

{{screenshot: tiling-shortcuts}}

## If something goes wrong

If a window will not snap, or it lands on the wrong display, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_shortcuts
expect "Panorama"
screenshot tiling-shortcuts
```
