---
title: Light, dark, Glass and animations
category: personalisation
keywords: [appearance, light, dark, accent color, glass, blur, transparency, animations]
settings_page: kcm_{id}_appearance
related: [shortcut-schemes.md, widgets.md, power-profiles.md]
---

# Light, dark, Glass and animations

The look of Selvara is a few settings that apply to every app at once, with no restart.

{{screenshot: appearance-page}}

## Light or dark

1. Open Settings, then Appearance.
2. Choose Light or Dark under "Light or dark", or click the light and dark tile in the Control Center.
3. Every window, menu and panel changes at once, including the apps that are already open.
4. Choose Automatic if you want the system to follow the hour of the day.

## Your color

1. Pick an accent color on the same page: it colors buttons, sliders, the selected item and the Dock dots.
2. Look at the selected ring around the color: it stays visible on every color, in light and in dark.

## Glass

1. Read the Glass section: it controls how much of the background shows through panels, the Dock and the menus.
2. Move the tint slider to go from clear to tinted: clear looks lighter, tinted keeps text easier to read on a busy wallpaper.
3. Turn on Reduce transparency if you prefer solid surfaces; text becomes even easier to read, and the computer has less work to do.
4. Glass never depends on how fast the computer is: it is on because you want it, and stays as you set it.

## Animations

1. Find the animations setting on the same page.
2. **Full** is the default on every computer: all the movement, the bounce of the Dock, the opening and closing of windows.
3. **Reduced** shortens animations and removes the bounce, for a calmer desktop.
4. **Minimal** turns animations off.
5. Selvara never lowers this by itself, not even on an old computer; the only exception is Energy Saving, which you choose yourself. See [Power profiles and battery](power-profiles.md).

## The rest of the look

1. Open Settings, then Wallpaper, to choose a picture or a folder of pictures that change by themselves.
2. Open Settings, then Pointer Style, to pick the pointer.
3. Open Settings, then Top Bar, to decide what the bar shows.

## If something goes wrong

If text is hard to read, or the desktop stutters, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_appearance
expect "Light or dark"
screenshot appearance-page
```
