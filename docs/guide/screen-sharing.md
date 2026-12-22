---
title: Share your screen
category: connections
keywords: [screen sharing, video call, discord, zoom, teams, meeting, present]
settings_page: kcm_{id}_privacy
related: [app-permissions.md, external-displays.md, privacy.md]
---

# Share your screen

In a video call you can show one window or the whole screen. Selvara asks every time, so nothing is shown by accident.

## Share in a call

1. Start the call in the app you use, such as a browser, Discord or a meeting app.
2. Press its Share Screen button.
3. A window opens from the system with your open windows drawn as small pictures, plus one entry for the whole screen.
4. Choose the window you want to show, or the whole screen.
5. Press Share. The other people see only what you chose.
6. A small symbol appears in the top bar while the screen is being shared.

## Stop sharing

1. Click the symbol in the top bar while sharing is running.
2. Press Stop Sharing. The call continues; only the picture stops.
3. Closing the shared window or leaving the call also stops it.

## Share safely

1. Share one window rather than the whole screen: the rest of your desktop stays private, and so do notifications that pop up elsewhere.
2. Close what you do not want seen before you press Share, in the window you share.
3. Choose Don't Allow if you pressed Share Screen by mistake: the app cannot see anything.
4. Read what the app may do in Settings, then Privacy, under screen recording; see [App permissions](app-permissions.md).

{{screenshot: screen-share-permissions}}

## Good to know

1. Sharing one window keeps working if you move or resize it during the call.
2. The people in the call see that window as it is, including anything that opens on top of it.
3. Sharing stops by itself if the app is closed or the call ends.
4. While you share, the symbol in the top bar also says which window is going out.

## If something goes wrong

If the list of windows stays empty, or the other people see a black picture, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The chooser appears from inside the calling app; the permission page that
# governs it is the stable page for this guide.
open kcm_{id}_privacy
wait 5
screenshot screen-share-permissions
```
