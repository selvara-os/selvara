---
title: When something goes wrong
category: troubleshooting
keywords: [black screen, safe graphics, recovery, does not start, compatibility mode, help]
settings_page: kcm_{id}_about
related: [failed-update.md, no-sound-no-wifi.md, rings.md]
---

# When something goes wrong

Most problems have a short path out. This guide covers a computer that does not start normally or shows a black screen; the other two common cases have their own guide.

## The computer does not start or the screen stays black

This is the one procedure for a computer that does not start, whether it follows an update, a driver change or nothing you know of. Go down the steps and stop as soon as the desktop appears.

1. Wait a minute: a slow computer may still be starting.
2. If nothing appears, hold the power button until the computer turns off, then turn it on again.
3. While it starts, the start menu appears for three seconds: press an arrow key to stop the countdown.
4. Choose **Go back to a ring** and pick the newest Ring, the one made just before the problem began. The computer starts as it was then; your documents are untouched, because they are never part of a Ring. See [Rings: go back in time](rings.md).
5. If it starts but the picture is wrong or black, restart and choose **Safe Graphics** instead. It starts the computer with the simplest possible picture and always reaches the desktop. Then open Settings, then System Drivers, and press Go back to the previous drivers if you changed one recently.
6. If neither works, open the recovery menu from the start menu; it is described below.

## The start menu, and what is in it

1. The start menu lists the system to start, the **Safe Graphics** entry, and **Go back to a ring**, which brings the computer back to a Ring saved earlier; see [Rings: go back in time](rings.md).
2. It also offers a recovery menu, which is a text screen you move through with the arrow keys.
3. In the recovery menu you can roll back to a Ring, start with Safe Graphics, check and repair the files, open a text session after typing your own password, or restart.

## A part of the system does not start

1. If the computer starts but the desktop never appears, you are most likely in Compatibility Mode; the top bar shows a small notice.
2. Open Settings, then Compatibility Mode, to read why this computer uses it and what it means.
3. That mode draws the desktop in the classic way, which works on old graphics cards. Everything else behaves the same.

## Where the other answers are

1. An update that stopped halfway: see [An update that did not finish](failed-update.md).
2. No sound, or no Wi-Fi: see [No sound or no Wi-Fi](no-sound-no-wifi.md).
3. A program that will not open, a printer that is not found, a drive that does not appear: read the guide of that subject first; the last section of each one points back here.
4. If you need to ask for help, open Settings, then About, and press Create Hardware Report: it collects what is needed in one file, and nothing is sent anywhere.

{{screenshot: troubleshooting-about}}

## If something goes wrong

If none of this helps, ask for help with the hardware report described in "Where the other answers are" above.

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The start menu is a boot-menu entry, not a window; the About page, where
# the hardware report is made, is the page captured here.
open kcm_{id}_about
wait 5
screenshot troubleshooting-about
```
