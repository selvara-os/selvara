---
title: Check for updates
category: system
keywords: update, upgrade, check, software update
settings_page: kcm_{id}_updates
---
# Check for updates

Selvara never checks by itself unless you ask. You can check at any time.

1. Open Settings and choose Software Update.
2. Press "Check Now".

```steps
open kcm_{id}_updates
expect "Check for updates once a day"
screenshot page
click "Check Now"
wait 5
expect "Check Now"
screenshot after-check
```
