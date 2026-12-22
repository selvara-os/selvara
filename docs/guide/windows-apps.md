---
title: Windows apps on Selvara
category: apps
keywords: [windows, exe, msi, bottles, wine, programs, native version]
settings_page: "{id}-windows-app"
related: [install-app-file.md, store.md, troubleshooting.md]
---

# Windows apps on Selvara

Some programs exist only for Windows. Selvara can run many of them, and when the same app exists for Selvara itself it offers you that one first.

{{screenshot: windows-app-store}}

## Open a Windows program

1. Double-click the `.exe` or `.msi` file you downloaded.
2. Read the window that opens. If the app has a version made for Selvara, the window shows "This app has a version made for SelvaraOS" and offers to open it in the Store; take that version: it is faster and stays up to date.
3. If there is no version for Selvara, the window offers to open the file with Bottles.
4. Press the button and watch the bar: it shows how much is downloaded, how much is left and which step is running.
5. If the download fails, the window says why and offers Try Again. Nothing is left half installed.

## Run the program

1. When Bottles is ready, the button becomes Open with Bottles; press it.
2. The Windows installer starts in its own window: click through it as you would on Windows.
3. Open Bottles from the Dock when you want to start the program again; find it in the list and press Play.
4. Keep the program in Bottles: removing Bottles removes the programs inside it.

## What to expect

1. Most everyday programs work: browsers, chat, office tools, small utilities and many games.
2. Some programs do not work, especially those that need deep access to the system, special drivers or an anticheat component. If one does not start, there is usually no fix; look for a version for Selvara in the Store.
3. Windows programs use more memory and battery than apps made for Selvara, and they may look slightly different from the rest of the system.
4. Programs that came from the internet can do anything with your files: install only what you trust, and let the system ask you before the first start.

## If something goes wrong

If Bottles does not install, or a program stops at its first window, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The offer window appears when a Windows file is opened. The Store, where the
# version made for Selvara lives, is the page captured here.
open {id}-store
wait 5
screenshot windows-app-store
```
