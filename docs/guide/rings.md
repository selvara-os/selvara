---
title: "Rings: go back in time"
category: system
keywords: [rings, snapshots, rollback, restore, undo, boot menu, recovery]
settings_page: kcm_{id}_rings
related: [updates.md, failed-update.md, backups.md]
---

# Rings: go back in time

A Ring is a saved picture of the system taken before something important changes it. If an update or a driver turns out badly, you go back to the Ring of ten minutes earlier and the computer is as it was.

{{screenshot: rings-window}}

## Look at your Rings

1. Open Rings from the grid of all apps, or from Settings, then Rings.
2. The window shows the Rings as the rings of a tree: the newest is on the outside.
3. Click a Ring, or move with the arrow keys, to select it.
4. Read beside the trunk when it was made, why ("Before an update", "Before installing a driver", "Made by you"), and what changed after it.
5. Rings in the brand green come from an update, in your accent color from your own hand, in grey from everything else.

## Make one yourself

1. Press New Ring in the toolbar before you try something you are unsure about.
2. Give it a note so you recognise it later, such as "Before the new printer driver".
3. Confirm: it takes a few seconds and no space you will miss.

## Go back to a Ring

1. Select the Ring you want and press Go Back to This Ring.
2. Read the confirmation: the computer restarts, the files in your home folder stay exactly as they are, the apps installed after that Ring are removed, and a Ring of the computer as it is now is made first so you can come back here.
3. Confirm and enter your password.
4. A banner says the system will go back when it restarts: press Restart Now, or Cancel to think again.
5. After the restart the computer is as it was at that Ring.

## Recover a single file

1. Select a Ring and press Recover Files.
2. Browse the system files of that Ring as they were; they are read-only.
3. Select a file or a folder and press Copy To.
4. Choose where to put it. An existing file is never replaced without asking: choose Keep Both, Replace or Skip.

## Settings and space

1. In Settings, then Rings, turn automatic Rings on or off, and choose when Selvara should warn you about space.
2. Read how many Rings you have and how much room is left.
3. Delete a Ring and confirm. The Ring made before the last update cannot be deleted, and the button says why.
4. When space runs short, a notification appears; you can delete the oldest Ring, raise the limit or pause automatic Rings.

## What Rings do not hold

Your documents, pictures and everything else in your home folder are never part of a Ring and are never touched by going back. For those, use [Backups](backups.md).

## If something goes wrong

If going back does not start, or the computer fails to start at all, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open {id}-rings
wait 6
screenshot rings-window
```
