---
title: Your phone and the computer
category: connections
keywords: [phone, android, notifications, files, clipboard, pair, local network, kde connect]
settings_page: kcm_{id}_privacy
related: [privacy.md, bluetooth.md, screen-sharing.md]
---

# Your phone and the computer

With your phone paired, its notifications arrive on the desktop, files travel between the two, and the clipboard is shared. Everything stays inside your own network.

## Pair your phone

1. Be sure the phone and the computer are on the same Wi-Fi network.
2. Open Settings, then Phone.
3. On the phone, install the app the window names, open it and allow it to find devices on the network.
4. The phone appears on the computer with its name; press Pair.
5. A code shows on both; confirm it on both. The two are now paired.

## What you get

1. Turn on Notifications to see the phone's messages on the desktop; they appear like any other notification, and a click opens the phone app that sent it.
2. Send a file: press Send File, choose the file, and pick the phone. The phone shows a request to accept it.
3. Receive a file: press Send File on the phone and accept it here; it lands in Downloads.
4. Turn on Shared Clipboard to copy on one and paste on the other.
5. The phone's battery and its signal appear in the same window while it is connected.

{{screenshot: phone-privacy-entry}}

## Keep it under control

1. Nothing here works until you pair: the computer does not look for phones before that.
2. All of it travels inside your own network, never through the internet.
3. Open Settings, then Privacy to read that the phone link is listed there and to turn it off completely.
4. Press Unpair on a phone you no longer use; the connection ends at once.
5. Pairing works with phones on the same network only; if the phone is on mobile data, it will not appear.

## Good to know

1. A paired phone appears in the list every time it is on the same network, with no action from you.
2. A notification you dismiss on the computer stays on the phone, and the other way round.
3. If you often change networks, pair again after the change: the link follows the network you are on.

## If something goes wrong

If the phone does not appear, or notifications stop arriving, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
# The phone page has no id yet; the Privacy page holds the entry that turns
# the phone link off, and is the stable page for this guide.
open kcm_{id}_privacy
wait 5
screenshot phone-privacy-entry
```
