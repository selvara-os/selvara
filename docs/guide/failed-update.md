---
title: An update that did not finish
category: troubleshooting
keywords: [update failed, restart, ring, rollback, nothing was changed, error, stuck]
settings_page: kcm_{id}_updates
related: [updates.md, rings.md, troubleshooting.md]
---

# An update that did not finish

An update that stops leaves the computer as it was: the message says "Nothing was changed" when nothing is left half done. Here is what to do, in order.

## Read the message first

1. Open Settings, then Software Update, and find the entry that failed.
2. Read the line under it: it says in plain words whether something was changed and what to do next.
3. Press Show details, then Copy details, if you want to keep the exact list for help later.
4. Press Try Again once. A network problem solved by waiting is the most common case.

{{screenshot: failed-update-updates-page}}

## If the internet was the problem

1. Check that you are online: open a page in the browser.
2. If you are not, join a network again; see [Join a Wi-Fi network](wifi.md).
3. Press Try Again.

## If the update stopped while installing

1. Leave the window open until it ends by itself; the system finishes or stops the work and says which.
2. Restart when asked, then open Settings, then Software Update, to see the state.
3. If it offers the same update again, take it: the first attempt left nothing behind.

## If the computer does not start afterwards

Follow the steps in [The computer does not start or the screen stays black](troubleshooting.md); the newest Ring is the one made just before this update.

## Afterwards

1. Open Rings and check that the Ring made before the update is there; see [Rings: go back in time](rings.md).
2. Wait for the next Selvara Quick Fix: a problem like this is fixed there, and it installs in seconds.
3. Read the notes of the update you were installing: they often name the case that failed.

## If something goes wrong

If the computer does not start even from a Ring, the last steps of [the start procedure](troubleshooting.md) cover it.

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_updates
expect "Check Now"
screenshot failed-update-updates-page
```
