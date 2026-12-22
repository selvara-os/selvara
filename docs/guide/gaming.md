---
title: Games with Steam and Proton
category: gaming
keywords: [steam, proton, games, controller, gaming, windows games, performance]
settings_page: "{id}-store"
related: [drivers.md, power-profiles.md, install-app-file.md]
---

# Games with Steam and Proton

Steam runs here, and most Windows games run through Proton, the part of Steam that makes them work on Selvara.

{{screenshot: gaming-store}}

## Install Steam and sign in

1. Open the Store and search for Steam.
2. Press Install and wait for the bar; Steam appears in the grid of all apps.
3. Open Steam and sign in with your account, or create one.
4. Open Settings inside Steam, then Downloads, and choose a disk with enough free space; see [Storage and disks](storage.md) to find one.

## Turn on Proton for Windows games

1. In Steam, open Settings, then Compatibility.
2. Turn on "Enable Steam Play for all other titles".
3. Leave the recommended version of Proton selected: it is the one tested to work best.
4. Go back to your library: the Windows games you own can now be installed and played.
5. If one game misbehaves, open its properties, then Compatibility, and choose a specific version of Proton for that game only.

## Play comfortably

1. Switch the power profile to Performance while you play, and back to Balanced afterwards; see [Power profiles and battery](power-profiles.md).
2. Set the game to full screen: the graphics card then draws it directly, which is smoother.
3. Connect a controller by cable or Bluetooth; most controllers are recognised as soon as they are connected.
4. Update the graphics driver when Selvara offers one, because new drivers often fix a game; see [Graphics and hardware drivers](drivers.md).

## What to expect

1. Most games work, including recent ones; a few do not.
2. Games with an anticheat component often refuse to start, because it does not work here; nothing can be done about that from your side.
3. A game may run slower than on Windows on the same computer, especially on an old one; lower the graphics settings of the game if it stutters.
4. Games for Windows that you install outside Steam run through Bottles; see [Windows apps on Selvara](windows-apps.md).

## If something goes wrong

If a game does not start, or it stutters badly, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open {id}-store
wait 6
screenshot gaming-store
```
