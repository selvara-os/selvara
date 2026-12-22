---
title: Moving from Windows, macOS or Linux
category: migration
keywords: [migration, switch, windows, macos, linux, documents, bookmarks, wallpaper, import]
settings_page: "{id}-migration"
related: [install-app-file.md, store.md, backups.md]
---

# Moving from Windows, macOS or Linux

Your documents, pictures, bookmarks and wallpaper can come with you. Migration Assistant copies them; nothing on the old computer is changed or deleted.

{{screenshot: migration-start}}

## Before you start

1. Copy what you want to bring onto an external disk, or keep the old computer on the same network.
2. Make sure the disk is connected, or the old computer is reachable, before you open the app.
3. Have the name and password of the old account at hand, if it asks for them.

## Bring your files over

1. Open Migration Assistant from the grid of all apps; the Welcome app offers it too, on first start.
2. Choose where you come from: Windows, macOS or another Linux.
3. Choose where the files are: the disk you connected, or the other computer on the network.
4. Read the list and tick what you want: Documents, Pictures, Music, Videos, Downloads, Desktop, your browser bookmarks, the wallpaper and basic settings.
5. Check the summary at the bottom: it says how many items are chosen and how much space they take. It must match what you ticked.
6. Press Import and watch the bar: it shows each folder as it arrives, and any file it could not copy is named at the end.

## After the import

1. Open Files and look in your folders: everything is where you expect it.
2. Open your browser and check the bookmarks.
3. Install the apps you used, from the Store where possible; the old versions from Windows or macOS do not run here.
4. Read [Install an app from a file](install-app-file.md) for the programs you downloaded yourself.

## What comes and what stays

1. Documents, pictures, music, videos and the other files come as they are.
2. Bookmarks, the wallpaper and a few basic settings come too, because they are simple to read.
3. Programs do not come: a Windows or macOS program does not run here, and you install the version for Selvara instead.
4. Nothing is deleted from the old disk or the old computer, and nothing on this computer is overwritten without asking.

## If something goes wrong

If the import stops, or a folder you ticked did not arrive, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open {id}-migration
wait 6
screenshot migration-start
```
