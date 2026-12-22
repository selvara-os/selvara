---
title: Activity Island
category: getting-started
keywords: [island, now playing, music, timer, volume, notifications, media]
settings_page: kcm_{id}_topbar
related: [top-bar.md, control-center.md, no-sound-no-wifi.md]
---

# Activity Island

The Island sits in the middle of the top bar. It shows what is playing and what is happening, and stays out of the way when nothing needs you.

{{screenshot: island-in-top-bar}}

## Read it at a glance

1. Look at the small pill in the bar: it shows the app that is playing sound and a short sign of its state.
2. Watch it open by itself when something happens: the volume changes, the track changes, a timer ends or a notification arrives.
3. Leave it alone and it folds back to the pill after a few seconds.

## Use the player

1. Click the Island to open the player view.
2. Read the cover, the title and the artist at the top, with the progress of the track below them.
3. Press play or pause in the middle; the buttons at the top right open the lyrics and the queue.
4. Press "Open player" to bring the app that is playing to the front.
5. Click the small icon of the source app to see where the sound comes from.
6. Use the side buttons for the Volume Mixer, Keep Awake, the Timer and the Calendar.

## More than one sound at a time

1. Open the "more" menu in the player view while two apps are playing.
2. Choose "Automatic" to follow the app that started last, or pick one app by name.
3. Your choice stays until that app stops or goes away; then the Island goes back to Automatic.
4. The source icon always shows which app is in control.

## Choose how it behaves

1. Open Settings, then Top Bar.
2. Turn off "Show the Activity Island" to remove it; the sound and the notifications keep working.
3. Turn on "Always show the Activity Island" to keep it in sight while a window is full screen.
4. Choose the Floating or the Attached look to match the rest of the bar.

{{screenshot: island-settings}}

## If something goes wrong

If the Island shows no sound while music is playing, or it does not fold back, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
wait 3
screenshot island-in-top-bar
open kcm_{id}_topbar
expect "Always show the Activity Island"
screenshot island-settings
```
