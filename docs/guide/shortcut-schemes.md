---
title: Linux or macOS shortcuts
category: personalisation
keywords: [shortcuts, keyboard, macos, linux, command key, super key, copy paste, switch]
settings_page: kcm_{id}_shortcuts
related: [spotlight.md, window-tiling.md, appearance.md]
---

# Linux or macOS shortcuts

The same key combination can mean different things on different systems. Selvara lets you pick the set your fingers already know.

{{screenshot: shortcuts-page}}

## Choose a scheme

1. Open Settings, then Keyboard Shortcuts.
2. Choose **Linux** if you come from Windows or Linux: Ctrl for copy, paste, save and the other app commands; Super for the system, such as Spotlight, Panorama and tiling.
3. Choose **macOS** if you come from a Mac: the key next to the space bar acts as Command, so the thumb reaches copy, paste, save, quit and Spotlight exactly where it used to be.
4. Close the window: the change applies at once, and it stays after a restart.

## What changes with macOS

1. Copy, paste, cut, undo, save, close, quit and new tab all move under the key next to the space bar.
2. Spotlight answers to Cmd+Space instead of Meta+Space.
3. The Super key keeps its system actions, so nothing is lost.
4. A few combinations cannot be the same as on a Mac because the keyboard is not one; the page lists the ones that behave differently, such as the window switcher and jumping to the start or the end of a line.
5. Windows close, minimize and zoom on the left with the macOS scheme and on the right with the Linux one; you can also choose the side on its own.

## Look up any shortcut

1. Stay on the page and scroll the list: every action has its keys beside it.
2. Use the search field at the top to find an action by name.
3. Click a shortcut and press the keys you want to give it a new one.
4. Press the button beside it to go back to the standard keys.
5. The system refuses a combination that another action already uses, and tells you which one.

## If something goes wrong

If a key combination does nothing, or two actions answer to the same keys, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_shortcuts
expect "Linux"
screenshot shortcuts-page
```
