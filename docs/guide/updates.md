---
title: The three kinds of updates
category: system
keywords: [updates, security update, quick fix, release, restart, update tonight]
settings_page: kcm_{id}_updates
related: [rings.md, failed-update.md, whats-new-nightly-3.md]
---

# The three kinds of updates

Selvara presents updates as releases, the way an app does, and not as a pile of parts with names you cannot read. There are three kinds, and you decide when each one happens.

{{screenshot: updates-page}}

## See what is available

1. Open Settings, then Software Update.
2. Press Check Now. Selvara checks once a day by itself if you leave "Check for updates once a day" on; until you press something, nothing is downloaded, except the security fixes that install by themselves while "Install security updates automatically" is on.
3. Read the list. Each entry says which kind it is:
   - **Selvara Update**: a new release, with its name, such as Nightly 3, short notes, the size and one button.
   - **Selvara Quick Fix**: a small urgent repair to Selvara itself. It installs right away.
   - **Security Update**: one item that carries the day's security fixes. It installs right away.
4. Open Show details on any entry to read the list of what changes. Copy Details puts that list on the clipboard if you need to ask for help.

## Install one

1. Press the button on the entry you want, such as Update Now.
2. If the entry changes something of the system, Selvara first saves a Ring of the computer as it is now; see [Rings: go back in time](rings.md).
3. Watch the progress in the same window. Nothing closes until it is finished, and an error stays on screen with what to do.
4. Restart when Selvara asks. Nothing restarts while you are working.
5. Choose Update Tonight to let it happen later; the Island then shows a quiet "Updates tonight" with Cancel and Update Now.

## After an update

1. Open Settings, then About, to read the exact release name you are running.
2. Read What's New from the Welcome app to see what changed for you.
3. Look in the Store for app updates: apps update there, not here, and the Store icon in the Dock carries a badge while something waits.

## If something goes wrong

If an update stops halfway, or the computer does not start normally afterwards, see [An update that did not finish](failed-update.md). For anything else, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_updates
expect "Check for updates once a day"
screenshot updates-page
```
