---
title: Install an app from a file
category: apps
keywords: [deb, appimage, download, install, file, password, just run]
settings_page: "{id}-install-file"
related: [store.md, windows-apps.md, app-permissions.md]
---

# Install an app from a file

Sometimes the app you want is a file on a website rather than a page in the Store. Double-click it: a window explains what the file is and does the work for you.

{{screenshot: install-file-start}}

## Before you start

1. Download the file with your browser and keep it in Downloads.
2. Check where it came from: only install a file from the site of the app's maker or from a site you trust.
3. Double-click the file in Downloads, or in the Files app.

## What the window tells you

1. Read the first line: it says what kind of file it is, such as an app for this system, an app that runs on its own, or a file for Windows.
2. Read the name and the version, and how much space it takes.
3. If the file was built for another kind of computer, the window says so and offers nothing to install.
4. Press Install. The system asks for your password, because an app becomes part of the computer.
5. Follow the bar until it says the app is installed, then press Open or find the app in the grid of all apps.

## Apps that run on their own

1. When the file is a single app that runs on its own, the window offers Install or Just run.
2. Install puts the app in your own Applications folder and adds it to the grid of all apps, with its picture.
3. Just run opens it once, without keeping it; use this to try an app before you decide.
4. You can remove an installed app from the Store, under Installed.

## A file for Windows

1. When the file is a Windows program, the window offers a version made for Selvara when one exists; that version comes from the Store and stays up to date.
2. When there is no version for Selvara, the window offers to open the file with Bottles; see [Windows apps on Selvara](windows-apps.md).
3. The first time you open a program that came from the internet, a window asks you to confirm, because such a program can do anything on your files.

## If something goes wrong

If the window says the file cannot be installed, or nothing happens when you press Install, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The window appears when a file is opened; the harness needs the fixtures
# of tests/install-file/make-fixtures.sh on the guest before this screenshot.
open {id}-install-file
wait 3
screenshot install-file-start
```
