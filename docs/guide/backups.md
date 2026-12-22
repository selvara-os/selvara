---
title: Backups of your files
category: system
keywords: [backup, save, restore, external disk, encrypted, network drive, copy]
settings_page: "{id}-backup"
related: [storage.md, rings.md, migrating.md]
---

# Backups of your files

A backup is a copy of your documents, pictures and settings kept somewhere else. If the computer is lost or its disk fails, the backup brings your files back.

{{screenshot: backup-app}}

## First time: choose where

1. Connect an external disk, or be on the same network as your network drive.
2. Open Backup from the grid of all apps.
3. Press Choose a Place and pick the disk or the network folder.
4. If the place is a network drive, type its address and your name and password for it.
5. Press Continue: the app explains what it will copy first, which is your home folder, and asks for a password to lock the backup.

## Turn it on

1. Turn on automatic backups.
2. Choose how often: every hour, every day or every week.
3. Leave the disk connected, or connect it when the app reminds you.
4. The first backup copies everything and takes a while; the ones after it copy only what changed and are quick.

## Get a file back

1. Open Backup and choose Browse.
2. Pick a date: the list shows one entry for each time a backup ran.
3. Move through the folders as in the Files app, and select the file or the folder you lost.
4. Press Restore and choose whether to put it back where it was or in another place.
5. A file that already exists is never replaced without asking: choose Keep Both, Replace or Skip.
6. Restoring one file never changes anything else on the computer.

## Keep it safe

1. Write the password of the backup somewhere safe: without it the backup cannot be read, by you or by anyone else.
2. Keep the disk away from the computer when you are not backing up, so a theft or a spill costs you the copy only.
3. Check the backup from time to time: open Browse, pick the newest date and look at today's files.
4. A backup is not a Ring: Rings hold the system before a change and never your documents; see [Rings: go back in time](rings.md).

## If something goes wrong

If the backup stops, or the disk is not seen, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# A disk has to be attached in the guest before the app shows a place to
# choose; the first window is captured here.
open {id}-backup
wait 5
screenshot backup-app
```
