---
title: App permissions
category: apps
keywords: [permissions, privacy, camera, microphone, screen, files, location, ask first]
settings_page: kcm_{id}_privacy
related: [privacy.md, screen-sharing.md, store.md]
---

# App permissions

An app that needs your camera, your microphone or your files asks you first. You can see and change every answer in one place.

## The first time an app asks

1. Use the app in the way that needs the permission, for example start a video call.
2. A window opens with the name of the app and what it wants to use.
3. Choose Allow or Don't Allow. The app cannot use it until you say yes.
4. If you choose Allow, a small symbol appears in the top bar while the camera or the microphone is in use, so you always know when you are seen or heard.

## See and change the answers

1. Open Settings, then Privacy.
2. Choose what you want to review: the camera, the microphone, screen recording, files and folders, or your location.
3. Read the list of apps: each one shows whether it may use that thing.
4. Turn an app off to take the permission back at once; the app asks again the next time it needs it.
5. Turn off everything you do not recognise. Nothing breaks: the app simply asks again when it is used.

## What the system enforces

1. For apps from the Store, the choice is enforced by the system itself: an app that you turned off cannot reach the camera, the microphone, your files or the screen.
2. For apps installed from a file, the system enforces what it can and the page says so plainly for each kind.
3. Screen sharing is asked every time, with the list of your windows to choose from; see [Share your screen](screen-sharing.md).

{{screenshot: permissions-list}}

## Good to know

1. Closing an app or removing it takes its permissions with it; nothing stays behind.
2. An answer you gave stays until you change it: the app is not asked again every time it starts.
3. When an app needs a file outside your usual folders, a window asks you to pick the file, and only the file you pick is shared.

## If something goes wrong

If an app keeps asking, or it cannot see a file you allowed, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_privacy
expect "Applications you install"
screenshot permissions-list
```
