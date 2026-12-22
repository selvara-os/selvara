---
title: Storage and disks
category: system
keywords: [storage, disk, space, usb, format, eject, cleanup, trash, apps size]
settings_page: kcm_{id}_storage
related: [backups.md, rings.md, install-app-file.md]
---

# Storage and disks

One page shows what fills each disk, what you can remove, and what you can do with a drive you plug in.

{{screenshot: storage-page}}

## See what fills a disk

1. Open Settings, then Storage.
2. Read the bar of each drive: Apps, Documents, Pictures, Videos, Music, System, Rings and Other, then the free space.
3. Click a drive to read its details: name, model, size, file system, health and whether it is connected.
4. Click Apps to see every installed app with the space it takes, including its data; sort by size to find the heavy ones, and press Uninstall or Clear cache there.
5. The disk with the system on it is read-only on this page, always: nothing on this page can damage the computer.

## Free some space

1. Scroll to the cleanup section.
2. Choose what to clear: the Trash, the caches of installed apps, runtimes that no app uses any more, or old Rings.
3. Read what will be removed and how much space it frees before you confirm. Nothing is removed until you press the button.
4. For Rings, the button opens Rings; see [Rings: go back in time](rings.md).

## Work with a drive you plugged in

1. Plug in a USB stick or an external disk; it appears in Files and on this page.
2. Rename it: type the new name and confirm.
3. Press Eject before you unplug it, so nothing is left half written.
4. Format it to start from empty: choose exFAT to use it on Windows and macOS too, ext4 or Btrfs to use it only here, FAT32 for small sticks and old devices, NTFS to keep Windows files as they are.
5. Create, delete or resize partitions on a drive that is not the system one.
6. Every action that erases data asks first, naming the drive model and its size, and says plainly that the data will be gone.

## If something goes wrong

If a drive does not appear, or it shows no space at all, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_storage
wait 5
screenshot storage-page
```
