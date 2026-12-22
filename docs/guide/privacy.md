---
title: "Privacy: what Selvara never sends"
category: privacy
keywords: [privacy, telemetry, network guard, firewall, tracking, reporting, permissions]
settings_page: kcm_{id}_privacy
related: [app-permissions.md, updates.md, phone.md]
---

# Privacy: what Selvara never sends

Selvara has no account, no usage statistics and no advertising. Nothing leaves this computer unless you asked for it, and every exception is written on one page.

{{screenshot: privacy-page}}

## What is never sent

1. No information about how you use the computer: no clicks, no timings, no list of apps.
2. No crash report: if a program fails, a report is offered to you, never sent; you read it and decide, and it goes nowhere else.
3. One download happens by itself from the start: security fixes are downloaded and installed once a day, without restarting the computer. You can turn this off in Settings, under Software Update; it asks for your password. A daily check for other updates happens only if you turn it on. Neither sends anything about you, though the update servers see your internet address, as for any download.
4. No Spotlight search terms sent to an AI provider. The file index stays on this computer.

## See everything that can use the network

1. Open Settings, then Privacy.
2. Read the list: the Store, the web browser, software updates, reviews in the Store, the weather widget, the phone link, device software updates.
3. Read next to each one whether it is on, and turn off what you do not use.
4. Read the plain sentence above each item: it says exactly what leaves the computer and when.

## Network Guard

1. Find Network Guard in the same page and turn it on.
2. Open it to see every connection made by each app: which app, which address, when, and how much data.
3. Press Block beside an app and it can no longer reach the network, at all.
4. Turn on the prompt if you want to be asked the first time an app tries to connect.
5. Use this to answer a real question: what does this program talk to? The list is the answer, and it is kept on this computer only.

## The firewall

1. The firewall refuses connections that come from outside: no other machine on the network can open a door into this computer.
2. No part of the system waits for connections from the network, and the Privacy page states it.
3. Turn the firewall off only if you are setting up something that must be reachable, and turn it back on afterwards.

## If something goes wrong

If an app cannot reach the internet, or a page will not load, see [When something goes wrong](troubleshooting.md).

```steps
# Machine-readable steps for the walkthrough harness, not shown in the app.
# Names stay in English: the harness looks them up in the Italian translations.
open kcm_{id}_privacy
expect "Software updates"
screenshot privacy-page
```
